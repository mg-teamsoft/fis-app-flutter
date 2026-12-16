import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/services/api_client.dart';
import 'package:fis_app_flutter/app/services/excel_service.dart';
import 'package:fis_app_flutter/app/services/receipt_api_service.dart';
import 'package:fis_app_flutter/feature/model/receipt_detail_model.dart';
import 'package:fis_app_flutter/feature/widget/vat/vat_edit_dialog.dart';
import 'package:fis_app_flutter/model/vat_detail.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test(
    'detail prefers the supplied breakdown without inferring a legacy rate',
    () {
      final receipt = ModelReceiptDetail.fromJson({
        'vatAmount': 65,
        'vatRate': 0,
        'vatBreakdown': [
          {'vatRate': 1, 'vatAmount': 5},
          {'vatRate': 10, 'vatAmount': 20},
          {'vatRate': 20, 'vatAmount': 40},
        ],
      });
      expect(receipt.vatBreakdown.map((r) => r.vatAmount), [5, 20, 40]);
      final legacy = ModelReceiptDetail.fromJson({'vatAmount': 40});
      expect(legacy.vatBreakdown, isEmpty);
      expect(legacy.vatRate, 0);
    },
  );

  test('breakdown rejects duplicate rates, negative and nonfinite amounts', () {
    expect(
      VatDetail.errors([
        {'vatRate': 10, 'vatAmount': 0},
        {'vatRate': 10, 'vatAmount': -1},
      ]),
      hasLength(2),
    );
    expect(
      VatDetail.errors([
        {'vatRate': 1, 'vatAmount': double.nan},
      ]),
      isNotEmpty,
    );
    expect(VatDetail.number('40,50'), 40.5);
  });

  test(
    'rate API uses server options and PATCH sends numeric detail totals',
    () async {
      final dio = Dio();
      RequestOptions? patch;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.method == 'PATCH') patch = options;
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                statusCode: 200,
                data: options.method == 'GET'
                    ? {
                        'vatRates': [5, 15],
                      }
                    : {},
              ),
            );
          },
        ),
      );
      final service = ReceiptApiService(dio: dio);
      expect(await service.getVatRates(), [5, 15]);
      await service.updateVat(
        'r1',
        [
          {'vatRate': 5.0, 'vatAmount': 40.5},
        ],
        40.5,
      );
      expect(patch!.path, '/api/receipts/r1');
      expect(patch!.data, {
        'vatBreakdown': [
          {'vatRate': 5, 'vatAmount': 40.5},
        ],
        'vatAmount': 40.5,
      });
    },
  );

  test('OCR breakdown survives writing with legacy rate zero', () async {
    RequestOptions? write;
    final interceptor = InterceptorsWrapper(
      onRequest: (options, handler) {
        write = options;
        handler.resolve(
          Response<Map<String, dynamic>>(
            requestOptions: options,
            statusCode: 200,
            data: {'status': 'success'},
          ),
        );
      },
    );
    ApiClient().dio.interceptors.insert(0, interceptor);
    addTearDown(() => ApiClient().dio.interceptors.remove(interceptor));
    final rows = [
      {'vatRate': 1, 'vatAmount': 5},
      {'vatRate': 10, 'vatAmount': 20},
      {'vatRate': 20, 'vatAmount': 40},
    ];
    expect(
      await ExcelService().pushReceipt('photo', {
        'kdvAmount': 65,
        'vatRate': 0,
        'vatBreakdown': rows,
      }),
      isTrue,
    );
    final payload = write!.data as Map<String, dynamic>;
    final receipt = payload['receiptJson'] as Map<String, dynamic>;
    expect(receipt['vatBreakdown'], rows);
    expect(receipt['kdvAmount'], 65);
  });

  testWidgets(
    'editor preserves old rates, prevents duplicate choices and saves comma amounts',
    (tester) async {
      RequestOptions? patch;
      final interceptor = InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.method == 'PATCH') patch = options;
          handler.resolve(
            Response<Map<String, dynamic>>(
              requestOptions: options,
              statusCode: 200,
              data: options.method == 'GET'
                  ? {
                      'vatRates': [1, 10, 20],
                    }
                  : {},
            ),
          );
        },
      );
      ApiClient().dio.interceptors.insert(0, interceptor);
      addTearDown(() => ApiClient().dio.interceptors.remove(interceptor));
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<bool>(
                  context: context,
                  builder: (_) => const VatEditDialog(
                    id: 'r1',
                    total: 40,
                    rows: [
                      {'vatRate': 8.0, 'vatAmount': 40.0},
                      {'vatRate': 10.0, 'vatAmount': 0.0},
                    ],
                  ),
                ),
                child: const Text('Aç'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Aç'));
      await tester.pumpAndSettle();
      expect(find.text('%8'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, '-1');
      await tester.tap(find.text('Kaydet'));
      await tester.pump();
      expect(patch, isNull);
      expect(find.byType(VatEditDialog), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, '40,50');
      await tester.pump();
      expect(find.textContaining('Toplam KDV ile fark:'), findsOneWidget);
      expect(find.byIcon(Icons.add), findsNothing);
      final dropdowns = tester
          .widgetList<DropdownButton<double>>(
            find.byType(DropdownButton<double>),
          )
          .toList();
      expect(dropdowns, hasLength(2));
      expect(
        dropdowns[1].items!.map((item) => item.value),
        isNot(contains(8.0)),
      );
      await tester.tap(find.byTooltip('Satırı sil').last);
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, '40,50');
      await tester.tap(find.text('Kaydet'));
      await tester.pumpAndSettle();
      expect(patch!.data, {
        'vatBreakdown': [
          {'vatRate': 8.0, 'vatAmount': 40.5},
        ],
        'vatAmount': 40.5,
      });
      expect(find.byType(VatEditDialog), findsNothing);
    },
  );
}
