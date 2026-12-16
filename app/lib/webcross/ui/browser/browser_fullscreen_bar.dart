import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../../ui/common/segmented_pill.dart';
import '../../../ui/shell/page_frame.dart' show GlassIconButton;
import '../../../ui/theme/app_icons.dart';
import '../../../ui/theme/theme.dart';
import '../../state/browser/browser_preview_controller.dart';
import '../common/widgets.dart' show WebCrossRefreshButton;

class BrowserFullscreenBar extends StatelessWidget {
  const BrowserFullscreenBar({
    super.key,
    required this.expanded,
    required this.canCollapse,
    this.qualityWarning = false,
    required this.statusLabel,
    required this.showFrameRateToggle,
    required this.showVideoStatus,
    required this.showKeyboardToggle,
    required this.keyboardOpen,
    required this.mode,
    required this.onBack,
    required this.onToggleVideoStatus,
    required this.onToggleKeyboard,
    required this.onRefresh,
    required this.onSelectMode,
    required this.onExpand,
    required this.onCollapse,
    required this.onBarInteraction,
  });

  final bool expanded;
  final bool canCollapse;
  final bool qualityWarning;
  final String? statusLabel;
  final bool showFrameRateToggle;
  final bool showVideoStatus;
  final bool showKeyboardToggle;
  final bool keyboardOpen;
  final PreviewMode? mode;
  final VoidCallback onBack;
  final VoidCallback onToggleVideoStatus;
  final VoidCallback onToggleKeyboard;
  final VoidCallback onRefresh;
  final ValueChanged<PreviewMode> onSelectMode;
  final VoidCallback onExpand;
  final VoidCallback onCollapse;
  final VoidCallback onBarInteraction;

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final currentMode = mode;
    final hasRightControls = showFrameRateToggle || showKeyboardToggle || currentMode != null || canCollapse;

    Widget pillIconButton({
      required IconData icon,
      required String tooltip,
      required VoidCallback onPressed,
      bool selected = false,
    }) => IconButton(
      tooltip: tooltip,
      isSelected: selected,
      onPressed: () {
        onBarInteraction();
        onPressed();
      },
      style: IconButton.styleFrom(
        fixedSize: const Size.square(36),
        minimumSize: const Size.square(36),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        backgroundColor: selected ? colors.primaryContainer : Colors.transparent,
        foregroundColor: selected ? colors.onPrimaryContainer : colors.onSurface,
      ),
      icon: Icon(icon, size: 18),
    );

    final backButton = GlassIconButton(
      icon: AppIcons.back,
      size: 40,
      iconSize: 20,
      tier: GlassTier.chrome,
      grouped: false,
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      onPressed: onBack,
    );

