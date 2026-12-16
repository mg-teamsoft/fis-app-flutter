import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/import/theme.dart';
import 'package:fis_app_flutter/app/services/api_client.dart';
import 'package:fis_app_flutter/feature/page/receipt_table_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('warnings mark fields without exposing metadata or extras', (
    tester,
  ) async {
    final interceptor = InterceptorsWrapper(
      onRequest: (options, handler) {
        handler.resolve(
          Response<Map<String, dynamic>>(
            requestOptions: options,
            statusCode: 200,
            data: {
              'vatRates': [10, 20],
            },
          ),
        );
      },
    );
    ApiClient().dio.interceptors.insert(0, interceptor);
    addTearDown(() => ApiClient().dio.interceptors.remove(interceptor));
    final warnings = [
      'invalid_business_tax_number',
      'model_vat_disagrees_with_ocr',
      'vat_total_label_unreadable',
      'vat_table_not_verified',
      'incomplete_business_name',
      'unknown_future_warning',
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeApp.light,
        home: Scaffold(
          body: SingleChildScrollView(
            child: PageReceiptTable(
              data: {
                'businessName': 'FLYING TIGER CITYS',
                'businessTaxNo': null,
                'transactionDate': '07.11.2026',
                'receiptNumber': '0152',
                'kdvAmount': 134.24,
                'totalAmount': 810,
                'vatBreakdown': const [
                  {'vatRate': 10, 'vatAmount': 0.91},
                  {'vatRate': 20, 'vatAmount': 133.33},
                ],
                'extractionWarnings': warnings,
                'Diğer Alanlar': const {'internalData': 'should stay hidden'},
              },
              showErrors: false,
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final warning in warnings) {
      expect(find.textContaining(warning), findsNothing);
    }
    expect(find.textContaining('extractionWarnings'), findsNothing);
    expect(find.text('Diğer Alanlar'), findsNothing);
    expect(find.text('should stay hidden'), findsNothing);
    expect(find.text('⚠️ Şirket Adı'), findsOneWidget);
    expect(find.text('⚠️ Vergi No'), findsOneWidget);
    expect(find.text('⚠️ KDV Tutarı'), findsOneWidget);
    expect(find.text('⚠️ KDV detayları'), findsOneWidget);
    expect(find.text('Toplam Tutar'), findsOneWidget);

    final taxField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.errorText ==
              'Vergi numarası eksik veya hatalı; kontrol edin.',
    );
    await tester.ensureVisible(taxField);
    await tester.enterText(taxField, '123');
    await tester.pump();
    expect(find.text('⚠️ Vergi No'), findsOneWidget);
    await tester.enterText(taxField, '1234567890');
    await tester.pump();
    expect(find.text('⚠️ Vergi No'), findsNothing);
    expect(find.text('⚠️ KDV Tutarı'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
