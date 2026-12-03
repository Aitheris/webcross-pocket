// WebCross Pocket default launch animation painted onto a Canvas.
//
// Drawn directly with paths, clips and radial/linear gradients — zero offscreen
// blur filters, zero raster decoding at runtime — to hold 120 Hz on phones.
// Supports both light (`#F7F7F8` / `#0A0A0A` / `#FF6B35`) and dark
// (`#101114` / `#F5F5F4` / `#FF8A4A`) WebCross brand themes, and exposes the
// exact same constructor surface as `WhaleScene` / `WhalePainter` so the host
// overlay and settings preview can swap it in cleanly at build time.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'webcross_glyph.g.dart';
import 'webcross_motion.dart';

typedef _M = WebCrossMotion;

/// Theme-resolved colours and pre-laid-out sub-label cached across frames.
class WebCrossLaunchScene {
  WebCrossLaunchScene({required this.dark, this.icon, TextStyle? text})
    : colours = dark ? WebCrossLaunchColours.dark : WebCrossLaunchColours.light,
      _pocketPainter = _buildPocketPainter(dark ? WebCrossLaunchColours.dark : WebCrossLaunchColours.light, text);

  final bool dark;

  /// The system launch icon with its plate (null on platforms with no system splash icon).
  final ui.Image? icon;

  final WebCrossLaunchColours colours;
  final TextPainter _pocketPainter;

  static TextPainter _buildPocketPainter(WebCrossLaunchColours c, TextStyle? base) {
    final style = (base ?? const TextStyle()).copyWith(
      fontSize: _M.pocketSize,
      fontWeight: FontWeight.w600,
      letterSpacing: 3.4,
      height: 1.1,
      color: c.sublabel,
    );
    return TextPainter(
      text: TextSpan(text: 'POCKET', style: style),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout();
  }

  void dispose() {
    _pocketPainter.dispose();
  }
}

/// Paints the 2.9 s WebCross launch sequence at [progress] (0 → 1), centred on [cover].
class WebCrossLaunchPainter extends CustomPainter {
  WebCrossLaunchPainter({required this.scene, required this.cover, required this.progress}) : super(repaint: progress);

  final WebCrossLaunchScene scene;
  final Rect cover;
  final Animation<double> progress;

  WebCrossLaunchColours get _c => scene.colours;

