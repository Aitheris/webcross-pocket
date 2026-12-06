// WebCross Pocket default launch animation (2.9 s): Orbital Cross Lock-on.
//
// Stage: 390 × 844 virtual portrait phone centred on the system's 160 × 160
// launch icon square at (195, 422), scaled uniformly so landscape and short
// screens never clip. Pure math and seeded deterministic particles live here;
// canvas rendering lives in `webcross_painter.dart`.
//
//   0–360      Act 1: system plate fades, mark gathers inward to an oxide-orange ignition core
//   320–1180   Act 2: equatorial horizon slices out; 180° point-symmetric dual orbits sweep
//                     around the wings and core, halting crisply at the lower-left gap
//   1020–1680  Act 3: -12.4° polar needles pierce outward; at 1320 ms the orbital energy
//                     solidifies into the crisp OrbitalMark with a damped detent lock
//   1620–2320  Act 4: lockup rises & settles (0.82×); vector `WebCross` letters stagger in
//                     along the baseline, followed by the tracked `POCKET` kicker
//   2280–2900  Act 5: signature 110° warm-orange specular sheen sweeps mark & wordmark,
//                     resting at the final brand lockup (also reused at progress = 1.0)

import 'dart:math' as math;
import 'dart:ui' show Offset, Path;

import 'package:flutter/animation.dart';

import 'webcross_glyph.g.dart';

abstract final class WebCrossMotion {
  /// Total duration of the default launch motion.
  static const total = Duration(milliseconds: 2900);

  /// Preview hold duration (`total` + 500 ms rest before fade-out).
  static const previewRest = Duration(milliseconds: 3400);

  // Virtual stage geometry matching the host launch overlay.
  static const cx = 195.0;
  static const cy = 422.0;

  /// System launch icon square on the stage.
  static const icon = 160.0;

  /// Visible 72 units of Android's 108 adaptive-icon grid fill [icon].
  static const iconGrid = 72.0;

  /// Width of [WebCrossGlyph.launcherMark] inside the 108 grid.
  static const launcherSpan = 64.0;

  /// Stage pixels per `icon.svg` (1024×1024) source unit at rest, matching the
  /// launcher icon's exact scale so the system-splash handoff never jumps.
  static final double markScale = (launcherSpan / iconGrid * icon) / WebCrossGlyph.markBox.width;

  /// Stage half-width of the OrbitalMark at rest.
  static final double markHalfW = WebCrossGlyph.markBox.width * markScale / 2;

  /// Stage half-height of the OrbitalMark at rest.
  static final double markHalfH = WebCrossGlyph.markBox.height * markScale / 2;

  // Timeline windows (ms).
  static const plate = (0.0, 220.0);
  static const gather = (0.0, 320.0);
  static const ignite = (0.0, 380.0);
  static const horizon = (320.0, 660.0);
  static const orbit = (460.0, 1160.0);
  static const gapSpark = (1080.0, 1340.0);
  static const meridian = (1020.0, 1350.0);
  static const lockAt = 1320.0;
  static const solidify = (1260.0, 1580.0);
  static const seal = (1280.0, 1660.0);
  static const settle = (1620.0, 2120.0);
  static const guideOut = (2120.0, 2360.0);
  static const wordmarkStart = 1780.0;
  static const letterGap = 32.0;
  static const letterDur = 240.0;
  static const pocket = (2040.0, 2320.0);
  static const sheen = (2280.0, 2760.0);

  /// Final lockup lift and scale (progress = 1.0).
  static const rise = 36.0;
  static const lockScale = 0.82;

  /// Wordmark width on the stage (before [lockScale]).
  static const wordmarkWidth = 176.0;
  static final double wordmarkHeight =
      wordmarkWidth * (WebCrossGlyph.wordmarkCanvas.height / WebCrossGlyph.wordmarkCanvas.width);

  /// Vertical offset from stage centre [cy] to the top of `WebCross` wordmark (in lockup frame).
  static final double wordmarkTop = markHalfH + 26.0;

  /// Vertical offset from stage centre [cy] to the `POCKET` sub-label centre (in lockup frame).
  static final double pocketTop = wordmarkTop + wordmarkHeight + 12.0;

  /// Sub-label font size on the virtual stage.
  static const pocketSize = 10.5;

  // WebCross motion curves (`--ease-expo` and `--ease-default` from user-design.md).
  static const expoCurve = Cubic(0.16, 1.0, 0.3, 1.0);
  static const defaultCurve = Cubic(0.4, 0.0, 0.2, 1.0);
  static const orbitCurve = Cubic(0.28, 0.04, 0.22, 1.0);

