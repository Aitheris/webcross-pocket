import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../ui/theme/theme.dart';

/// Upper half of the WebCross Browser orbital mark with a natural eye-blink
/// animation for the home empty state.
///
/// Paths are derived from `abcp-platform/packages/brand/src/assets/icons/browser.svg`
/// (1024×1024 grid): the upper dome, top spire, left orbital wing, and horizontal
/// bar are kept as a single even-odd silhouette, while the two eye subpaths are
/// drawn independently so they can blink cleanly around their optical centre.
class WebCrossHeroMark extends StatefulWidget {
  const WebCrossHeroMark({
    super.key,
    required this.color,
    this.height = 56,
    this.animate = true,
  });

  final Color color;
  final double height;

  /// Set false when drawn inside a small static badge or when motion is off.
  final bool animate;

  /// Bounding box of the upper-half artwork in the source 1024×1024 grid.
  static const Rect sourceBox = Rect.fromLTRB(48, 101, 736, 541);
  static const double aspect = (736 - 48) / (541 - 101);

  @override
  State<WebCrossHeroMark> createState() => _WebCrossHeroMarkState();
}

class _WebCrossHeroMarkState extends State<WebCrossHeroMark> with SingleTickerProviderStateMixin {
  static const _blinkDuration = Duration(milliseconds: 170);
  static const _doubleBlinkGap = Duration(milliseconds: 130);
  static const _minWaitMs = 3400;
  static const _waitSpanMs = 2400;

  late final AnimationController _controller = AnimationController(vsync: this, duration: _blinkDuration);
  final _random = math.Random();
  Timer? _timer;
  bool _doublePending = false;
  bool _motionEnabled = false;

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener(_onStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(WebCrossHeroMark oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) _syncMotion();
  }

  void _syncMotion() {
    final enabled =
        widget.animate &&
        TickerMode.valuesOf(context).enabled &&
        AppMotion.of(context, _blinkDuration) > Duration.zero;
    if (enabled == _motionEnabled) return;
    _motionEnabled = enabled;
    if (!enabled) {
      _timer?.cancel();
      _timer = null;
      _doublePending = false;
      _controller.value = 0;
    } else {
      _scheduleNext(initial: true);
    }
  }

  void _scheduleNext({bool initial = false}) {
    _timer?.cancel();
    if (!_motionEnabled || !mounted) return;
    final delayMs = initial ? 1800 : _minWaitMs + _random.nextInt(_waitSpanMs);
    _timer = Timer(Duration(milliseconds: delayMs), () {
      if (!mounted || !_motionEnabled) return;
      _doublePending = !initial && _random.nextInt(5) == 0;
      unawaited(_controller.forward(from: 0));
    });
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted || !_motionEnabled) return;
    _controller.value = 0;
    if (_doublePending) {
      _doublePending = false;
      _timer?.cancel();
      _timer = Timer(_doubleBlinkGap, () {
        if (!mounted || !_motionEnabled) return;
        unawaited(_controller.forward(from: 0));
      });
    } else {
      _scheduleNext();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = Size(widget.height * WebCrossHeroMark.aspect, widget.height);
    return CustomPaint(
      size: size,
      painter: _WebCrossHeroPainter(color: widget.color, blink: _controller),
    );
  }
}

class _WebCrossHeroPainter extends CustomPainter {
  _WebCrossHeroPainter({required this.color, required this.blink}) : super(repaint: blink);

  final Color color;
  final Animation<double> blink;

  static const _eyeCentreY = 457.0;
  static const _leftEyeCentreX = 470.5;
  static const _rightEyeCentreX = 555.5;

  /// Upper-half silhouette (outer contour + upper dome cutout + left wing cutout).
  static final Path _body = _buildBody();
  static final Path _leftEye = _buildLeftEye();
  static final Path _rightEye = _buildRightEye();

