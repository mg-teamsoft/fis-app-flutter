import 'package:fis_app_flutter/app/widget/bottombar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final width in [390.0, 784.0]) {
    for (final scale in [1.0, 1.5, 3.0]) {
      testWidgets('bottom bar fits width=$width textScale=$scale', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(Size(width, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        var cameraTaps = 0;
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              bottomNavigationBar: WidgetBottomBar(
                currentIndex: 0,
                onTap: (_) {},
                onCameraPressed: () async {
                  cameraTaps++;
                },
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Fotoğraf'), findsOneWidget);
        await tester.tap(find.byIcon(Icons.camera_alt_rounded));
        expect(cameraTaps, 1);
      });
    }
  }
}
