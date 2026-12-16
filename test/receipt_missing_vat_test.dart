import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/import/theme.dart';
import 'package:fis_app_flutter/app/services/api_client.dart';
import 'package:fis_app_flutter/feature/page/receipt_result_page.dart';
import 'package:fis_app_flutter/feature/page/receipt_table_page.dart';
import 'package:fis_app_flutter/feature/widget/vat/vat_edit_dialog.dart';
import 'package:fis_app_flutter/model/receipt_flow_models.dart';
import 'package:fis_app_flutter/model/vat_detail.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

Map<String, dynamic> incompleteReceipt() => {
  'businessName': 'Test Kasap',
  'businessTaxNo': '1234567890',
  'receiptNumber': '1',
  'transactionDate': '23.11.2026',
  'totalAmount': 4860,
  'kdvAmount': 48.12,
  'transactionType': {'type': 'ALIŞVERİŞ', 'kdvRate': null},
  'paymentType': 'Kredi Kartı',
  'products': <dynamic>[],
  'vatBreakdown': <dynamic>[],
  'extractionWarnings': ['vat_evidence_incomplete'],
};

void main() {
  late Interceptor interceptor;
  RequestOptions? write;
  RequestOptions? patch;
  setUp(() {
    write = null;
    patch = null;
    interceptor = InterceptorsWrapper(
      onRequest: (options, handler) {
        if (options.path == '/api/excel/write') write = options;
        if (options.method == 'PATCH') patch = options;
        final Map<String, dynamic> data;
        if (options.path == '/api/receipts/vat-rates') {
          data = {
            'vatRates': [0, 1, 10, 20],
          };
        } else if (options.path == '/api/job/missing-vat') {
          data = {
            'job': {
              'jobId': 'missing-vat',
              'status': 'done',
              'queueState': 'DONE',
              'processingStatus': 'REVIEW_REQUIRED',
              'needsReview': true,
              'receipt': incompleteReceipt(),
            },
          };
        } else {
          data = {'status': 'success'};
        }
        handler.resolve(
          Response<Map<String, dynamic>>(
            requestOptions: options,
            statusCode: 200,
            data: data,
          ),
        );
      },
    );
    ApiClient().dio.interceptors.insert(0, interceptor);
  });
  tearDown(() => ApiClient().dio.interceptors.remove(interceptor));

  Future<void> selectRate(WidgetTester tester, String rate) async {
    final field = find.byType(DropdownButtonFormField<double>).first;
    await tester.ensureVisible(field);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.text('%$rate').last);
    await tester.pumpAndSettle();
  }

  for (final withWarnings in [true, false]) {
    testWidgets(
      'missing rate stays visible and editable; warnings=$withWarnings',
      (tester) async {
        Map<String, dynamic>? changed;
        final data = incompleteReceipt();
        if (!withWarnings) data.remove('extractionWarnings');
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeApp.light,
            home: Scaffold(
              body: SingleChildScrollView(
                child: PageReceiptTable(
                  data: data,
                  showErrors: false,
                  onChanged: (value) => changed = value,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final dropdown = tester.widget<DropdownButtonFormField<double>>(
          find.byType(DropdownButtonFormField<double>),
        );
        expect(dropdown.initialValue, isNull);
        expect(find.text('KDV oranı'), findsOneWidget);
        expect(find.text(VatDetail.missingRateMessage), findsOneWidget);
        expect(find.text('KDV oranı seçin.'), findsOneWidget);
        expect(changed, isNull); // Opening the screen never invents a VAT rate.
        await selectRate(tester, '1');
        expect(find.text(VatDetail.missingRateMessage), findsNothing);
        expect(find.text('⚠️ KDV detayları'), findsNothing);
        expect(changed!['KDV (%)'], '1');
        expect(changed!['vatBreakdown'], [
          {'vatRate': 1.0, 'vatAmount': 48.12},
        ]);
        await tester.ensureVisible(find.byTooltip('Satırı sil'));
        await tester.tap(find.byTooltip('Satırı sil'));
        await tester.pumpAndSettle();
        expect(find.text('KDV oranı'), findsOneWidget);
        expect(find.text(VatDetail.missingRateMessage), findsOneWidget);
        expect(changed!['vatBreakdown'], [
          {'vatRate': null, 'vatAmount': 48.12},
        ]);
        expect(changed!['KDV (%)'], '');
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('null breakdown rate is not converted into zero', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PageReceiptTable(
              data: {
                ...incompleteReceipt(),
                'vatBreakdown': const [
                  {'vatRate': null, 'vatAmount': 48.12},
                ],
              },
              showErrors: false,
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<DropdownButtonFormField<double>>(
            find.byType(DropdownButtonFormField<double>),
          )
          .initialValue,
      isNull,
    );
    expect(find.text(VatDetail.missingRateMessage), findsOneWidget);
  });

  test('missing and impossible VAT rates fail validation; explicit zero stays valid', () {
    expect(VatDetail.errors(<Map<String, dynamic>>[]), isNotEmpty);
    expect(
      VatDetail.errors([
        {'vatRate': null, 'vatAmount': 48.12},
      ]),
      isNotEmpty,
    );
    expect(
      VatDetail.errors([
        {'vatRate': 0, 'vatAmount': 48.12},
      ]),
      isNotEmpty,
    );
    expect(
      VatDetail.errors([
        {'vatRate': 101, 'vatAmount': 48.12},
      ]),
      isNotEmpty,
    );
    expect(
      VatDetail.errors([
        {'vatRate': 0, 'vatAmount': 0},
      ]),
      isEmpty,
    );
    expect(
      VatDetail.errors([
        {'vatRate': 1, 'vatAmount': 48.12},
      ]),
      isEmpty,
    );
  });

  testWidgets(
    'VAT dialog blocks missing rate then saves selected rate and existing amount',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<bool>(
                  context: context,
                  builder: (_) => const VatEditDialog(
                    id: 'receipt',
                    rows: [],
                    total: 48.12,
                  ),
                ),
                child: const Text('Düzenle'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Düzenle'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kaydet'));
      await tester.pump();
      expect(patch, isNull);
      await selectRate(tester, '1');
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();
      expect(patch!.data, {
        'vatBreakdown': [
          {'vatRate': 1.0, 'vatAmount': 48.12},
        ],
        'vatAmount': 48.12,
      });
      expect(find.byType(VatEditDialog), findsNothing);
    },
  );

  testWidgets(
    'review-required job blocks Excel until missing VAT is corrected',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 1600);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('missing_vat'),
      ))!;
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/receipt.jpg');
      await tester.runAsync(
        () => file.writeAsBytes(
          img.encodeJpg(img.Image(width: 100, height: 200)),
        ),
      );
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.white, BlendMode.src);
      final picture = recorder.endRecording();
      final pixels = picture.toImageSync(100, 200);
      picture.dispose();
      PaintingBinding.instance.imageCache.putIfAbsent(
        FileImage(file),
        () => OneFrameImageStreamCompleter(
          Future<ImageInfo>.value(ImageInfo(image: pixels)),
        ),
      );
      final item = SelectedItem(XFile(file.path))
        ..jobId = 'missing-vat'
        ..key = 'receipt-image';
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeApp.light,
          home: PageReceiptResult(items: [item]),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(find.text(VatDetail.missingRateMessage), findsOneWidget);
      final approve = find.text("Onayla ve Excel'e Yaz");
      await tester.tap(approve);
      await tester.pumpAndSettle();
      expect(write, isNull);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      await selectRate(tester, '1');
      expect(find.text(VatDetail.missingRateMessage), findsNothing);
      await tester.runAsync(() async {
        await tester.tap(approve);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      final receipt = (write!.data as Map)['receiptJson'] as Map;
      expect(receipt['vatRate'], 1);
      expect((receipt['transactionType'] as Map)['kdvRate'], 1);
      expect(receipt['vatBreakdown'], [
        {'vatRate': 1.0, 'vatAmount': 48.12},
      ]);
      expect(receipt['kdvAmount'], 48.12);
      expect(receipt['extractionWarnings'], isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
