import 'dart:ui' as ui;

import 'package:dsh_app/webcross/launch/webcross_painter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<ui.Image> makeStubIcon() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(const Rect.fromLTWH(0, 0, 64, 64), Paint()..color = const Color(0xFFFFFFFF));
    final picture = recorder.endRecording();
    final image = await picture.toImage(64, 64);
    picture.dispose();
    return image;
  }

  testWidgets('WebCrossLaunchPainter paints every act in light and dark modes without error', (tester) async {
    final stubIcon = await makeStubIcon();
    addTearDown(stubIcon.dispose);

    for (final dark in [false, true]) {
      final scene = WebCrossLaunchScene(dark: dark, icon: dark ? null : stubIcon);
      addTearDown(scene.dispose);

      for (final progress in [0.0, 0.06, 0.22, 0.45, 0.56, 0.72, 0.88, 1.0]) {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: SizedBox(
                width: 390,
                height: 844,
                child: CustomPaint(
                  painter: WebCrossLaunchPainter(
                    scene: scene,
                    cover: Rect.fromCenter(center: const Offset(195, 422), width: 160, height: 160),
                    progress: AlwaysStoppedAnimation<double>(progress),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('WebCrossLaunchPainter adapts to landscape and compact preview bounds', (tester) async {
    final scene = WebCrossLaunchScene(dark: false);
    addTearDown(scene.dispose);

    for (final size in [const Size(844, 390), const Size(110, 220)]) {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: CustomPaint(
                painter: WebCrossLaunchPainter(
                  scene: scene,
                  cover: Rect.fromCenter(center: size.center(Offset.zero), width: 160, height: 160),
                  progress: const AlwaysStoppedAnimation<double>(1.0),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    }
  });
}
