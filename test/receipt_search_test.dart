import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/import/theme.dart';
import 'package:fis_app_flutter/app/services/api_client.dart';
import 'package:fis_app_flutter/app/utils/receipt_search.dart';
import 'package:fis_app_flutter/feature/model/receipt_model.dart';
import 'package:fis_app_flutter/feature/page/receipt_gallery_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

const names = ['ŞOK MARKET', 'İŞ MARKET', 'Büro Kırtasiye'];
final records = <Map<String, dynamic>>[
  {
    'id': 'one',
    'businessName': names[0],
    'receiptNumber': 'AB-0012',
    'totalAmount': 1250.50,
    'transactionDate': '2026-12-04',
    'processingStatus': 'COMPLETED',
    'exportStatus': 'NOT_EXPORTED',
    'canExport': true,
  },
  {
    'id': 'two',
    'businessName': names[1],
    'receiptNumber': 'CD-0042',
    'totalAmount': 250,
    'transactionDate': '2026-12-03',
    'processingStatus': 'COMPLETED',
    'exportStatus': 'EXPORTED',
    'canExport': false,
  },
  {
    'id': 'three',
    'businessName': names[2],
    'receiptNumber': 'KK-099',
    'totalAmount': 99.99,
    'transactionDate': '2026-12-04',
    'processingStatus': 'REVIEW_REQUIRED',
    'exportStatus': 'NOT_EXPORTED',
    'canExport': false,
  },
];

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));
  final receipt = ModelReceipt.fromJson(records.first);
  for (final query in [
    'ŞOK',
    'sok',
    '  şOk   market  ',
    'ab-0012',
    '0012',
    '1.250,50',
    '1250,50',
    '1250.50',
    '₺1.250,50',
    '04.12.2026',
    '4 aralık 2026',
    '04/12/2026',
    '2026-12-04',
    'şok 1250,50',
  ]) {
    test('receipt search supports $query', () {
      expect(ReceiptSearch.matches(receipt, query), isTrue);
    });
  }
  test('Turkish I variants normalize consistently', () {
    final business = ModelReceipt.fromJson(records[1]);
    for (final query in ['İŞ', 'IŞ', 'ış', 'is']) {
      expect(ReceiptSearch.matches(business, query), isTrue);
    }
  });
  test('empty/whitespace searches match and scattered letters do not', () {
    expect(ReceiptSearch.matches(receipt, '   '), isTrue);
    expect(ReceiptSearch.matches(receipt, 'mk'), isFalse);
    expect(ReceiptSearch.matches(receipt, 'şok 9999'), isFalse);
    expect(ReceiptSearch.matches(receipt, '05.12.2026'), isFalse);
  });
  test('date range is inclusive and excludes missing/outside dates', () {
    expect(
      ReceiptSearch.matches(
        receipt,
        '',
        from: DateTime(2026, 12, 4, 12),
        through: DateTime(2026, 12, 4),
      ),
      isTrue,
    );
    expect(
      ReceiptSearch.matches(receipt, '', from: DateTime(2026, 12, 5)),
      isFalse,
    );
    final missingDate = ModelReceipt.fromJson({
      ...records.first,
      'transactionDate': null,
    });
    expect(
      ReceiptSearch.matches(missingDate, '', through: DateTime(2026, 12, 4)),
      isFalse,
    );
  });

  Future<void> openGallery(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final interceptor = InterceptorsWrapper(
      onRequest: (request, handler) {
        handler.resolve(
          Response<dynamic>(
            requestOptions: request,
            statusCode: 200,
            data: request.path.endsWith('listReceiptListItems')
                ? records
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
  }

  void expectBusinesses(List<String> expected) {
    for (final name in names) {
      expect(
        find.text(name),
        expected.contains(name) ? findsOneWidget : findsNothing,
      );
    }
  }

  testWidgets(
    'search immediately shows only matches and clears back to receipts',
    (tester) async {
      await openGallery(tester);
      for (final query in ['sok', '1250,50', 'AB-0012']) {
        await tester.enterText(find.byType(TextField), query);
        await tester.pump();
        expectBusinesses([names[0]]);
        expect(find.byType(BackdropFilter), findsNothing);
      }
      await tester.enterText(find.byType(TextField), 'olmayanfirma');
      await tester.pump();
      expect(find.text('Sonuç bulunamadı.'), findsOneWidget);
      expectBusinesses([]);
      await tester.tap(find.byTooltip('Aramayı temizle'));
      await tester.pumpAndSettle();
      expectBusinesses(names);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'status filters and latest query are combined without stale results',
    (tester) async {
      await openGallery(tester);
      await tester.enterText(find.byType(TextField), 'market');
      await tester.pump();
      expectBusinesses([names[0], names[1]]);
      await Scrollable.ensureVisible(
        tester.element(find.widgetWithText(ChoiceChip, 'Aktarılan (1)')),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Aktarılan (1)'));
      await tester.pump();
      expectBusinesses([names[1]]);
      await tester.enterText(find.byType(TextField), 'sok');
      await tester.pump();
      expectBusinesses([]);
      expect(find.text('Sonuç bulunamadı.'), findsOneWidget);
      await Scrollable.ensureVisible(
        tester.element(find.widgetWithText(ChoiceChip, 'Tümü (3)')),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Tümü (3)'));
      await tester.pump();
      expectBusinesses([names[0]]);
    },
  );
  testWidgets('date range combines with query and survives text clearing', (
    tester,
  ) async {
    await openGallery(tester);
    await tester.enterText(find.byType(TextField), 'market');
    await tester.pump();
    await tester.tap(find.text('Tarih Aralığı Seç'));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(DateRangePickerDialog))).pop(
      DateTimeRange(
        start: DateTime(2026, 12, 4),
        end: DateTime(2026, 12, 4),
      ),
    );
    await tester.pumpAndSettle();
    expectBusinesses([names[0]]);
    await tester.tap(find.byTooltip('Aramayı temizle'));
    await tester.pumpAndSettle();
    expectBusinesses([names[0], names[2]]);
    await tester.tap(find.text('Temizle'));
    await tester.pumpAndSettle();
    expectBusinesses(names);
  });
  testWidgets(
    'select all is limited to search results and clearing resets selection',
    (tester) async {
      await openGallery(tester);
      await tester.enterText(find.byType(TextField), 'sok');
      await tester.pump();
      await tester.tap(find.text('Seçim Yap'));
      await tester.pump();
      await tester.tap(find.text('Tüm aktarılabilirleri seç'));
      await tester.pump();
      expect(find.textContaining('1/100 seçili'), findsOneWidget);
      expect(find.byType(Checkbox), findsOneWidget);
      await tester.tap(find.byTooltip('Aramayı temizle'));
      await tester.pumpAndSettle();
      expect(find.textContaining('0/100 seçili'), findsOneWidget);
      expectBusinesses(names);
    },
  );
  testWidgets('disposing after typing leaves no pending search update', (
    tester,
  ) async {
    await openGallery(tester);
    await tester.enterText(find.byType(TextField), 'sok');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}
