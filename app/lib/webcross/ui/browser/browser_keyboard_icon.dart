import 'dart:math' as math;

import 'package:flutter/material.dart';

enum BrowserKeyIcon { left, up, down, right, backspace, delete, enter, tab, text, grip }

class BrowserKeyboardIcon extends StatelessWidget {
  const BrowserKeyboardIcon(this.glyph, {super.key});

  final BrowserKeyIcon glyph;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(20),
    painter: _KeyIconPainter(glyph, IconTheme.of(context).color ?? Theme.of(context).colorScheme.onSurface),
  );
}

class _KeyIconPainter extends CustomPainter {
  const _KeyIconPainter(this.glyph, this.color);

  final BrowserKeyIcon glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.55
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.save();
    final path = Path();
    switch (glyph) {
      case BrowserKeyIcon.left:
      case BrowserKeyIcon.up:
      case BrowserKeyIcon.down:
      case BrowserKeyIcon.right:
        final turns = switch (glyph) {
          BrowserKeyIcon.left => 2,
          BrowserKeyIcon.up => 3,
          BrowserKeyIcon.down => 1,
          _ => 0,
        };
        canvas
          ..translate(10, 10)
          ..rotate(turns * math.pi / 2)
          ..translate(-10, -10);
        path
          ..moveTo(4, 10)
          ..lineTo(16, 10)
          ..moveTo(11, 5)
          ..lineTo(16, 10)
          ..lineTo(11, 15);
      case BrowserKeyIcon.backspace:
        path
          ..moveTo(2.5, 10)
          ..lineTo(7.5, 5)
          ..lineTo(15.5, 5)
          ..quadraticBezierTo(17, 5, 17, 6.5)
          ..lineTo(17, 13.5)
          ..quadraticBezierTo(17, 15, 15.5, 15)
          ..lineTo(7.5, 15)
          ..close()
          ..moveTo(10, 8)
          ..lineTo(14, 12)
          ..moveTo(14, 8)
          ..lineTo(10, 12);
      case BrowserKeyIcon.delete:
        path
          ..moveTo(5.5, 5)
          ..lineTo(5.5, 15)
          ..moveTo(9, 7.25)
          ..lineTo(14.5, 12.75)
          ..moveTo(14.5, 7.25)
          ..lineTo(9, 12.75);
      case BrowserKeyIcon.enter:
        path
          ..moveTo(16, 5)
          ..lineTo(16, 10)
          ..quadraticBezierTo(16, 12, 14, 12)
          ..lineTo(4, 12)
          ..moveTo(8, 8)
          ..lineTo(4, 12)
          ..lineTo(8, 16);
      case BrowserKeyIcon.tab:
        path
          ..moveTo(3.5, 10)
          ..lineTo(13, 10)
          ..moveTo(9, 6)
          ..lineTo(13, 10)
          ..lineTo(9, 14)
          ..moveTo(16.5, 5)
          ..lineTo(16.5, 15);
      case BrowserKeyIcon.text:
        path
          ..moveTo(4, 6)
          ..lineTo(13, 6)
          ..moveTo(8.5, 6)
          ..lineTo(8.5, 14)
          ..moveTo(6, 14)
          ..lineTo(11, 14)
          ..moveTo(16, 5)
          ..lineTo(16, 15);
      case BrowserKeyIcon.grip:
        for (final y in [7.0, 10.0, 13.0]) {
          path
            ..moveTo(6, y)
            ..lineTo(14, y);
        }
    }
    canvas.drawPath(path, stroke);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _KeyIconPainter oldDelegate) => oldDelegate.glyph != glyph || oldDelegate.color != color;
}
