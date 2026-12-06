import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../state/browser/browser_preview_controller.dart';
import 'browser_keyboard_icon.dart';

const _keySize = 36.0;
const _gripWidth = 32.0;
const _height = 40.0;
const _width = _gripWidth + 9 * _keySize + 16.0;

class BrowserKeyboardOverlay extends StatefulWidget {
  const BrowserKeyboardOverlay({
    super.key,
    required this.visible,
    required this.showVideoStatus,
    required this.dockBounds,
    required this.onKey,
    required this.onText,
  });

  final bool visible;
  final bool showVideoStatus;
  final Rect dockBounds;
  final ValueChanged<PreviewKey> onKey;
  final VoidCallback onText;

  @override
  State<BrowserKeyboardOverlay> createState() => _BrowserKeyboardOverlayState();
}

class _BrowserKeyboardOverlayState extends State<BrowserKeyboardOverlay> {
  Alignment? _anchor;

  @override
  Widget build(BuildContext context) {
    if (!widget.visible) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final width = math.min(_width, size.width);
        final travel = Offset(size.width - width, math.max(0.0, size.height - _height));
        final dock = widget.dockBounds.inflate(4);

        double bottomAt(double x) => widget.showVideoStatus && x < 144 ? math.max(0.0, travel.dy - _height) : travel.dy;

        Offset withinViewport(Offset position) {
          final x = position.dx.clamp(0.0, travel.dx).toDouble();
          return Offset(x, position.dy.clamp(0.0, bottomAt(x)).toDouble());
        }

        Offset avoidDock(Offset position) {
          final Offset(:dx, :dy) = position;
          final bar = Rect.fromLTWH(dx, dy, width, _height);
          if (!bar.overlaps(dock)) return position;
          final above = dock.top - _height;
          final below = dock.bottom;
          final bottom = bottomAt(dx);
          if (above >= 0 && (bar.center.dy <= dock.center.dy || below > bottom)) return Offset(dx, above);
          if (below <= bottom) return Offset(dx, below);
          return position;
        }

        final desired = _anchor?.alongOffset(travel) ?? Offset(travel.dx / 2, travel.dy);
        final position = withinViewport(desired);
        final offset = avoidDock(position);
        return Stack(
          children: [
            Positioned(
              left: offset.dx,
              top: offset.dy,
              width: width,
              height: _height,
              child: BrowserKeyboardBar(
                onKey: widget.onKey,
                onText: widget.onText,
                onDrag: (details) {
                  // Keep accumulating drag deltas while the painted bar clears the control dock.
                  final next = withinViewport((_anchor == null ? offset : position) + details.delta);
                  setState(() {
                    _anchor = Alignment(
                      travel.dx > 0 ? 2 * next.dx / travel.dx - 1 : 0,
                      travel.dy > 0 ? 2 * next.dy / travel.dy - 1 : 1,
                    );
                  });
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class BrowserKeyboardBar extends StatelessWidget {
  const BrowserKeyboardBar({super.key, required this.onKey, required this.onText, required this.onDrag});

  final ValueChanged<PreviewKey> onKey;
  final VoidCallback onText;
  final GestureDragUpdateCallback onDrag;

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final style = IconButton.styleFrom(
      minimumSize: const Size.square(_keySize),
      fixedSize: const Size.square(_keySize),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      foregroundColor: colors.onSurface,
    );

    Widget button(BrowserKeyIcon icon, String label, VoidCallback onPressed) =>
        IconButton(style: style, onPressed: onPressed, tooltip: label, icon: BrowserKeyboardIcon(icon));

    return Material(
      color: colors.surfaceContainerHigh.withValues(alpha: 0.92),
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Tooltip(
            message: copy.webCrossMoveKeyboard,
            child: MouseRegion(
              cursor: SystemMouseCursors.move,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: onDrag,
                child: SizedBox(
                  width: _gripWidth,
                  height: _height,
                  child: Center(
                    child: IconTheme(
                      data: IconThemeData(color: colors.onSurfaceVariant),
                      child: const BrowserKeyboardIcon(BrowserKeyIcon.grip),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  button(BrowserKeyIcon.left, copy.webCrossKeyLeft, () => onKey(PreviewKey.arrowLeft)),
                  button(BrowserKeyIcon.up, copy.webCrossKeyUp, () => onKey(PreviewKey.arrowUp)),
                  button(BrowserKeyIcon.down, copy.webCrossKeyDown, () => onKey(PreviewKey.arrowDown)),
                  button(BrowserKeyIcon.right, copy.webCrossKeyRight, () => onKey(PreviewKey.arrowRight)),
                  const SizedBox(width: 4),
                  button(BrowserKeyIcon.backspace, copy.webCrossKeyBackspace, () => onKey(PreviewKey.backspace)),
                  button(BrowserKeyIcon.delete, copy.webCrossKeyDelete, () => onKey(PreviewKey.delete)),
                  button(BrowserKeyIcon.enter, copy.webCrossKeyEnter, () => onKey(PreviewKey.enter)),
                  button(BrowserKeyIcon.tab, copy.webCrossKeyTab, () => onKey(PreviewKey.tab)),
                  const SizedBox(width: 4),
                  button(BrowserKeyIcon.text, copy.webCrossEnterText, onText),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
