import 'dart:async';

import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/import/theme.dart';
import 'package:fis_app_flutter/app/services/api_client.dart';
import 'package:fis_app_flutter/app/services/receipt_api_service.dart';
import 'package:fis_app_flutter/feature/model/receipt_detail_model.dart';
import 'package:fis_app_flutter/feature/model/receipt_model.dart';
import 'package:fis_app_flutter/feature/page/receipt_gallery_page.dart';
import 'package:fis_app_flutter/feature/widget/receipt_edit_dialog.dart';
import 'package:fis_app_flutter/feature/widget/receipt_status_badges.dart';
import 'package:fis_app_flutter/model/receipt_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

Map<String, dynamic> receipt(
  String id, {
  bool eligible = true,
  String export = 'NOT_EXPORTED',
  String processing = 'COMPLETED',
}) => {
  'id': id,
  'businessName': 'Market $id',
  'receiptNumber': id,
  'transactionDate': '2026-11-01',
  'totalAmount': 120,
  'processingStatus': processing,
  'exportStatus': export,
  'canExport': eligible,
};

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));
  test('legacy defaults, IDs, dates and independent errors are preserved', () {
    final legacy = ModelReceipt.fromJson({'_id': 'old'});
    expect(legacy.id, 'old');
    expect(legacy.receiptStatus.selectable, false);
    expect(legacy.receiptStatus.exportStatus, 'UNKNOWN');
    final state = ReceiptStatus.fromJson({
      ...receipt('a'),
      'processingError': {
        'errorStage': 'VALIDATION',
        'errorCode': 'VAT_INCONSISTENT',
        'errorMessage': 'secret',
      },
      'exportError': {
        'errorStage': 'EXPORT',
        'errorCode': 'EXPORT_FAILED',
        'errorMessage': 'AccessDenied',
      },
      'processedAt': '2026-11-30T12:00:00Z',
      'exportAttemptCount': 2,
    });
    expect(state.processingError!.errorStage, 'VALIDATION');
    expect(state.exportError!.errorStage, 'EXPORT');
    expect(state.processingError!.userMessage, isNot(contains('secret')));
    expect(state.processedAt, isNotNull);
    expect(state.exportAttemptCount, 2);
  });

  test('eligibility, retry and union filters', () {
    for (final export in ['NOT_EXPORTED', 'FAILED', 'UNKNOWN']) {
      expect(
        ReceiptStatus.fromJson(receipt('a', export: export)).selectable,
        true,
      );
    }
    for (final export in ['EXPORTED', 'EXPORTING', 'OUTCOME_UNKNOWN']) {
      expect(
        ReceiptStatus.fromJson(receipt('a', export: export)).selectable,
        false,
      );
    }
    for (final processing in [
      'PENDING',
      'PROCESSING',
      'REVIEW_REQUIRED',
      'FAILED',
    ]) {
      expect(
        ReceiptStatus.fromJson(receipt('a', processing: processing)).selectable,
        false,
      );
    }
    expect(
      ReceiptStatus.fromJson(receipt('a', eligible: false)).selectable,
      false,
    );
    expect(
      ReceiptFilter.errors.matches(
        ReceiptStatus.fromJson(receipt('a', export: 'FAILED')),
      ),
      true,
    );
    expect(
      ReceiptFilter.errors.matches(
        ReceiptStatus.fromJson(receipt('a', processing: 'FAILED')),
      ),
      true,
    );
    expect(ReceiptFilter.errors.matches(const ReceiptStatus()), true);
    final legacyManual = ReceiptStatus.fromJson({
      ...receipt('old', eligible: false, export: 'UNKNOWN'),
      'cannotExportReason': 'EXPORT_UNKNOWN',
    });
    expect(legacyManual.selectable, true);
    expect(ReceiptFilter.eligible.matches(legacyManual), true);
    for (final reason in [
      'VAT_INCONSISTENT',
      'EXTRACTION_WARNING',
      'PROCESSING_NOT_COMPLETED',
    ]) {
      expect(
        ReceiptStatus.fromJson({
          ...receipt('old', eligible: false, export: 'UNKNOWN'),
          'cannotExportReason': reason,
        }).selectable,
        false,
      );
    }
    final outcomeUnknown = ReceiptStatus.fromJson(
      receipt('a', export: 'OUTCOME_UNKNOWN'),
    );
    expect(ReceiptFilter.errors.matches(outcomeUnknown), true);
    expect(outcomeUnknown.exportLabel, 'Son aktarım sonucu belirsiz');
    expect(
      outcomeUnknown.unavailableMessage,
      contains('Tekrar göndermeden önce'),
    );
    expect(
      ReceiptStatus.fromJson(
        receipt('old', eligible: false, export: 'UNKNOWN'),
      ).selectable,
      false,
    );
    expect(
      ReceiptFilter.eligible.matches(ReceiptStatus.fromJson(receipt('a'))),
      true,
    );
  });

  test('batch deduplicates, limits, guards duplicate submissions and reads mixed results', () async {
    final dio = Dio();
    final pending = Completer<void>();
    var requests = 0;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          requests++;
          expect(options.method, 'POST');
          expect(options.path, '/api/receipts/export');
          expect(options.data, {
            'receiptIds': ['a', 'b', 'c'],
          });
          await pending.future;
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: 200,
              data: {
                'status': 'completed',
                'results': [
                  {
                    'id': 'a',
                    'status': 'success',
                    'filePath': 'https://example.com/workbook',
                  },
                  {'id': 'b', 'status': 'failed', 'code': 'EXPORT_FAILED'},
                  {'id': 'c', 'status': 'skipped', 'code': 'EXPORT_EXPORTED'},
                ],
              },
            ),
          );
        },
      ),
    );
    final service = ReceiptApiService(dio: dio);
    await expectLater(service.exportReceipts([]), throwsArgumentError);
    await expectLater(
      service.exportReceipts(List.generate(101, (i) => '$i')),
      throwsArgumentError,
    );
    final first = service.exportReceipts(['a', 'a', 'b', 'c']);
    await expectLater(service.exportReceipts(['a']), throwsStateError);
    pending.complete();
    final report = await first;
    expect(requests, 1);
    expect(report.count('success'), 1);
    expect(report.count('failed'), 1);
    expect(report.count('skipped'), 1);
    expect(report.filePath, 'https://example.com/workbook');
  });

  testWidgets(
    'status badges separate errors without exposing server messages',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiptStatusBadges(
              state: ReceiptStatus.fromJson({
                ...receipt(
                  'a',
                  export: 'FAILED',
                  processing: 'REVIEW_REQUIRED',
                ),
                'processingError': {
                  'errorCode': 'EXTRACTION_WARNING',
                  'errorMessage': 'secret',
                },
                'exportError': {
                  'errorCode': 'EXPORT_FAILED',
                  'errorMessage': 'AccessDenied',
                },
              }),
            ),
          ),
        ),
      );
      expect(find.text('Kontrol gerekli'), findsOneWidget);
      expect(find.text('Aktarım hatası'), findsOneWidget);
      await tester.tap(find.text('Hata ayrıntıları'));
      await tester.pumpAndSettle();
      expect(find.textContaining('İşleme:'), findsOneWidget);
      expect(find.textContaining('Excel aktarımı:'), findsOneWidget);
      expect(find.textContaining('AccessDenied'), findsNothing);
    },
  );

  for (final entry in ['Düzelt', 'checkbox', 'reason']) {
    testWidgets(
      'blocked selection opens correction via $entry and refreshes eligibility',
      (tester) async {
        tester.view.physicalSize = entry == 'Düzelt'
            ? const Size(390, 1000)
            : const Size(1200, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var saved = false;
        var patches = 0;
        final interceptor = InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.method == 'PATCH') {
              saved = true;
              patches++;
            }
            final bad = <String, dynamic>{
              ...receipt(
                'bad',
                eligible: saved,
                processing: saved ? 'COMPLETED' : 'REVIEW_REQUIRED',
              ),
              'vatAmount': 20,
              'vatRate': 20,
              'transactionType': 'purchase',
              'paymentType': 'card',
              if (!saved) 'processingError': {'errorCode': 'VAT_INCONSISTENT'},
            };
            handler.resolve(
              Response<dynamic>(
                requestOptions: options,
                statusCode: 200,
                data: options.path.endsWith('listReceiptListItems')
                    ? [bad, receipt('valid')]
                    : options.path.endsWith('vat-rates')
                    ? {
                        'vatRates': [1, 10, 20],
                      }
                    : options.path == '/api/receipts/bad'
                    ? bad
                    : <dynamic>[],
              ),
            );
          },
        );
        ApiClient().dio.interceptors.insert(0, interceptor);
        addTearDown(() => ApiClient().dio.interceptors.remove(interceptor));
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeApp.light,
            home: const Scaffold(body: PageReceiptGallery()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Düzelt'), findsNothing);
        await tester.tap(find.text('Seçim Yap'));
        await tester.pumpAndSettle();
        const reason = 'KDV oran ve tutarlarını kontrol edin.';
        expect(find.text(reason), findsOneWidget);
        expect(find.text('Düzelt'), findsOneWidget);
        final disabled = find.byWidgetPredicate(
          (w) => w is Checkbox && w.onChanged == null,
        );
        expect(disabled, findsOneWidget);
        await tester.ensureVisible(find.text('Tüm aktarılabilirleri seç'));
        await tester.tap(find.text('Tüm aktarılabilirleri seç'));
        await tester.pumpAndSettle();
        expect(find.textContaining('1/100 seçili'), findsOneWidget);
        final target = entry == 'checkbox'
            ? find.byKey(const ValueKey('blocked-selection-bad'))
            : find.text(entry == 'reason' ? reason : 'Düzelt');
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(find.byType(ReceiptEditDialog), findsOneWidget);
        await tester.ensureVisible(find.byType(CheckboxListTile));
        await tester.tap(find.byType(CheckboxListTile));
        await tester.pump();
        await tester.tap(find.text('Kaydet'));
        await tester.pumpAndSettle();
        expect(patches, 1);
        expect(find.byType(ReceiptEditDialog), findsNothing);
        await tester.drag(find.byType(NestedScrollView), const Offset(0, 1200));
        await tester.pumpAndSettle();
        expect(find.text('Seçimden çık'), findsOneWidget);
        expect(find.text('Düzelt'), findsNothing);
        final boxes = tester
            .widgetList<Checkbox>(find.byType(Checkbox))
            .toList();
        expect(boxes.length, 2);
        expect(boxes.every((box) => box.onChanged != null), isTrue);
        await tester.ensureVisible(find.text('Tüm aktarılabilirleri seç'));
        await tester.tap(find.text('Tüm aktarılabilirleri seç'));
        await tester.pumpAndSettle();
        expect(find.textContaining('2/100 seçili'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final outcome in [
    'success',
    'partial',
    'busy',
    'timeout',
    '500',
    'legacy',
    'legacyCancel',
  ]) {
    testWidgets('gallery selection and refresh after $outcome', (tester) async {
      tester.view.physicalSize = outcome == 'success'
          ? const Size(400, 900)
          : const Size(1200, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var posts = 0;
      var loads = 0;
      final interceptor = InterceptorsWrapper(
        onRequest: (options, handler) {
          dynamic data = <dynamic>[];
          if (options.path == '/api/receipts/listReceiptListItems') {
            loads++;
            data = [
              receipt(
                'a',
                export: outcome.startsWith('legacy')
                    ? 'UNKNOWN'
                    : 'NOT_EXPORTED',
              ),
              receipt('b'),
              receipt('c', eligible: false, export: 'OUTCOME_UNKNOWN'),
            ];
            if (outcome.startsWith('legacy')) {
              final legacy = (data as List<Map<String, dynamic>>).first;
              legacy['canExport'] = false;
              legacy['cannotExportReason'] = 'EXPORT_UNKNOWN';
            }
          } else if (options.path == '/api/receipts/export') {
            posts++;
            expect((options.data as Map)['receiptIds'], ['a', 'b']);
            if (outcome == 'timeout' || outcome == '500') {
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: outcome == 'timeout'
                      ? DioExceptionType.receiveTimeout
                      : DioExceptionType.badResponse,
                  response: outcome == '500'
                      ? Response<dynamic>(
                          requestOptions: options,
                          statusCode: 500,
                        )
                      : null,
                ),
              );
              return;
            }
            if (outcome == 'busy') {
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.badResponse,
                  response: Response<dynamic>(
                    requestOptions: options,
                    statusCode: 409,
                    data: {
                      'status': 'busy',
                      'results': [
                        {
                          'id': 'a',
                          'status': 'skipped',
                          'code': 'WORKBOOK_BUSY',
                        },
                        {
                          'id': 'b',
                          'status': 'skipped',
                          'code': 'WORKBOOK_BUSY',
                        },
                      ],
                    },
                  ),
                ),
              );
              return;
            }
            data = {
              'status': 'completed',
              'results': [
                {'id': 'a', 'status': 'success'},
                {
                  'id': 'b',
                  'status': outcome == 'partial' ? 'skipped' : 'success',
                  'code': 'RULE_VIOLATION',
                },
              ],
            };
          }
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: 200,
              data: data,
            ),
          );
        },
      );
      ApiClient().dio.interceptors.insert(0, interceptor);
      addTearDown(() => ApiClient().dio.interceptors.remove(interceptor));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeApp.light,
          home: const Scaffold(body: PageReceiptGallery()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Seçim Yap'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.byWidgetPredicate((widget) => widget is FilledButton),
            )
            .onPressed,
        isNull,
      );
      final checkboxes = tester
          .widgetList<Checkbox>(find.byType(Checkbox))
          .toList();
      expect(checkboxes.where((c) => c.onChanged != null).length, 2);
      expect(checkboxes.where((c) => c.onChanged == null).length, 1);
      await tester.ensureVisible(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox).first);
      await tester.pump();
      expect(
        find.textContaining('1/100 seçili', skipOffstage: false),
        findsOneWidget,
      );
      await tester.ensureVisible(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox).first);
      await tester.pump();
      await tester.ensureVisible(
        find.text('Tüm aktarılabilirleri seç', skipOffstage: false),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tüm aktarılabilirleri seç'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2/100 seçili'), findsOneWidget);
      await tester.tap(find.text('Seçimleri kaldır'));
      await tester.pump();
      expect(find.textContaining('0/100 seçili'), findsOneWidget);
      await tester.ensureVisible(
        find.text('Tüm aktarılabilirleri seç', skipOffstage: false),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tüm aktarılabilirleri seç'));
      await tester.pump();
      await tester.tap(find.text("Excel'e aktar"));
      await tester.pumpAndSettle();
      if (outcome.startsWith('legacy')) {
        expect(posts, 0);
        expect(
          find.textContaining('mükerrer kayıt oluşturabilir'),
          findsOneWidget,
        );
        if (outcome == 'legacyCancel') {
          await tester.tap(find.text('Vazgeç'));
          await tester.pumpAndSettle();
          expect(posts, 0);
          expect(loads, 1);
          expect(find.textContaining('2/100 seçili'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          return;
        }
        await tester.tap(find.text('Anladım, Aktar'));
        await tester.pumpAndSettle();
      }
      expect(posts, 1);
      expect(loads, 2);
      expect(find.text('Excel aktarım sonucu'), findsOneWidget);
      if (outcome == 'partial') {
        expect(find.textContaining('Atlanan: 1'), findsOneWidget);
      }
      if (outcome == 'busy') {
        expect(find.textContaining('Başka bir aktarım'), findsWidgets);
      }
      if (outcome == 'timeout' || outcome == '500') {
        expect(
          find.textContaining('Bazı fişler aktarılmış olabilir'),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final acknowledge in [false, true]) {
    testWidgets(
      'edit submits ISO date and explicit review acknowledgement $acknowledge',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        Map<dynamic, dynamic>? patch;
        final data = {
          ...receipt('a', processing: 'REVIEW_REQUIRED'),
          'transactionType': 'purchase',
          'paymentType': 'card',
          'vatAmount': 20,
          'vatRate': 20,
        };
        final interceptor = InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.method == 'PATCH') patch = options.data as Map;
            handler.resolve(
              Response<dynamic>(
                requestOptions: options,
                statusCode: 200,
                data: options.path.endsWith('vat-rates')
                    ? {
                        'vatRates': [0, 20],
                      }
                    : {
                        ...data,
                        'processingStatus': 'COMPLETED',
                        'canExport': true,
                      },
              ),
            );
          },
        );
        ApiClient().dio.interceptors.insert(0, interceptor);
        addTearDown(() => ApiClient().dio.interceptors.remove(interceptor));
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<ModelReceiptDetail>(
                    context: context,
                    builder: (_) => ReceiptEditDialog(
                      id: 'a',
                      detail: ModelReceiptDetail.fromJson(data),
                    ),
                  ),
                  child: const Text('edit'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('edit'));
        await tester.pumpAndSettle();
        if (acknowledge) {
          await tester.ensureVisible(find.byType(CheckboxListTile));
          await tester.tap(find.byType(CheckboxListTile));
          await tester.pump();
        }
        await tester.tap(find.text('Kaydet'));
        await tester.pumpAndSettle();
        expect(patch?['transactionDate'], '2026-11-01T00:00:00.000');
        expect(patch?.containsKey('acknowledgeReview'), acknowledge);
        if (acknowledge) expect(patch?['acknowledgeReview'], true);
        expect(patch?.containsKey('processingStatus'), false);
      },
    );
  }
}
