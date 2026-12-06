import 'package:dsh_app/webcross/launch/webcross_glyph.g.dart';
import 'package:dsh_app/webcross/launch/webcross_motion.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WebCrossGlyph', () {
    test('extracts OrbitalMark and 8 WebCross wordmark letters cleanly', () {
      expect(WebCrossGlyph.mark.getBounds().width, greaterThan(850));
      expect(WebCrossGlyph.mark.getBounds().height, greaterThan(650));
      expect(WebCrossGlyph.launcherBox.width, closeTo(64.0, 0.01));
      expect(WebCrossGlyph.launcherBox.center.dx, closeTo(54.0, 0.01));
      expect(WebCrossGlyph.launcherBox.center.dy, closeTo(54.0, 0.01));
      expect(WebCrossGlyph.wordmarkLetters, hasLength(8));
      expect(WebCrossGlyph.wordmarkLetterBoxes, hasLength(8));
      for (var i = 1; i < WebCrossGlyph.wordmarkLetterBoxes.length; i++) {
        expect(
          WebCrossGlyph.wordmarkLetterBoxes[i].left,
          greaterThan(WebCrossGlyph.wordmarkLetterBoxes[i - 1].left),
          reason: 'wordmark letters stay ordered left-to-right',
        );
      }
    });
  });

  group('WebCrossMotion', () {
    test('total duration is 2.9 s and preview rest is 3.4 s', () {
      expect(WebCrossMotion.total, const Duration(milliseconds: 2900));
      expect(WebCrossMotion.previewRest, const Duration(milliseconds: 3400));
    });

    test('polar tips are 180-degree symmetric around mark centre', () {
      final top = WebCrossMotion.topNeedleTip - WebCrossGlyph.markCentre;
      final bot = WebCrossMotion.bottomNeedleTip - WebCrossGlyph.markCentre;
      expect((top + bot).distance, lessThan(0.1));
    });

    test('timeline values stay finite and bounded across 0..2900 ms', () {
      for (var ms = 0; ms <= 2900; ms += 50) {
        final t = ms.toDouble();
        expect(WebCrossMotion.ignition(t), inInclusiveRange(0.0, 1.0));
        expect(WebCrossMotion.orbitProgress(t), inInclusiveRange(0.0, 1.0));
        expect(WebCrossMotion.meridianProgress(t), inInclusiveRange(0.0, 1.0));
        expect(WebCrossMotion.solidified(t), inInclusiveRange(0.0, 1.0));
        expect(WebCrossMotion.sealFlash(t), inInclusiveRange(0.0, 1.0));
        expect(WebCrossMotion.gapPulse(t), inInclusiveRange(0.0, 1.0));
        expect(WebCrossMotion.haloStrength(t), inInclusiveRange(0.0, 1.0));
        expect(WebCrossMotion.settled(t), inInclusiveRange(0.0, 1.0));
        expect(WebCrossMotion.guideAlpha(t), inInclusiveRange(0.0, 1.0));
        expect(WebCrossMotion.lockScaleBounce(t).isFinite, isTrue);
        expect(WebCrossMotion.lockTilt(t).isFinite, isTrue);
      }
    });

    test('lock-on peak, wordmark stagger, sheen window, and rest frame align', () {
      expect(WebCrossMotion.ignition(120), greaterThan(0.5));
      expect(WebCrossMotion.solidified(1000), 0.0);
      expect(WebCrossMotion.solidified(1600), 1.0);
      expect(WebCrossMotion.lockScaleBounce(1320), closeTo(1.0, 0.05));
      expect(WebCrossMotion.lockScaleBounce(2900), closeTo(1.0, 0.001));
      expect(WebCrossMotion.lockTilt(2900).abs(), lessThan(0.001));

      // Wordmark letters stagger left-to-right and finish cleanly before rest.
      final firstEarly = WebCrossMotion.letterState(1860, 0);
      final lastEarly = WebCrossMotion.letterState(1860, 7);
      expect(firstEarly.opacity, greaterThan(lastEarly.opacity));
      expect(WebCrossMotion.letterState(2900, 7).opacity, 1.0);
      expect(WebCrossMotion.letterState(2900, 7).dy, closeTo(0.0, 0.001));
      expect(WebCrossMotion.pocketState(2900).opacity, 1.0);

      // Signature 110° sheen sweeps during Act 5 and finishes before rest.
      expect(WebCrossMotion.sheenPosition(2000), isNull);
      expect(WebCrossMotion.sheenPosition(2520), isNotNull);
      expect(WebCrossMotion.sheenPosition(2900), isNull);
      expect(WebCrossMotion.guideAlpha(2900), 0.0);
      expect(WebCrossMotion.settled(2900), 1.0);
    });
  });
}
