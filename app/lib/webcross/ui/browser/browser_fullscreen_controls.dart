import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../../ui/theme/app_icons.dart';
import '../../../ui/theme/theme.dart';
import '../../theme/palette.dart';

const double _buttonSize = 44;
const double _gap = 8;
const double _controlWidth = _buttonSize * 3 + 2 * _gap;

class BrowserFullscreenControls extends StatefulWidget {
  const BrowserFullscreenControls({
    super.key,
    required this.available,
    required this.controlling,
    required this.requestingControl,
    required this.selectionMode,
    required this.onControl,
    required this.onSelectText,
    required this.onCopy,
    required this.onPaste,
    required this.onText,
    required this.onToggleKeys,
    required this.keysOpen,
    required this.onShowToolbar,
    required this.qualityWarning,
    this.buildOverlay,
  });

  final bool available;
  final bool controlling;
  final bool requestingControl;
  final bool selectionMode;
  final VoidCallback onControl;
  final VoidCallback onSelectText;
  final VoidCallback? onCopy;
  final VoidCallback onPaste;
  final VoidCallback onText;
  final VoidCallback onToggleKeys;
  final bool keysOpen;
  final VoidCallback? onShowToolbar;
  final bool qualityWarning;
  final Widget Function(Rect dockBounds)? buildOverlay;

  @override
  State<BrowserFullscreenControls> createState() => _BrowserFullscreenControlsState();
}

class _BrowserFullscreenControlsState extends State<BrowserFullscreenControls> {
  Alignment _dock = Alignment.bottomRight;
  Offset _dragOffset = Offset.zero;
  bool _expanded = false;

