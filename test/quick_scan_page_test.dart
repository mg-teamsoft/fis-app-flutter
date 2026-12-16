import 'package:fis_app_flutter/app/services/quick_scan_queue.dart';
import 'package:fis_app_flutter/feature/page/quick_scan_page.dart';
import 'package:fis_app_flutter/feature/widget/quick_scan_stats.dart';
import 'package:fis_app_flutter/model/quick_scan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

ScanSessionCounts sampleCounts() {
  LocalScan scan(String id) => LocalScan(
    clientScanId: id,
    scanSessionId: 'session',
    userId: 'owner',
    originalImagePath: 'image',
  );
  final processing = scan('processing')..backendJobId = 'job';
  final exported = scan('exported')
    ..backendJobId = 'export-job'
    ..job = QuickJob({
      'jobId': 'export-job',
      'queueState': 'DONE',
      'receiptId': 'receipt',
      'receiptStatus': {
        'processingStatus': 'COMPLETED',
        'exportStatus': 'EXPORTED',
      },
    });
  return ScanSessionCounts([
    scan('captured'),
    scan('waiting')..status = LocalScanStatus.readyToUpload,
    processing,
    exported,
    scan('review')..status = LocalScanStatus.reviewRequired,
    scan('failed')..status = LocalScanStatus.failed,
    scan('uploading')..status = LocalScanStatus.uploading,
    scan('discarded')..status = LocalScanStatus.discarded,
  ]);
}

void main() {
  for (final width in [320.0, 390.0, 800.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'counter cards put title above centered value at width=$width scale=$scale',
        (tester) async {
          tester.view.physicalSize = Size(width, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(
            MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: QuickScanStats(counts: sampleCounts()),
                  ),
                ),
              ),
            ),
          );
          expect(find.byType(Card), findsNWidgets(5));
          for (final item in {
            'Çekilen': 8,
            'İşleniyor': 4,
            "Excel'e Aktarıldı": 1,
            'Kontrol Gerekli': 1,
            'Hata': 1,
          }.entries) {
            final title = find.text(item.key);
            final card = find.ancestor(of: title, matching: find.byType(Card));
            final value = find.descendant(
              of: card,
              matching: find.text('${item.value}'),
            );
            expect(value, findsOneWidget);
            expect(
              tester.getBottomLeft(title).dy,
              lessThan(tester.getTopLeft(value).dy),
            );
            expect(
              tester.getCenter(value).dx,
              closeTo(tester.getCenter(card).dx, 1),
            );
          }
          Rect cardRect(String title) => tester.getRect(
            find.ancestor(of: find.text(title), matching: find.byType(Card)),
          );
          expect(
            cardRect('Çekilen').top,
            closeTo(cardRect("Excel'e Aktarıldı").top, 1),
          );
          expect(
            cardRect('Hata').top,
            closeTo(cardRect('Kontrol Gerekli').top, 1),
          );
          expect(
            cardRect('Hata').top,
            closeTo(cardRect('Çekilen').top, 1),
          );
          expect(find.text('Hazırlanıyor'), findsNothing);
          expect(find.text('Yükleme bekliyor'), findsNothing);
          expect(find.text('Elendi'), findsNothing);
          expect(
            tester
                .widgetList<Card>(find.byType(Card))
                .map((card) => card.color)
                .toSet(),
            hasLength(5),
          );
          final populatedHeight = tester
              .getSize(find.byType(QuickScanStats))
              .height;
          await tester.pumpWidget(
            MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(12),
                  child: QuickScanStats(counts: ScanSessionCounts([])),
                ),
              ),
            ),
          );
          expect(find.byType(Card), findsNWidgets(5));
          expect(find.text('Hata'), findsOneWidget);
          expect(find.text('Kontrol Gerekli'), findsOneWidget);
          // The state transition must not add a second row.
          expect(
            tester.getSize(find.byType(QuickScanStats)).height,
            equals(populatedHeight),
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
  testWidgets(
    'finish returns straight to receipts without a dialog and keeps queue alive',
    (tester) async {
      final queue = QuickScanQueue(
        config: const QuickScanConfig(automatic: false),
      );
      addTearDown(queue.dispose);
      bool? result;
      await tester.pumpWidget(
        ChangeNotifierProvider<QuickScanQueue>.value(
          value: queue,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    result = await Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (_) => const QuickScanPage(),
                      ),
                    );
                    if (context.mounted && (result ?? false)) {
                      await Navigator.of(context).pushReplacement<void, void>(
                        MaterialPageRoute(
                          builder: (_) => const Scaffold(body: Text('Fişler')),
                        ),
                      );
                    }
                  },
                  child: const Text('Fotoğraf'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Fotoğraf'));
      await tester.pumpAndSettle();
      expect(find.byType(QuickScanStats), findsOneWidget);
      await tester.tap(find.text('Taramayı Bitir'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(QuickScanPage), findsNothing);
      expect(find.text('Fişler'), findsOneWidget);
      void listener() {}
      expect(() => queue.addListener(listener), returnsNormally);
      queue.removeListener(listener);
      expect(tester.takeException(), isNull);
    },
  );
  for (final size in [const Size(390, 568), const Size(800, 390)]) {
    testWidgets('scan page fits small and landscape screens: $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final queue = QuickScanQueue(
        config: const QuickScanConfig(automatic: false),
      );
      addTearDown(queue.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider<QuickScanQueue>.value(
          value: queue,
          child: const MaterialApp(home: QuickScanPage()),
        ),
      );
      await tester.pumpAndSettle();
      final capture = tester.getRect(find.text('Fişi çek'));
      expect(capture.top, greaterThanOrEqualTo(0));
      expect(capture.bottom, lessThanOrEqualTo(size.height));
      expect(find.byType(Card), findsNWidgets(5));
      expect(find.text('Hata'), findsOneWidget);
      expect(find.text('Kontrol Gerekli'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