  static Path _buildBody() {
    final path = Path()..fillType = PathFillType.evenOdd;
    // Outer silhouette: top spire -> upper-left dome -> left orbital wing ->
    // horizontal bar -> smooth right cap into upper-right dome -> back to spire.
    path
      ..moveTo(406.5, 101.25)
      ..cubicTo(405.66, 108.11, 415.87, 133.76, 418.68, 142.8)
      ..cubicTo(426.93, 169.39, 434.87, 196.07, 442.73, 222.79)
      ..cubicTo(447.7, 239.72, 456.06, 258.46, 455.71, 276.32)
      ..cubicTo(455.01, 311.32, 424.15, 322.82, 399.16, 339.67)
      ..cubicTo(376.89, 354.69, 357.95, 372.77, 341.32, 393.79)
      ..cubicTo(333.76, 403.35, 327.29, 414.22, 321.34, 424.83)
      ..cubicTo(317.58, 431.51, 313.42, 446.26, 308.39, 450.94)
      ..cubicTo(301.54, 457.3, 259.85, 457.39, 248.68, 458.43)
      ..cubicTo(199.93, 462.94, 149.87, 467.71, 102.72, 482.24)
      ..cubicTo(87.92, 486.8, 42.16, 500.67, 49.69, 522.79)
      ..cubicTo(53.58, 534.19, 70.37, 537.2, 80.53, 538.89)
      ..cubicTo(104.54, 542.88, 146.64, 540.22, 172.5, 540.22)
      ..cubicTo(258.53, 540.22, 344.54, 540.22, 430.5, 540.22)
      ..cubicTo(472.32, 540.22, 514.76, 538.29, 556.5, 540.21)
      ..cubicTo(583.78, 541.47, 617.18, 541.37, 644.5, 540.22)
      ..cubicTo(668.0, 540.22, 700.0, 540.22, 720.0, 540.22)
      ..cubicTo(731.5, 540.22, 735.2, 532.5, 734.5, 520.54)
      ..cubicTo(732.09, 519.24, 732.43, 511.04, 732.18, 508.5)
      ..cubicTo(730.97, 496.46, 728.26, 484.47, 725.68, 472.66)
      ..cubicTo(718.29, 438.89, 701.17, 405.08, 678.56, 378.95)
      ..cubicTo(658.19, 355.4, 633.4, 335.46, 604.84, 322.66)
      ..cubicTo(576.45, 309.95, 546.82, 302.48, 522.63, 281.87)
      ..cubicTo(501.27, 263.67, 488.01, 235.55, 473.67, 211.81)
      ..cubicTo(451.38, 174.92, 427.59, 138.75, 406.5, 101.25)
      ..close();

    // Upper dome inner cutout.
    path
      ..moveTo(495.76, 334.43)
      ..cubicTo(477.99, 337.83, 460.87, 340.99, 443.87, 347.46)
      ..cubicTo(399.59, 364.34, 361.59, 401.92, 342.52, 445.03)
      ..cubicTo(333.35, 465.77, 317.78, 500.48, 340.18, 517.32)
      ..cubicTo(349.18, 524.09, 382.28, 521.11, 394.5, 521.11)
      ..cubicTo(441.5, 521.11, 488.51, 521.11, 535.5, 521.11)
      ..cubicTo(577.17, 521.11, 618.83, 521.11, 660.5, 521.11)
      ..cubicTo(666.01, 521.11, 700.29, 522.35, 702.5, 519.85)
      ..cubicTo(703.35, 518.89, 701.45, 502.65, 701.16, 500.38)
      ..cubicTo(698.78, 481.51, 694.65, 463.82, 687.37, 446.17)
      ..cubicTo(662.22, 385.18, 603.07, 341.04, 537.31, 334.41)
      ..cubicTo(523.51, 333.01, 509.57, 333.8, 495.76, 334.43)
      ..close();

    // Left orbital wing inner cutout.
    path
      ..moveTo(274.82, 491.43)
      ..cubicTo(259.21, 494.64, 242.48, 493.52, 226.62, 495.19)
      ..cubicTo(192.3, 498.79, 158.01, 501.84, 123.86, 507.53)
      ..cubicTo(110.91, 509.68, 96.7, 512.83, 84.67, 518.18)
      ..cubicTo(66.58, 526.21, 78.77, 531.21, 91.51, 531.92)
      ..cubicTo(113.76, 533.16, 136.16, 532.77, 158.5, 532.77)
      ..cubicTo(180.79, 532.77, 204.11, 534.26, 225.99, 529.4)
      ..cubicTo(244.8, 525.22, 263.57, 516.12, 278.68, 504.19)
      ..cubicTo(280.75, 502.56, 293.14, 493.09, 292.18, 491.5)
      ..cubicTo(291.13, 489.75, 277.62, 491.22, 274.82, 491.43)
      ..close();

    return path;
  }

  static Path _buildLeftEye() => Path()
    ..moveTo(462.89, 419.47)
    ..cubicTo(444.02, 429.32, 440.89, 456.66, 447.58, 474.93)
    ..cubicTo(451.44, 485.46, 462.31, 498.94, 475.25, 492.74)
    ..cubicTo(503.43, 479.22, 497.39, 411.5, 462.89, 419.47)
    ..close();

  static Path _buildRightEye() => Path()
    ..moveTo(550.78, 419.29)
    ..cubicTo(521.35, 431.24, 525.92, 499.5, 559.19, 493.55)
    ..cubicTo(589.1, 488.21, 585.74, 412.75, 550.78, 419.29)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    const box = WebCrossHeroMark.sourceBox;
    final paint = Paint()
      ..color = color
      ..isAntiAlias = true;

    canvas.save();
    canvas.scale(size.width / box.width, size.height / box.height);
    canvas.translate(-box.left, -box.top);
    canvas.drawPath(_body, paint);

    // Smooth close (0 -> 0.45) and slightly softer open (0.45 -> 1.0).
    final t = blink.value;
    final double closed;
    if (t <= 0) {
      closed = 0;
    } else if (t < 0.45) {
      closed = Curves.easeIn.transform(t / 0.45);
    } else {
      closed = 1 - Curves.easeOut.transform((t - 0.45) / 0.55);
    }
    final scaleY = 1.0 - 0.92 * closed;
    final scaleX = 1.0 + 0.06 * closed;

    _drawEye(canvas, _leftEye, _leftEyeCentreX, scaleX, scaleY, paint);
    _drawEye(canvas, _rightEye, _rightEyeCentreX, scaleX, scaleY, paint);
    canvas.restore();
  }

  static void _drawEye(
    Canvas canvas,
    Path eye,
    double centreX,
    double scaleX,
    double scaleY,
    Paint paint,
  ) {
    if (scaleY == 1.0) {
      canvas.drawPath(eye, paint);
      return;
    }
    canvas.save();
    canvas.translate(centreX, _eyeCentreY);
    canvas.scale(scaleX, scaleY);
    canvas.translate(-centreX, -_eyeCentreY);
    canvas.drawPath(eye, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WebCrossHeroPainter old) => old.color != color || old.blink != blink;
}