    final rightCluster = hasRightControls
        ? SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: GlassSurface(
              tier: GlassTier.chrome,
              stadium: true,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showFrameRateToggle)
                    pillIconButton(
                      icon: Icons.speed_outlined,
                      tooltip: showVideoStatus ? copy.webCrossHideFrameRate : copy.webCrossShowFrameRate,
                      selected: showVideoStatus,
                      onPressed: onToggleVideoStatus,
                    ),
                  if (showKeyboardToggle)
                    pillIconButton(
                      icon: AppIcons.keyboard,
                      tooltip: copy.webCrossKeyboard,
                      selected: keyboardOpen,
                      onPressed: onToggleKeyboard,
                    ),
                  if (currentMode != null) ...[
                    _ToolbarRefreshAction(
                      visible: currentMode != PreviewMode.live,
                      onPressed: () {
                        onBarInteraction();
                        onRefresh();
                      },
                    ),
                    SegmentedPill<PreviewMode>(
                      expand: false,
                      height: 34,
                      segments: [
                        PillSegment(PreviewMode.live, copy.webCrossPreviewRealtimeMode),
                        PillSegment(PreviewMode.lowFrequency, copy.webCrossPreviewLowFrequencyMode),
                      ],
                      selected: currentMode,
                      onChanged: (next) {
                        onBarInteraction();
                        onSelectMode(next);
                      },
                    ),
                  ],
                  if (canCollapse)
                    IconButton(
                      tooltip: copy.webCrossHideToolbar,
                      onPressed: onCollapse,
                      style: IconButton.styleFrom(
                        fixedSize: const Size.square(36),
                        minimumSize: const Size.square(36),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.standard,
                        foregroundColor: colors.onSurface,
                      ),
                      icon: const Icon(AppIcons.collapse, size: 18),
                    ),
                ],
              ),
            ),
          )
        : null;

    final expandedBar = Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          if (statusLabel case final label?)
            Flexible(
              flex: 2,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  backButton,
                  const SizedBox(width: 8),
                  Flexible(
                    child: GlassSurface(
                      tier: GlassTier.chrome,
                      stadium: true,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            backButton,
          if (rightCluster != null) ...[
            const SizedBox(width: 8),
            Flexible(flex: 3, child: rightCluster),
          ],
        ],
      ),
    );

    final collapsedHandle = Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Semantics(
          button: true,
          label: copy.webCrossShowToolbar,
          onTap: onExpand,
          child: Tooltip(
            message: copy.webCrossShowToolbar,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onExpand,
              onVerticalDragEnd: (details) {
                if ((details.primaryVelocity ?? 0) > 80) onExpand();
              },
              child: SizedBox(
                width: 56,
                height: 24,
                child: Center(
                  child: Container(
                    width: qualityWarning ? 52 : 44,
                    height: 10,
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      shape: const StadiumBorder(),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (qualityWarning) ...[
                          Container(
                            key: const ValueKey('toolbarQualityDot'),
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(color: DshColors.of(context).warning, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 4),
                        ],
                        Container(
                          width: 28,
                          height: 3,
                          decoration: ShapeDecoration(
                            color: Colors.white.withValues(alpha: 0.85),
                            shape: const StadiumBorder(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return TweenAnimationBuilder<double>(
      duration: AppMotion.of(context, AppMotion.standard),
      curve: AppMotion.std,
      tween: Tween(begin: expanded ? 1.0 : 0.0, end: expanded ? 1.0 : 0.0),
      builder: (context, progress, _) => Stack(
        alignment: Alignment.topCenter,
        children: [
          if (progress > 0)
            IgnorePointer(
              ignoring: !expanded,
              child: ExcludeSemantics(
                excluding: !expanded,
                child: Opacity(
                  opacity: progress,
                  child: Transform.translate(offset: Offset(0, -16 * (1 - progress)), child: expandedBar),
                ),
              ),
            ),
          if (canCollapse && progress < 1)
            IgnorePointer(
              ignoring: expanded,
              child: ExcludeSemantics(
                excluding: expanded,
                child: Opacity(opacity: 1 - progress, child: collapsedHandle),
              ),
            ),
        ],
      ),
    );
  }
}

class _ToolbarRefreshAction extends StatelessWidget {
  const _ToolbarRefreshAction({required this.visible, required this.onPressed});

  final bool visible;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final button = Padding(
      padding: const EdgeInsets.only(right: 4),
      child: WebCrossRefreshButton(tier: GlassTier.pill, grouped: false, size: 36, iconSize: 18, onPressed: onPressed),
    );
    return TweenAnimationBuilder<double>(
      duration: AppMotion.of(context, AppMotion.standard),
      curve: AppMotion.std,
      tween: Tween(begin: visible ? 1.0 : 0.0, end: visible ? 1.0 : 0.0),
      child: button,
      builder: (context, progress, child) {
        if (progress == 0) return const SizedBox.shrink();
        if (progress == 1) return child!;
        return IgnorePointer(
          ignoring: !visible,
          child: ExcludeSemantics(
            excluding: !visible,
            child: ClipRect(
              child: Align(
                alignment: Alignment.centerRight,
                widthFactor: progress,
                child: Opacity(
                  opacity: progress,
                  child: Transform.scale(alignment: Alignment.centerRight, scale: 0.75 + 0.25 * progress, child: child),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
