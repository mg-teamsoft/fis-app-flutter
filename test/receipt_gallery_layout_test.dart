import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:fis_app_flutter/app/import/theme.dart';
import 'package:fis_app_flutter/app/services/api_client.dart';
import 'package:fis_app_flutter/feature/page/receipt_gallery_page.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('tr_TR');
    final loader = FontLoader('Manrope')
      ..addFont(
        File('assets/fonts/static/Manrope-Regular.ttf')
            .readAsBytes()
            .then(ByteData.sublistView),
      );
    await loader.load();
    if (const bool.fromEnvironment('CAPTURE_GALLERY_PREVIEWS')) {
      final icons = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await icons.load();
    }
  });
  for (final size in [
    const Size(390, 900),
    const Size(1100, 1000),
    const Size(390, 568),
  ]) {
    testWidgets(
      'gallery responsive actions, centered title and selection state at $size',
      (tester) async {
        tester.view.physicalSize = size;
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
                    ? [
                        for (var i = 0; i < 3; i++)
                          {
                            'id': '$i',
                            'businessName': 'Örnek Market $i',
                            'receiptNumber': '$i',
                            'transactionDate': i == 2
                                ? '2026-11-03'
                                : '2026-12-04',
                            'totalAmount': 850,
                            'processingStatus': 'COMPLETED',
                            'exportStatus': 'NOT_EXPORTED',
                            'canExport': true,
                          },
                      ]
                    : <dynamic>[],
              ),
            );
          },
        );
        ApiClient().dio.interceptors.insert(0, interceptor);
        addTearDown(() => ApiClient().dio.interceptors.remove(interceptor));
        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeApp.light,
            home: RepaintBoundary(
              key: boundaryKey,
              child: const Scaffold(
                body: SafeArea(child: PageReceiptGallery()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.getCenter(find.text('Fişler')).dx,
          closeTo(size.width / 2, 1),
        );
        expect(find.textContaining('Yüklenen filtre kapsamı'), findsNothing);
        for (final label in [
          'Tümü (3)',
          'Aktarılabilir (3)',
          'Kontrol gerekli (0)',
          'Hatalı (0)',
          'Aktarılan (0)',
        ]) {
          expect(find.widgetWithText(ChoiceChip, label), findsOneWidget);
        }
        expect(find.byTooltip('Listeyi yenile'), findsNothing);
        expect(
          find.text('Bekleyen ve hatalı taramaları görüntüle'),
          findsNothing,
        );
        expect(find.byType(ChoiceChip), findsNWidgets(5));
        expect(
          find.widgetWithText(ChoiceChip, 'Eski aktarım geçmişi bilinmiyor'),
          findsNothing,
        );
        expect(
          find.widgetWithText(ChoiceChip, 'Son aktarım sonucu belirsiz'),
          findsNothing,
        );
        await tester.tap(find.text('Seçim Yap'));
        await tester.pumpAndSettle();
        expect(find.text('Seçim açık'), findsNothing);
        final exit = find.ancestor(
          of: find.text('Seçimden çık'),
          matching: find.byWidgetPredicate((widget) => widget is TextButton),
        );
        final button = tester.widget<TextButton>(exit);
        expect(button.style!.backgroundColor!.resolve({}), Colors.red.shade700);
        final all = tester.getRect(find.text('Tüm aktarılabilirleri seç'));
        final clear = tester.getRect(find.text('Seçimleri kaldır'));
        final export = tester.getRect(find.text("Excel'e aktar"));
        if (size.width > 600) {
          expect(all.center.dy, closeTo(clear.center.dy, 1));
          expect(all.right, lessThan(clear.left));
        } else {
          expect(all.bottom, lessThan(clear.top));
        }
        final exportButton = find.ancestor(
          of: find.text("Excel'e aktar"),
          matching: find.byWidgetPredicate((widget) => widget is FilledButton),
        );
        final panel = find
            .ancestor(of: exportButton, matching: find.byType(Container))
            .first;
        expect(
          tester.getRect(exportButton).right,
          closeTo(tester.getRect(panel).right - 12, 1),
        );
        final summary = tester.getRect(find.textContaining('0/100 seçili'));
        expect(summary.center.dy, closeTo(export.center.dy, 1));
        expect(summary.right, lessThan(export.left));
        expect(clear.bottom, lessThan(export.top));
        if (size.height > 600) {
          final checkbox = tester.getRect(find.byType(Checkbox).first);
          final business = tester.getRect(find.text('Örnek Market 0'));
          expect(checkbox.center.dy, closeTo(business.center.dy, 1));
          expect(checkbox.right, lessThan(business.left));
        }
        expect(tester.takeException(), isNull);
        if (const bool.fromEnvironment('CAPTURE_GALLERY_PREVIEWS') &&
            size.height > 600) {
          final boundary =
              boundaryKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final screenshot = await boundary.toImage();
            final bytes = await screenshot.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File('/tmp/gallery_${size.width.toInt()}.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
            screenshot.dispose();
          });
        }
        await tester.ensureVisible(find.text('Seçimden çık'));
        await tester.tap(find.text('Seçimden çık'));
        await tester.pumpAndSettle();
        expect(find.text('Seçim Yap'), findsOneWidget);
        expect(find.text('Tüm aktarılabilirleri seç'), findsNothing);
      },
    );
  }
}