  static final List<ui.PathMetric> _upperMetrics = _M.upperOrbitPath.computeMetrics().toList(growable: false);
  static final List<ui.PathMetric> _lowerMetrics = _M.lowerOrbitPath.computeMetrics().toList(growable: false);
  static final Path _stageMarkPath = () {
    final matrix = Matrix4.identity()
      ..translateByDouble(_M.cx, _M.cy, 0, 1)
      ..scaleByDouble(_M.markScale, _M.markScale, 1, 1)
      ..translateByDouble(-WebCrossGlyph.markCentre.dx, -WebCrossGlyph.markCentre.dy, 0, 1);
    return WebCrossGlyph.mark.transform(matrix.storage);
  }();
  static final Path _stageWordmarkPath = () {
    final scale = _M.wordmarkWidth / WebCrossGlyph.wordmarkCanvas.width;
    final originX = _M.cx - _M.wordmarkWidth / 2;
    final originY = _M.cy + _M.wordmarkTop;
    final matrix = Matrix4.identity()
      ..translateByDouble(originX, originY, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
    return WebCrossGlyph.wordmark.transform(matrix.storage);
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final t = _M.total.inMilliseconds * progress.value;
    final sc = math.min(cover.width / _M.icon, size.height / 620.0);
    canvas
      ..save()
      ..translate(cover.center.dx, cover.center.dy)
      ..scale(sc)
      ..translate(-_M.cx, -_M.cy);
    _paintStage(canvas, t, cover.width / sc);
    canvas.restore();
  }

  void _paintStage(Canvas canvas, double t, double coverSide) {
    final s = _M.settled(t);
    final lockScale = lerp(1.0, _M.lockScale, s);
    final lift = _M.rise * s;

    // Warm oxide-orange radial aura behind the mark (pure gradient, zero blur pass).
    _paintHalo(canvas, t, lift, lockScale);

    // Subtle hairline horizon that descends into the wordmark baseline and fades out.
    _paintGuideLine(canvas, t, lift, lockScale);

    // Everything inside the brand lockup lifts and scales smoothly in Act 4.
    canvas
      ..save()
      ..translate(_M.cx, _M.cy - lift)
      ..scale(lockScale)
      ..translate(-_M.cx, -_M.cy);

    if (t < _M.gather.$2 + 40) {
      _paintHandoff(canvas, t, coverSide);
    }
    _paintIgnitionCore(canvas, t);
    _paintHorizonBeam(canvas, t);
    _paintDualOrbits(canvas, t);
    _paintMotes(canvas, t);
    _paintMeridianNeedles(canvas, t);
    _paintGapSpark(canvas, t);
    _paintSolidMark(canvas, t);
    _paintWordmark(canvas, t);
    _paintPocketLabel(canvas, t);
    _paintSheen(canvas, t);

    canvas.restore();
  }

  // ── Act 1: System icon handoff & centre ignition ──

  void _paintHandoff(Canvas canvas, double t, double coverSide) {
    final g = _M.span(t, _M.gather);
    final p = smooth(_M.span(t, _M.plate));
    final gatherEase = _M.expoCurve.transform(g);
    final scale = lerp(1.0, 0.84, gatherEase);
    final twist = -0.07 * math.sin(math.pi * g);
    final fadeOut = 1.0 - smooth(clamp01((g - 0.42) / 0.58));

    final icon = scene.icon;
    canvas
      ..save()
      ..translate(_M.cx, _M.cy)
      ..rotate(twist)
      ..scale(scale)
      ..translate(-_M.cx, -_M.cy);

    if (icon != null && p < 1) {
      canvas.drawImageRect(
        icon,
        Rect.fromLTWH(0, 0, icon.width.toDouble(), icon.height.toDouble()),
        Rect.fromCenter(center: const Offset(_M.cx, _M.cy), width: coverSide, height: coverSide),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(255, 255, 255, (1 - p) * fadeOut),
      );
    }

    // Vector mark emerges cleanly as the system plate dissolves, then collapses into the core.
    final markAlpha = (icon == null ? smooth(clamp01(t / 140)) : smooth(clamp01(p * 2.2))) * fadeOut;
    if (markAlpha > 0.005) {
      final tint = Color.lerp(_c.ink, _c.brand, clamp01(g * 1.15))!;
      _drawMarkPath(canvas, Paint()..color = tint.withValues(alpha: markAlpha));
    }
    canvas.restore();
  }

  void _paintIgnitionCore(Canvas canvas, double t) {
    final energy = _M.ignition(t);
    if (energy <= 0.005) return;
    final coreR = lerp(3.0, 14.0, energy);
    final auraR = lerp(10.0, 44.0, energy);
    final centre = const Offset(_M.cx, _M.cy);
    canvas.drawCircle(
      centre,
      auraR,
      Paint()
        ..shader = ui.Gradient.radial(
          centre,
          auraR,
          [_c.brand.withValues(alpha: 0.48 * energy), _c.brand.withValues(alpha: 0)],
          const [0.0, 1.0],
        ),
    );
    canvas.drawCircle(
      centre,
      coreR,
      Paint()
        ..shader = ui.Gradient.radial(
          centre,
          coreR,
          [_c.hotCore.withValues(alpha: 0.95 * energy), _c.brand.withValues(alpha: 0.8 * energy), _c.brand.withValues(alpha: 0)],
          const [0.0, 0.55, 1.0],
        ),
    );
  }

  // ── Act 2: Equatorial horizon & point-symmetric dual orbits ──

  void _paintHorizonBeam(Canvas canvas, double t) {
    if (t < _M.horizon.$1 || t > _M.solidify.$2) return;
    final ext = _M.horizonExtent(t);
    final fade = 1.0 - _M.solidified(t);
    if (ext <= 0.005 || fade <= 0.005) return;

    final half = _M.markHalfW * 0.98 * ext;
    final left = Offset(_M.cx - half, _M.cy);
    final right = Offset(_M.cx + half, _M.cy);

    // Outer warm glow stroke.
    canvas.drawLine(
      left,
      right,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 6.0
        ..shader = ui.Gradient.linear(
          left,
          right,
          [
            _c.brand.withValues(alpha: 0.08 * fade),
            _c.brand.withValues(alpha: 0.42 * fade),
            _c.brand.withValues(alpha: 0.08 * fade),
          ],
          const [0.0, 0.5, 1.0],
        ),
    );
    // Crisp razor equator line.
    canvas.drawLine(
      left,
      right,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.0
        ..shader = ui.Gradient.linear(
          left,
          right,
          [
            _c.hotCore.withValues(alpha: 0.85 * fade),
            _c.brand.withValues(alpha: 0.95 * fade),
            _c.hotCore.withValues(alpha: 0.85 * fade),
          ],
          const [0.0, 0.5, 1.0],
        ),
    );
  }

  void _paintDualOrbits(Canvas canvas, double t) {
    if (t < _M.orbit.$1 || t > _M.solidify.$2) return;
    final u = _M.orbitProgress(t);
    final fade = 1.0 - _M.solidified(t);
    if (u <= 0.005 || fade <= 0.005) return;

    _paintOrbitMetric(canvas, _upperMetrics, u, fade);
    _paintOrbitMetric(canvas, _lowerMetrics, u, fade);
  }

  void _paintOrbitMetric(Canvas canvas, List<ui.PathMetric> metrics, double u, double fade) {
    for (final metric in metrics) {
      final totalLen = metric.length;
      final head = totalLen * u;
      if (head <= 0.5) continue;

      // Persistent orbital trace left behind the racing light.
      final trace = metric.extractPath(0, head);
      canvas.drawPath(
        trace,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 3.2
          ..color = _c.brand.withValues(alpha: 0.82 * fade),
      );

      // Luminous leading comet tail.
      final tailStart = math.max(0.0, head - totalLen * 0.24);
      final lead = metric.extractPath(tailStart, head);
      final p0 = metric.getTangentForOffset(tailStart)?.position ?? Offset.zero;
      final p1 = metric.getTangentForOffset(head)?.position ?? Offset.zero;
      canvas.drawPath(
        lead,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 5.4
          ..shader = ui.Gradient.linear(
            p0,
            p1,
            [_c.brand.withValues(alpha: 0), _c.hotCore.withValues(alpha: 0.95 * fade)],
          ),
      );

      // Leading hot point.
      if (u < 0.995) {
        canvas.drawCircle(p1, 3.0, Paint()..color = _c.hotCore.withValues(alpha: 0.92 * fade));
      }
    }
  }

  void _paintMotes(Canvas canvas, double t) {
    for (final m in _M.motes) {
      final age = t - m.at;
      if (age <= 0 || age >= m.life) continue;
      final u = age / m.life;
      final sec = age / 1000.0;
      final drag = 1.0 - 0.35 * u;
      final pos = Offset(m.origin.dx + m.vx * sec * drag, m.origin.dy + m.vy * sec * drag);
      final alpha = (1 - u) * (1 - u) * 0.85;
      canvas.drawCircle(
        pos,
        m.radius * (1 - 0.4 * u),
        Paint()..color = Color.lerp(_c.hotCore, _c.brand, u)!.withValues(alpha: alpha),
      );
    }
  }

  void _paintGapSpark(Canvas canvas, double t) {
    final p = _M.gapPulse(t);
    if (p <= 0.005) return;
    final at = _M.markPoint(_M.gapEndpoint.dx, _M.gapEndpoint.dy);
    final r = lerp(2.0, 9.5, p);
    canvas.drawCircle(
      at,
      r,
      Paint()
        ..shader = ui.Gradient.radial(
          at,
          r,
          [_c.hotCore.withValues(alpha: 0.9 * p), _c.brand.withValues(alpha: 0.45 * p), _c.brand.withValues(alpha: 0)],
          const [0.0, 0.45, 1.0],
        ),
    );
  }

  // ── Act 3: -12.4° polar meridian pierce & OrbitalMark lock-on ──

  void _paintMeridianNeedles(Canvas canvas, double t) {
    if (t < _M.meridian.$1 || t > _M.solidify.$2) return;
    final u = _M.meridianProgress(t);
    final fade = 1.0 - _M.solidified(t);
    if (u <= 0.005 || fade <= 0.005) return;

    final centre = const Offset(_M.cx, _M.cy);
    final topTip = Offset.lerp(centre, _M.markPoint(_M.topNeedleTip.dx, _M.topNeedleTip.dy), u)!;
    final botTip = Offset.lerp(centre, _M.markPoint(_M.bottomNeedleTip.dx, _M.bottomNeedleTip.dy), u)!;

    _paintTaperedNeedle(canvas, centre, topTip, fade);
    _paintTaperedNeedle(canvas, centre, botTip, fade);
  }

  void _paintTaperedNeedle(Canvas canvas, Offset from, Offset tip, double fade) {
    final dir = tip - from;
    final len = dir.distance;
    if (len < 1) return;
    final normal = Offset(-dir.dy / len, dir.dx / len);
    final baseHalf = 3.2;
    final needle = Path()
      ..moveTo(from.dx + normal.dx * baseHalf, from.dy + normal.dy * baseHalf)
      ..lineTo(tip.dx, tip.dy)
      ..lineTo(from.dx - normal.dx * baseHalf, from.dy - normal.dy * baseHalf)
      ..close();
    canvas.drawPath(
      needle,
      Paint()
        ..shader = ui.Gradient.linear(
          from,
          tip,
          [_c.brand.withValues(alpha: 0.85 * fade), _c.hotCore.withValues(alpha: 0.98 * fade)],
        ),
    );
  }

  void _paintSolidMark(Canvas canvas, double t) {
    final solid = _M.solidified(t);
    if (solid <= 0.005) return;

    final bounce = _M.lockScaleBounce(t);
    final tilt = _M.lockTilt(t);
    final fillColour = Color.lerp(_c.brand, _c.ink, smoother(clamp01((solid - 0.08) / 0.92)))!;

    canvas
      ..save()
      ..translate(_M.cx, _M.cy)
      ..rotate(tilt)
      ..scale(bounce)
      ..translate(-_M.cx, -_M.cy);

    _drawMarkPath(canvas, Paint()..color = fillColour.withValues(alpha: solid));

    // Crisp rim flash at lock-on moment (1320 ms).
    final flash = _M.sealFlash(t);
    if (flash > 0.01) {
      _drawMarkPath(
        canvas,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeJoin = StrokeJoin.round
          ..color = _c.brand.withValues(alpha: 0.72 * flash),
      );
    }

    canvas.restore();
  }

  // ── Act 4: Guide line, `WebCross` vector wordmark & `POCKET` sub-label ──

  void _paintGuideLine(Canvas canvas, double t, double lift, double lockScale) {
    final alpha = _M.guideAlpha(t);
    if (alpha <= 0.005) return;
    final ext = _M.horizonExtent(t);
    final s = _M.settled(t);
    final restY = (_M.wordmarkTop + _M.wordmarkHeight + 4.5) * lockScale + (_M.cy - lift);
    final y = lerp(_M.cy, restY, s);
    final half = lerp(_M.markHalfW * 0.96 * ext, _M.wordmarkWidth * 0.52 * lockScale, s);
    final p0 = Offset(_M.cx - half, y);
    final p1 = Offset(_M.cx + half, y);
    final colour = Color.lerp(_c.brandLine, _c.hairline, s)!;
    canvas.drawLine(
      p0,
      p1,
      Paint()
        ..strokeWidth = 1.0
        ..shader = ui.Gradient.linear(
          p0,
          p1,
          [colour.withValues(alpha: 0), colour.withValues(alpha: alpha), colour.withValues(alpha: 0)],
          const [0.0, 0.5, 1.0],
        ),
    );
  }

  void _paintWordmark(Canvas canvas, double t) {
    if (t < _M.wordmarkStart) return;
    final scale = _M.wordmarkWidth / WebCrossGlyph.wordmarkCanvas.width;
    final originX = _M.cx - _M.wordmarkWidth / 2;
    final originY = _M.cy + _M.wordmarkTop;

    for (var i = 0; i < WebCrossGlyph.wordmarkLetters.length; i++) {
      final st = _M.letterState(t, i);
      if (st.opacity <= 0.005) continue;
      canvas
        ..save()
        ..translate(originX, originY + st.dy)
        ..scale(scale)
        ..drawPath(WebCrossGlyph.wordmarkLetters[i], Paint()..color = _c.ink.withValues(alpha: st.opacity))
        ..restore();
    }
  }

  void _paintPocketLabel(Canvas canvas, double t) {
    final st = _M.pocketState(t);
    if (st.opacity <= 0.005) return;
    final tp = scene._pocketPainter;
    final dx = _M.cx - tp.width / 2;
    final dy = _M.cy + _M.pocketTop + st.dy;

    if (st.opacity >= 0.995) {
      tp.paint(canvas, Offset(dx, dy));
    } else {
      canvas.saveLayer(
        Rect.fromLTWH(dx - 2, dy - 2, tp.width + 4, tp.height + 4),
        Paint()..color = Color.fromRGBO(255, 255, 255, st.opacity),
      );
      tp.paint(canvas, Offset(dx, dy));
      canvas.restore();
    }
  }

  // ── Act 5: Radial halo & signature 110° warm-orange specular sheen ──

  void _paintHalo(Canvas canvas, double t, double lift, double lockScale) {
    final strength = _M.haloStrength(t);
    if (strength <= 0.005) return;
    final centre = Offset(_M.cx, _M.cy - lift);
    final rx = _M.markHalfW * 1.28 * lockScale;
    final ry = _M.markHalfH * 1.28 * lockScale;
    canvas
      ..save()
      ..translate(centre.dx, centre.dy)
      ..scale(1.0, ry / rx)
      ..drawCircle(
        Offset.zero,
        rx,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset.zero,
            rx,
            [
              _c.brand.withValues(alpha: _c.haloPeak * strength),
              _c.brand.withValues(alpha: _c.haloPeak * 0.36 * strength),
              _c.brand.withValues(alpha: 0),
            ],
            const [0.0, 0.48, 1.0],
          ),
      )
      ..restore();
  }