  @override
  void didUpdateWidget(covariant BrowserFullscreenControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.available || !widget.controlling) _expanded = false;
    if (!widget.available) _dragOffset = Offset.zero;
  }

  void _snap(Offset origin, Offset travel) {
    final position = _withinBounds(origin + _dragOffset, travel);
    setState(() {
      final right = position.dx >= travel.dx / 2;
      final y = travel.dy == 0 ? _dock.y : 2 * position.dy / travel.dy - 1;
      _dock = Alignment(right ? 1 : -1, y);
      _dragOffset = Offset.zero;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.available) return const SizedBox.shrink();

    final copy = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final quick = AppMotion.of(context, AppMotion.quick);
    final controlling = widget.controlling;
    final requesting = !controlling && widget.requestingControl;
    final startColor = Color(colors.brightness == Brightness.dark ? webCrossPrimaryDark : webCrossPrimaryLight);

    Widget button(Widget icon, String label, VoidCallback? onPressed, {Color? background, Color? foreground}) =>
        IconButton.filled(
          tooltip: label,
          onPressed: onPressed,
          style: IconButton.styleFrom(
            fixedSize: const Size.square(_buttonSize),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.standard,
            padding: EdgeInsets.zero,
            backgroundColor: background ?? colors.surfaceContainerHigh.withValues(alpha: 0.88),
            foregroundColor: foreground ?? colors.onSurface,
            disabledBackgroundColor: background ?? colors.surfaceContainerHigh.withValues(alpha: 0.88),
            disabledForegroundColor: foreground,
            animationDuration: quick,
            side: BorderSide(color: colors.outlineVariant),
          ),
          icon: icon,
        );

    final handleIcon = !controlling ? AppIcons.operate : (_expanded ? AppIcons.close : AppIcons.more);
    final handle = Semantics(
      expanded: controlling ? _expanded : null,
      child: button(
        AnimatedSwitcher(
          duration: quick,
          switchInCurve: AppMotion.enter,
          switchOutCurve: AppMotion.exit,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(scale: Tween(begin: 0.75, end: 1.0).animate(animation), child: child),
          ),
          child: requesting
              ? const SizedBox.square(
                  key: ValueKey('requestingControl'),
                  dimension: 18,
                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                )
              : Icon(handleIcon, key: ValueKey(handleIcon), color: controlling ? colors.onSurface : Colors.white),
        ),
        !controlling ? copy.webCrossStartControl : (_expanded ? copy.commonCollapse : copy.commonMore),
        controlling ? () => setState(() => _expanded = !_expanded) : (requesting ? null : widget.onControl),
        background: controlling ? colors.surfaceContainerHigh : startColor,
        foreground: controlling ? colors.onSurface : Colors.white,
      ),
    );

    return Padding(
      padding: const EdgeInsets.all(_gap),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final right = _dock.x == 1;
          final direction = right ? TextDirection.rtl : TextDirection.ltr;
          final dockWidth = controlling ? _controlWidth : _buttonSize;
          final travel = Offset(math.max(0, size.width - dockWidth), math.max(0, size.height - _buttonSize));
          final origin = _dock.alongOffset(travel);
          final position = _withinBounds(origin + _dragOffset, travel);
          final handleLeft = right ? position.dx + dockWidth - _buttonSize : position.dx;
          final handleRight = size.width - handleLeft - _buttonSize;
          final toolsWidth = size.width - _controlWidth - _gap;
          final inline = toolsWidth >= 5 * _buttonSize + 4 * _gap;
          final openAbove = !inline && position.dy > travel.dy / 2;
          final toolsInset = inline ? _controlWidth + _gap : 0.0;
          final towardHandle = Offset(right ? _buttonSize : -_buttonSize, 0);
          final handleSide = right ? Alignment.centerRight : Alignment.centerLeft;
          final toolsOrigin = inline ? handleSide : Alignment(handleSide.x, openAbove ? 1 : -1);

          return Stack(
            children: [
              Positioned(
                left: right ? null : handleLeft + toolsInset,
                right: right ? handleRight + toolsInset : null,
                top: inline ? position.dy : (openAbove ? null : position.dy + _buttonSize + _gap),
                bottom: openAbove ? size.height - position.dy + _gap : null,
                child: _ControlReveal(
                  visible: _expanded,
                  alignment: toolsOrigin,
                  offset: inline ? towardHandle : Offset(0, openAbove ? _buttonSize : -_buttonSize),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: inline ? toolsWidth : size.width),
                    child: Wrap(
                      textDirection: direction,
                      spacing: _gap,
                      runSpacing: _gap,
                      children: [
                        if (widget.onShowToolbar != null)
                          button(const Icon(AppIcons.menu), copy.webCrossShowToolbar, widget.onShowToolbar),
                        Semantics(
                          toggled: widget.selectionMode,
                          child: button(
                            const Icon(AppIcons.selectText),
                            copy.webCrossSelectText,
                            widget.onSelectText,
                            background: widget.selectionMode ? colors.primaryContainer : null,
                            foreground: widget.selectionMode ? colors.onPrimaryContainer : null,
                          ),
                        ),
                        button(const Icon(AppIcons.copy), copy.commonCopy, widget.onCopy),
                        button(const Icon(AppIcons.paste), copy.webCrossPasteText, widget.onPaste),
                        button(const Icon(Icons.keyboard_command_key), copy.webCrossKeyboard, () {
                          setState(() => _expanded = false);
                          widget.onToggleKeys();
                        }, background: widget.keysOpen ? colors.primaryContainer : null),
                      ],
                    ),
                  ),
                ),
              ),
              if (widget.buildOverlay case final buildOverlay?)
                Positioned.fill(
                  child: Offstage(
                    offstage: _expanded,
                    child: buildOverlay(Rect.fromLTWH(position.dx, position.dy, dockWidth, _buttonSize)),
                  ),
                ),
              if (controlling)
                Positioned(
                  left: handleLeft + (right ? -2 : 2) * (_buttonSize + _gap),
                  top: position.dy,
                  child: button(const Icon(AppIcons.keyboard), copy.webCrossEnterText, widget.onText),
                ),
              Positioned(
                key: const ValueKey('stopControl'),
                left: handleLeft + (right ? -1 : 1) * (_buttonSize + _gap),
                top: position.dy,
                child: _ControlReveal(
                  visible: controlling,
                  alignment: handleSide,
                  offset: towardHandle,
                  child: button(
                    const Icon(AppIcons.stop),
                    copy.webCrossEndControl,
                    widget.onControl,
                    background: colors.errorContainer,
                    foreground: colors.onErrorContainer,
                  ),
                ),
              ),
              Positioned(
                key: const ValueKey('controlDock'),
                left: handleLeft,
                top: position.dy,
                child: GestureDetector(
                  excludeFromSemantics: true,
                  onPanStart: (_) => setState(() => _expanded = false),
                  onPanUpdate: (details) => setState(() {
                    _dragOffset = _withinBounds(origin + _dragOffset + details.delta, travel) - origin;
                  }),
                  onPanEnd: (_) => _snap(origin, travel),
                  onPanCancel: () => _snap(origin, travel),
                  child: Badge(
                    key: const ValueKey('controlBadge'),
                    isLabelVisible: widget.qualityWarning,
                    backgroundColor: DshColors.of(context).warning,
                    child: handle,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ControlReveal extends StatelessWidget {
  const _ControlReveal({required this.visible, required this.alignment, required this.offset, required this.child});

  final bool visible;
  final Alignment alignment;
  final Offset offset;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    duration: AppMotion.of(context, AppMotion.standard),
    curve: AppMotion.std,
    tween: Tween(begin: 0, end: visible ? 1 : 0),
    child: child,
    builder: (context, progress, child) {
      if (progress == 0) return const SizedBox.shrink();
      return IgnorePointer(
        ignoring: !visible,
        child: ExcludeSemantics(
          excluding: !visible,
          child: Opacity(
            opacity: progress,
            child: Transform.translate(
              offset: offset * (1 - progress),
              child: Transform.scale(alignment: alignment, scale: 0.35 + 0.65 * progress, child: child),
            ),
          ),
        ),
      );
    },
  );
}

Offset _withinBounds(Offset position, Offset travel) =>
    Offset(position.dx.clamp(0.0, travel.dx), position.dy.clamp(0.0, travel.dy));