  // Key landmarks in `icon.svg` (1024×1024) source coordinates.
  static const coreRadius = 174.0;
  static const topNeedleTip = Offset(435.67, 165.61);
  static const bottomNeedleTip = Offset(588.29, 858.35);
  static const gapEndpoint = Offset(343.0, 548.0);

  /// Maps an `icon.svg` (1024×1024) point onto the virtual stage centred at ([cx], [cy]).
  static Offset markPoint(double sx, double sy) => Offset(
    cx + (sx - WebCrossGlyph.markCentre.dx) * markScale,
    cy + (sy - WebCrossGlyph.markCentre.dy) * markScale,
  );

  /// Upper orbital trajectory (left wing tip → upper wing arch → upper ring → right equator).
  static final Path upperOrbitPath = () {
    final p = Path();
    Offset pt(double x, double y) => markPoint(x, y);
    final start = pt(72, 502);
    p
      ..moveTo(start.dx, start.dy)
      ..cubicTo(pt(120, 466).dx, pt(120, 466).dy, pt(238, 456).dx, pt(238, 456).dy, pt(342, 462).dx, pt(342, 462).dy)
      ..cubicTo(pt(380, 384).dx, pt(380, 384).dy, pt(442, 344).dx, pt(442, 344).dy, pt(512, 344).dx, pt(512, 344).dy)
      ..cubicTo(pt(608, 344).dx, pt(608, 344).dy, pt(684, 418).dx, pt(684, 418).dy, pt(688, 512).dx, pt(688, 512).dy)
      ..lineTo(pt(948, 512).dx, pt(948, 512).dy);
    return p;
  }();

  /// Lower orbital trajectory: 180° point-symmetric partner halting at the signature lower-left gap.
  static final Path lowerOrbitPath = () {
    final p = Path();
    Offset pt(double x, double y) => markPoint(x, y);
    final start = pt(952, 522);
    p
      ..moveTo(start.dx, start.dy)
      ..cubicTo(pt(904, 558).dx, pt(904, 558).dy, pt(786, 568).dx, pt(786, 568).dy, pt(682, 562).dx, pt(682, 562).dy)
      ..cubicTo(pt(644, 640).dx, pt(644, 640).dy, pt(582, 680).dx, pt(582, 680).dy, pt(512, 680).dx, pt(512, 680).dy)
      ..cubicTo(pt(424, 680).dx, pt(424, 680).dy, pt(364, 624).dx, pt(364, 624).dy, pt(343, 548).dx, pt(343, 548).dy);
    return p;
  }();

  /// Deterministic tangential sparks shed from the left and right wing tips during Act 2.
  static final List<OrbitalMote> motes = () {
    final r = _Rng(20261202);
    final out = <OrbitalMote>[];
    for (var i = 0; i < 8; i++) {
      final right = i.isOdd;
      final side = right ? 1.0 : -1.0;
      final origin = markPoint(right ? 938 - r() * 44 : 86 + r() * 44, right ? 526 + r() * 14 : 498 - r() * 14);
      final angle = (right ? 0.14 : math.pi + 0.14) + (r() - 0.5) * 0.55;
      final speed = 42.0 + r() * 54.0;
      out.add(
        OrbitalMote(
          at: 520.0 + i * 52.0 + r() * 24.0,
          life: 320.0 + r() * 160.0,
          origin: origin,
          vx: math.cos(angle) * speed * side.abs(),
          vy: math.sin(angle) * speed,
          radius: 1.15 + r() * 1.15,
        ),
      );
    }
    return List<OrbitalMote>.unmodifiable(out);
  }();

  /// Normalized progress [0, 1] inside window [w] at [t] ms.
  static double span(double t, (double, double) w) => clamp01((t - w.$1) / (w.$2 - w.$1));

  /// Centre ignition pulse intensity [0, 1] during Act 1.
  static double ignition(double t) {
    final p = span(t, ignite);
    if (p <= 0 || p >= 1) return 0;
    return math.sin(math.pi * math.pow(p, 0.72)).toDouble();
  }

  /// Equatorial horizon extension [0, 1.025 → 1.0] during Act 2.
  static double horizonExtent(double t) {
    final p = span(t, horizon);
    if (p <= 0) return 0;
    if (p >= 1) return 1;
    final base = expoCurve.transform(p);
    final overshoot = 0.03 * math.sin(math.pi * p) * (1 - p);
    return base + overshoot;
  }

