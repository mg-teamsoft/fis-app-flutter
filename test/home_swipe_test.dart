import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/import/theme.dart';
import 'package:fis_app_flutter/app/services/api_client.dart';
import 'package:fis_app_flutter/feature/page/home_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() => initializeDateFormatting('tr_TR'));
  testWidgets('dashboard swipes follow arrow direction and month bounds', (
    tester,
  ) async {
    final requested = <DateTime>[];
    final interceptor = InterceptorsWrapper(
      onRequest: (options, handler) {
        requested.add(
          DateTime(
            options.queryParameters['year'] as int,
            options.queryParameters['month'] as int,
          ),
        );
        handler.resolve(
          Response<dynamic>(
            requestOptions: options,
            statusCode: 200,
            data: {
              'totalSpent': 0,
              'monthlyLimitAmount': 100,
              'recentReceipts': <Map<String, dynamic>>[],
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
        home: const Scaffold(body: PageHome()),
      ),
    );
    Future<void> settle() async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
    }

    await settle();
    final now = DateTime.now();
    final current = DateTime(now.year, now.month);
    expect(requested.last, current);
    final surface = find.byKey(const ValueKey('dashboard-month-swipe'));
    Future<void> swipe(double dx) async {
      await tester.dragFrom(tester.getCenter(surface), Offset(dx, 0));
      await settle();
    }

    await swipe(-200);
    expect(requested, [current]); // Future months remain unavailable.
    await swipe(200);
    expect(requested.last, DateTime(now.year, now.month - 1));
    await swipe(-200);
    expect(requested.last, current);
    await tester.tap(find.byTooltip('Önceki ay'));
    await settle();
    expect(requested.last, DateTime(now.year, now.month - 1));
    for (var i = 0; i < 11; i++) {
      await swipe(200);
    }
    expect(requested.last, DateTime(now.year, now.month - 12));
    final count = requested.length;
    await swipe(200);
    expect(requested.length, count);
    await tester.dragFrom(tester.getCenter(surface), const Offset(0, -120));
    await settle();
    expect(requested.length, count);
    expect(tester.takeException(), isNull);
  });
}
