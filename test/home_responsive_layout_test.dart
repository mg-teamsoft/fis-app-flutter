import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/import/theme.dart';
import 'package:fis_app_flutter/app/services/api_client.dart';
import 'package:fis_app_flutter/feature/page/home_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));

  for (final screen in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(402, 874),
    const Size(440, 956),
  ]) {
    for (final textScale in [1.0, 2.0]) {
      testWidgets(
        'dashboard fits recent receipts at $screen, text=$textScale',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = screen;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final interceptor = InterceptorsWrapper(
            onRequest: (options, handler) {
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'totalSpent': 810,
                    'monthlyLimitAmount': 5000,
                    'recentReceipts': [
                      {
                        'id': '1',
                        'businessName': 'Test Market',
                        'transactionDate': '2026-11-29',
                        'totalAmount': 810,
                      },
                    ],
                  },
                ),
              );
            },
          );
          ApiClient().dio.interceptors.insert(0, interceptor);
          addTearDown(() => ApiClient().dio.interceptors.remove(interceptor));
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeApp.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  padding: const EdgeInsets.only(top: 62, bottom: 34),
                  textScaler: TextScaler.linear(textScale),
                ),
                child: child!,
              ),
              home: Scaffold(
                appBar: AppBar(toolbarHeight: 72),
                bottomNavigationBar: const SizedBox(height: 106),
                body: const SafeArea(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: PageHome(),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final viewport = tester.getRect(find.byType(ListView));
          final heading = find.text('Son Fişler');
          if (screen.height >= 800 && textScale == 1) {
            expect(
              tester.getRect(heading).bottom,
              lessThanOrEqualTo(viewport.bottom),
            );
            expect(
              tester.getRect(find.text('Test Market')).bottom,
              lessThanOrEqualTo(viewport.bottom),
            );
            for (final label in ['Fiş Yükle', 'Excel Aç']) {
              final button = find.ancestor(
                of: find.text(label),
                matching: find.byType(ElevatedButton),
              );
              expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
            }
          } else {
            await tester.ensureVisible(heading);
            await tester.pumpAndSettle();
            expect(
              tester.getRect(heading).bottom,
              lessThanOrEqualTo(viewport.bottom),
            );
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          await tester.pumpAndSettle();
        },
      );
    }
  }
}