  void _paintSheen(Canvas canvas, double t) {
    final pos = _M.sheenPosition(t);
    if (pos == null) return;
    final bandHalf = 36.0;
    final sweepX = lerp(_M.cx - _M.markHalfW * 1.4, _M.cx + _M.markHalfW * 1.4, pos);
    // 110° diagonal sheen vector matching webcross-logo.css (`linear-gradient(110deg, ...)`).
    const rad = 20.0 * math.pi / 180.0;
    final dx = math.cos(rad) * bandHalf;
    final dy = math.sin(rad) * bandHalf;
    final sheenShader = ui.Gradient.linear(
      Offset(sweepX - dx, _M.cy - dy),
      Offset(sweepX + dx, _M.cy + dy),
      [
        _c.brand.withValues(alpha: 0),
        _c.sheen.withValues(alpha: _c.sheenPeak),
        _c.brand.withValues(alpha: 0),
      ],
      const [0.0, 0.5, 1.0],
    );
    final sheenPaint = Paint()..shader = sheenShader;

    // Clipped across OrbitalMark.
    canvas
      ..save()
      ..clipPath(_stageMarkPath)
      ..drawRect(
        Rect.fromCenter(center: const Offset(_M.cx, _M.cy), width: _M.markHalfW * 2.4, height: _M.markHalfH * 2.4),
        sheenPaint,
      )
      ..restore();

    // Followed slightly behind across the `WebCross` wordmark.
    final wmX = sweepX - 18.0;
    final wmShader = ui.Gradient.linear(
      Offset(wmX - dx * 0.85, _M.cy + _M.wordmarkTop - dy * 0.85),
      Offset(wmX + dx * 0.85, _M.cy + _M.wordmarkTop + dy * 0.85),
      [
        _c.brand.withValues(alpha: 0),
        _c.sheen.withValues(alpha: _c.sheenPeak * 0.82),
        _c.brand.withValues(alpha: 0),
      ],
      const [0.0, 0.5, 1.0],
    );
    final originX = _M.cx - _M.wordmarkWidth / 2;
    final originY = _M.cy + _M.wordmarkTop;
    canvas
      ..save()
      ..clipPath(_stageWordmarkPath)
      ..drawRect(
        Rect.fromLTWH(originX - 4, originY - 4, _M.wordmarkWidth + 8, _M.wordmarkHeight + 8),
        Paint()..shader = wmShader,
      )
      ..restore();
  }

