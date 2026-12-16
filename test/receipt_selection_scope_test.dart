import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/import/theme.dart';
import 'package:fis_app_flutter/app/services/api_client.dart';
import 'package:fis_app_flutter/app/services/excel_service.dart';
import 'package:fis_app_flutter/app/services/receipt_api_service.dart';
import 'package:fis_app_flutter/feature/page/receipt_gallery_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));

  testWidgets(
    'selection is limited to 100 and cleared on filtering and page reload',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var eligible = true;
      final interceptor = InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: 200,
              data: options.path.endsWith('listReceiptListItems')
                  ? List.generate(
                      105,
                      (i) => {
                        'id': '$i',
                        'businessName': 'Market $i',
                        'receiptNumber': '$i',
                        'transactionDate': '2026-11-01',
                        'totalAmount': 10,
                        'processingStatus': 'COMPLETED',
                        'exportStatus': eligible ? 'FAILED' : 'EXPORTED',
                        'canExport': eligible,
                      },
                    )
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
      await tester.tap(find.text('Seçim Yap'));
      await tester.pump();
      await tester.tap(find.text('Tüm aktarılabilirleri seç'));
      await tester.pump();
      expect(find.textContaining('100/100 seçili'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Tümü (105)'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Hatalı (105)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('0/100 seçili'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Tümü (105)'), findsOneWidget);
      await tester.tap(find.text('Tüm aktarılabilirleri seç'));
      await tester.pump();
      eligible = false;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeApp.light,
          home: const Scaffold(body: PageReceiptGallery()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Seçim Yap'));
      await tester.pump();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Hatalı (0)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('0/100 seçili'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Tümü (105)'), findsOneWidget);
      expect(
        find.widgetWithText(ChoiceChip, 'Hatalı (0)'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(ChoiceChip, 'Aktarılan (105)'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(ChoiceChip, 'Aktarılan (105)'),
        findsOneWidget,
      );
      expect(find.textContaining('Market '), findsWidgets);
      expect(find.byType(Checkbox), findsNothing);
      expect(find.byKey(const ValueKey('blocked-selection-0')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'supervisor customer view has no selection or OCR write actions',
    (tester) async {
      final interceptor = InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: 200,
              data: options.path == '/api/supervisor/customers'
                  ? [
                      {'id': 'customer', 'name': 'Müşteri'},
                    ]
                  : [
                      {
                        'id': 'r1',
                        'businessName': 'Market',
                        'canExport': true,
                        'processingStatus': 'COMPLETED',
                        'exportStatus': 'NOT_EXPORTED',
                      },
                    ],
            ),
          );
        },
      );
      ApiClient().dio.interceptors.insert(0, interceptor);
      addTearDown(() => ApiClient().dio.interceptors.remove(interceptor));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeApp.light,
          home: const Scaffold(
            body: PageReceiptGallery(initialCustomerId: 'customer'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Seçim Yap'), findsNothing);
      expect(find.text('Tarama durumları'), findsNothing);
      expect(find.byType(Checkbox), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'missing eligibility fetches current detail and legacy stays closed',
    () async {
      final dio = Dio();
      var details = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final list = options.path.endsWith('listReceiptListItems');
            if (!list) details++;
            handler.resolve(
              Response<dynamic>(
                requestOptions: options,
                statusCode: 200,
                data: list
                    ? [
                        {'id': 'old'},
                      ]
                    : {'_id': 'old', 'exportStatus': 'UNKNOWN'},
              ),
            );
          },
        ),
      );
      final receipts = await ReceiptApiService(dio: dio)
          .listReceipts(refreshMissingEligibility: true);
      expect(details, 1);
      expect(receipts.single.receiptStatus.selectable, false);
    },
  );

  test(
    'workbook redownload uses files and presign without exporting',
    () async {
      final paths = <String>[];
      final interceptor = InterceptorsWrapper(
        onRequest: (options, handler) {
          paths.add(options.path);
          expect(options.method, 'GET');
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: 200,
              data: options.path.endsWith('presign')
                  ? {'url': 'https://example.com/book.xlsx'}
                  : {
                      'files': [
                        {'_id': 'book', 'fileName': 'Fişler.xlsx'},
                      ],
                    },
            ),
          );
        },
      );
      ApiClient().dio.interceptors.insert(0, interceptor);
      addTearDown(() => ApiClient().dio.interceptors.remove(interceptor));
      final service = ExcelService();
      final files = await service.listFiles();
      expect(
        await service.presignGet(files.single['_id'] as String),
        'https://example.com/book.xlsx',
      );
      expect(paths, ['/api/excel/files', '/api/excel/files/book/presign']);
    },
  );
}