  /// Dual-orbit sweep progress [0, 1].
  static double orbitProgress(double t) => orbitCurve.transform(span(t, orbit));

  /// Polar needle extension [0, 1].
  static double meridianProgress(double t) => expoCurve.transform(span(t, meridian));

  /// Blend from glowing orange orbit to crisp monochrome OrbitalMark [0, 1].
  static double solidified(double t) => smoother(span(t, solidify));

  /// Rim highlight flash around the OrbitalMark at lock-on [0, 1, 0].
  static double sealFlash(double t) {
    final p = span(t, seal);
    if (p <= 0 || p >= 1) return 0;
    return math.pow(math.sin(math.pi * p), 1.35).toDouble();
  }

  /// Precision-detent scale spring triggered at [lockAt] (returns 1.0 at rest).
  static double lockScaleBounce(double t) {
    final tau = (t - lockAt) / 1000.0;
    if (tau <= 0) return 1.0;
    return 1.0 + 0.046 * math.exp(-tau / 0.115) * math.cos(2 * math.pi * tau / 0.26);
  }

  /// Subtle axial micro-settle rotation (radians) at [lockAt] (0 at rest).
  static double lockTilt(double t) {
    final tau = (t - lockAt) / 1000.0;
    if (tau <= 0) return 0.0;
    return -0.019 * math.exp(-tau / 0.12) * math.sin(2 * math.pi * tau / 0.25);
  }

  /// Gap ember pulse intensity [0, 1] at the lower-left opening.
  static double gapPulse(double t) {
    final p = span(t, gapSpark);
    if (p <= 0 || p >= 1) return 0;
    return math.sin(math.pi * p);
  }

  /// Warm radial halo strength behind the mark (rises at lock-on, settles softly at rest).
  static double haloStrength(double t) {
    if (t < lockAt - 80) return 0;
    final appear = smooth(clamp01((t - (lockAt - 80)) / 260));
    final peak = 0.42 * sealFlash(t);
    final sheenLift = 0.22 * math.sin(math.pi * span(t, sheen));
    final settleSoft = lerp(1.0, 0.55, settled(t));
    return clamp01(appear * (0.45 * settleSoft + peak + sheenLift));
  }

  /// Lockup rise/scale progress [0, 1].
  static double settled(double t) => expoCurve.transform(span(t, settle));

  /// Opacity [0, 1] and vertical slide (stage px) for letter [index] of `WebCross`.
  static ({double opacity, double dy}) letterState(double t, int index) {
    final start = wordmarkStart + index * letterGap;
    final p = clamp01((t - start) / letterDur);
    final e = expoCurve.transform(p);
    return (opacity: smooth(p), dy: 8.5 * (1 - e));
  }

  /// Opacity [0, 1] and vertical slide for the `POCKET` sub-label.
  static ({double opacity, double dy}) pocketState(double t) {
    final p = span(t, pocket);
    final e = expoCurve.transform(p);
    return (opacity: smooth(p), dy: 5.5 * (1 - e));
  }

  /// Equator-to-baseline hairline guide opacity [0, 1].
  static double guideAlpha(double t) {
    if (t < horizon.$1) return 0;
    final enter = smooth(span(t, (horizon.$1, horizon.$1 + 140)));
    final leave = 1 - smooth(span(t, guideOut));
    return enter * leave;
  }

  /// 110° diagonal sheen sweep progress [-0.35 → 1.35], or null when inactive.
  static double? sheenPosition(double t) {
    final p = span(t, sheen);
    if (p <= 0 || p >= 1) return null;
    return lerp(-0.35, 1.35, defaultCurve.transform(p));
  }
}

/// A deterministic spark shed off the orbital wing tips.
class OrbitalMote {
  const OrbitalMote({
    required this.at,
    required this.life,
    required this.origin,
    required this.vx,
    required this.vy,
    required this.radius,
  });

  final double at;
  final double life;
  final Offset origin;
  final double vx;
  final double vy;
  final double radius;
}

double clamp01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

double lerp(double a, double b, double t) => a + (b - a) * t;

double smooth(double t) {
  final x = clamp01(t);
  return x * x * (3 - 2 * x);
}

double smoother(double t) {
  final x = clamp01(t);
  return x * x * x * (x * (x * 6 - 15) + 10);
}

/// Deterministic LCG so every launch renders identical particles.
class _Rng {
  _Rng(this._s);

  int _s;

  double call() {
    _s = (_s * 1664525 + 1013904223) & 0xFFFFFFFF;
    return _s / 0x100000000;
  }
}