  void _drawMarkPath(Canvas canvas, Paint paint) {
    canvas.drawPath(_stageMarkPath, paint);
  }

  @override
  bool shouldRepaint(WebCrossLaunchPainter old) =>
      old.scene != scene || old.cover != cover || old.progress != progress;
}

/// Light and dark palettes mapped directly from `docs/user-design.md` and `lib/webcross/theme/palette.dart`.
class WebCrossLaunchColours {
  const WebCrossLaunchColours({
    required this.ink,
    required this.sublabel,
    required this.brand,
    required this.hotCore,
    required this.brandLine,
    required this.hairline,
    required this.sheen,
    required this.sheenPeak,
    required this.haloPeak,
  });

  final Color ink;
  final Color sublabel;
  final Color brand;
  final Color hotCore;
  final Color brandLine;
  final Color hairline;
  final Color sheen;
  final double sheenPeak;
  final double haloPeak;

  static const light = WebCrossLaunchColours(
    ink: Color(0xFF0A0A0A),
    sublabel: Color(0xFF71717A),
    brand: Color(0xFFFF6B35),
    hotCore: Color(0xFFFFF1E8),
    brandLine: Color(0x59FF6B35),
    hairline: Color(0x1F000000),
    sheen: Color(0xFFFFC1A6),
    sheenPeak: 0.78,
    haloPeak: 0.24,
  );

  static const dark = WebCrossLaunchColours(
    ink: Color(0xFFF5F5F4),
    sublabel: Color(0xFFA1A1AA),
    brand: Color(0xFFFF8A4A),
    hotCore: Color(0xFFFED7AA),
    brandLine: Color(0x59FF8A4A),
    hairline: Color(0x24FFFFFF),
    sheen: Color(0xFFFFE5CC),
    sheenPeak: 0.74,
    haloPeak: 0.32,
  );
}
