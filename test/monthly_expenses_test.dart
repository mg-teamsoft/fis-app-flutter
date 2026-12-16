import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/import/theme.dart';
import 'package:fis_app_flutter/app/services/receipt_api_service.dart';
import 'package:fis_app_flutter/feature/model/monthly_expenses.dart';
import 'package:fis_app_flutter/feature/model/receipt_model.dart';
import 'package:fis_app_flutter/feature/page/monthly_expenses_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

ModelReceipt receipt(String id, DateTime? date, double amount, {double? vat}) =>
    ModelReceipt(
      id: id,
      businessName: 'İşletme $id',
      receiptNumber: id,
      totalAmount: amount,
      transactionDate: date,
      vatAmount: vat,
    );

class _ReceiptAdapter implements HttpClientAdapter {
  RequestOptions? request;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    request = options;
    return ResponseBody.fromString(
      '{"items":[{"id":"r1","totalAmount":"120.50",'
      '"transactionDate":"2026-01-02T12:00:00", "vatAmount":"20.50","vatRate":20, "vatBreakdown":[{"vatRate":20,"vatAmount":"20.50"}]}]}',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));

  test(
    'Only the selected month is grouped, including leap day and empty days',
    () {
      final data = MonthlyExpenses(DateTime(2024, 2), [
        receipt('a', DateTime(2024, 2, 29, 10), 100, vat: 10),
        receipt('b', DateTime(2024, 2, 29, 12), 200, vat: 20),
        receipt('previous', DateTime(2024, 1, 31), 999),
        receipt('next', DateTime(2024, 3), 999),
        receipt('year', DateTime(2023, 2, 28), 999),
        receipt('undated', null, 999),
      ]);
      expect(data.days, hasLength(29));
      expect(data.totalForDay(1), 0);
      expect(data.totalForDay(29), 300);
      expect(data.days.last.first.id, 'b');
      expect(data.total, 300);
      expect(data.totalVat, 30);
    },
  );

  test(
    'Unknown VAT remains distinct from zero and partial sums are hidden',
    () {
      final missing = ModelReceipt.fromJson({'totalAmount': 100});
      final zero = ModelReceipt.fromJson({'vatAmount': 0});
      expect(missing.vatAmount, isNull);
      expect(zero.vatAmount, 0);
      final mixed = ModelReceipt.fromJson({
        'vatAmount': '145',
        'vatBreakdown': [
          {'vatRate': 10, 'vatAmount': '45'},
          {'vatRate': '20', 'vatAmount': 100},
        ],
      });
      expect(mixed.vatBreakdown.map((vat) => vat.vatRate), [10, 20]);
      expect(mixed.vatBreakdown.map((vat) => vat.vatAmount), [45, 100]);
      expect(
        MonthlyExpenses(DateTime(2026), [
          receipt('a', DateTime(2026), 100, vat: 0),
        ]).totalVat,
        0,
      );
      expect(
        MonthlyExpenses(DateTime(2026), [
          receipt('a', DateTime(2026), 100, vat: 10),
          receipt('b', DateTime(2026, 1, 2), 100),
        ]).totalVat,
        isNull,
      );
    },
  );

  test(
    'Month parameters and VAT are passed through the receipt list API',
    () async {
      final adapter = _ReceiptAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://example.invalid'))
        ..httpClientAdapter = adapter;
      addTearDown(dio.close);
      final service = ReceiptApiService(dio: dio);
      final results = await service.listReceipts(month: DateTime(2026));
      expect(adapter.request!.path, '/api/receipts/listReceiptListItems');
      expect(adapter.request!.queryParameters, {'year': 2026, 'month': 1});
      expect(results.single.totalAmount, 120.50);
      expect(results.single.vatAmount, 20.50);
      expect(results.single.vatRate, 20);
      expect(results.single.vatBreakdown.single.vatRate, 20);
      expect(results.single.vatBreakdown.single.vatAmount, 20.50);
      await service.listReceipts();
      expect(adapter.request!.queryParameters, isEmpty);
    },
  );

  for (final dark in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('Daily selection at 320px, dark=$dark, scale=$scale', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 1000);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var calls = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? ThemeApp.dark : ThemeApp.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: PageMonthlyExpenses(
              month: DateTime(2024, 2),
              loadReceipts: (month) async {
                calls++;
                expect(month, DateTime(2024, 2));
                return [
                  receipt('first', DateTime(2024, 2), 100, vat: 0),
                  receipt('leap', DateTime(2024, 2, 29), 200, vat: 20),
                ];
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('300,00'), findsOneWidget);
        final last = find.byKey(const ValueKey('expense-day-29'));
        await tester.ensureVisible(last);
        await tester.tap(last);
        await tester.pumpAndSettle();
        final leapReceipt = find.text('İşletme leap');
        await tester.ensureVisible(leapReceipt);
        expect(leapReceipt, findsOneWidget);
        expect(find.text('İşletme first'), findsNothing);
        expect(find.textContaining('29 Şubat 2024'), findsOneWidget);
        final emptyDay = find.byKey(const ValueKey('expense-day-2'));
        await tester.ensureVisible(emptyDay);
        await tester.tap(emptyDay);
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.text('Bu güne ait harcama bulunmuyor.'),
        );
        expect(find.text('Bu güne ait harcama bulunmuyor.'), findsOneWidget);
        expect(calls, 1); // Day changes reuse the monthly response.
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('A failed request can be retried and an empty month is usable', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: PageMonthlyExpenses(
          month: DateTime(2024, 2),
          loadReceipts: (_) async {
            if (++calls == 1) throw Exception('Offline');
            return [];
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Harcamalar yüklenemedi.'), findsOneWidget);
    await tester.tap(find.text('Tekrar dene'));
    await tester.pumpAndSettle();
    expect(find.text('Bu aya ait harcama bulunmuyor.'), findsOneWidget);
    expect(calls, 2);
    expect(tester.takeException(), isNull);
  });
}
