import 'dart:async';

import 'package:flutter/material.dart';

import '../../../feel/feel.dart';
import '../../../l10n/l10n.dart';
import '../../../performance/refresh_rate.dart';
import '../../../ui/common/app_sheet.dart';
import '../../../ui/common/brief_notice.dart';
import '../../../ui/common/empty_view.dart';
import '../../../ui/common/list_page_row.dart';
import '../../../ui/theme/app_icons.dart';
import '../../../ui/theme/theme.dart';
import '../../desktop/desktop_link.dart';
import '../../state/desktop_controller.dart';

String shortTime(BuildContext context, int timestamp) {
  final value = DateTime.fromMillisecondsSinceEpoch(timestamp);
  final copy = MaterialLocalizations.of(context);
  return '${copy.formatShortDate(value)} · ${copy.formatTimeOfDay(TimeOfDay.fromDateTime(value))}';
}

Future<bool> confirmWebCross(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
  bool destructive = false,
}) async =>
    await showAppSheet<bool>(
      context,
      builder: (sheet) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader(title),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(message),
                  const SizedBox(height: 16),
                  FilledButton(
                    style: destructive
                        ? FilledButton.styleFrom(
                            backgroundColor: DshColors.of(sheet).danger,
                            foregroundColor: DshColors.of(sheet).onDanger,
                          )
                        : null,
                    onPressed: () => Navigator.of(sheet).pop(true),
                    child: Text(action),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ) ??
    false;

class LoadMore extends StatefulWidget {
  const LoadMore(this.load, {super.key, this.label});

  final String? label;

  final Future<void> Function() load;

  @override
  State<LoadMore> createState() => _LoadMoreState();
}

class _LoadMoreState extends State<LoadMore> {
  bool _busy = false;

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      await widget.load();
    } catch (_) {
      if (mounted) showBriefNotice(context, context.l10n.webCrossRequestFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Center(
    child: TextButton(
      style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
      onPressed: _busy ? null : _load,
      child: Text(widget.label ?? context.l10n.webCrossMore),
    ),
  );
}

/// Circular glass refresh button that isolates its click-spin animation inside
/// its own [State] so caller pages can stay stateless.
class WebCrossRefreshButton extends StatefulWidget {
  const WebCrossRefreshButton({
    super.key,
    required this.onPressed,
    this.tooltip,
    this.grouped = true,
    this.tier = GlassTier.chrome,
    this.size = 44,
    this.iconSize = 22,
  });

  final VoidCallback? onPressed;
  final String? tooltip;
  final bool grouped;
  final GlassTier tier;
  final double size;
  final double iconSize;

  @override
  State<WebCrossRefreshButton> createState() => _WebCrossRefreshButtonState();
}

class _WebCrossRefreshButtonState extends State<WebCrossRefreshButton> with SingleTickerProviderStateMixin {
  static const _spinDuration = Duration(milliseconds: 420);

  late final AnimationController _spin = AnimationController(vsync: this, duration: _spinDuration);
  late final Animation<double> _turns = CurvedAnimation(parent: _spin, curve: Curves.easeOutCubic);

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  void _handleTap() {
    Feel.tick();
    final duration = AppMotion.of(context, _spinDuration);
    if (duration > Duration.zero) {
      _spin
        ..duration = duration
        ..forward(from: 0);
    }
    widget.onPressed?.call();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final tip = widget.tooltip ?? MaterialLocalizations.of(context).refreshIndicatorSemanticLabel;
    return Semantics(
      button: true,
      enabled: enabled,
      label: tip,
      child: Tooltip(
        message: tip,
        child: SizedBox.square(
          dimension: widget.size,
          child: GlassSurface(
            tier: widget.tier,
            circle: true,
            grouped: widget.grouped,
            onTap: enabled ? _handleTap : null,
            child: Center(
              child: RotationTransition(
                turns: _turns,
                child: Icon(
                  AppIcons.refresh,
                  size: widget.iconSize,
                  color: enabled ? Theme.of(context).colorScheme.onSurface : DshColors.of(context).textDisabled,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String desktopFailureTitle(L10n copy, DesktopLinkFailure? failure) => switch (failure) {
  DesktopLinkFailure.relayDisabled => copy.webCrossRelayDisabled,
  DesktopLinkFailure.disabled => copy.webCrossPocketDisabled,
  DesktopLinkFailure.verification => copy.webCrossVerifyFailed,
  DesktopLinkFailure.offline || DesktopLinkFailure.userDisconnected || null => copy.webCrossOffline,
  _ => copy.webCrossLinkUnavailable,
};

/// Smoothly rotating reconnect icon for active link attempts. Stops at rest
/// under reduced motion or when the enclosing route/drawer ticker is paused.
class WebCrossConnectingIcon extends StatefulWidget {
  const WebCrossConnectingIcon({super.key, this.size = 22, this.color});

  final double size;
  final Color? color;

  @override
  State<WebCrossConnectingIcon> createState() => _WebCrossConnectingIconState();
}

class _WebCrossConnectingIconState extends State<WebCrossConnectingIcon> with SingleTickerProviderStateMixin {
  static const _turn = Duration(milliseconds: 1400);

  late final AnimationController _spin = AnimationController(vsync: this, duration: _turn);
  final _passive = PassiveMotionHandle();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  void _sync() {
    final active = TickerMode.valuesOf(context).enabled && !AppMotion.reduced(context);
    if (active) {
      if (!_spin.isAnimating) unawaited(_spin.repeat());
      _passive.setActive(true);
    } else {
      _spin
        ..stop()
        ..value = 0;
      _passive.setActive(false);
    }
  }

  @override
  void dispose() {
    _passive.dispose();
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final icon = Icon(
      AppIcons.reconnecting,
      size: widget.size,
      color: widget.color ?? Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return RepaintBoundary(
      child: RotationTransition(turns: _spin, child: icon),
    );
  }
}

/// Circular glass badge matching [EmptyView]'s icon slot while animating.
class WebCrossConnectingBadge extends StatelessWidget {
  const WebCrossConnectingBadge({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final badge = compact ? 48.0 : 64.0;
    return SizedBox.square(
      dimension: badge,
      child: GlassSurface(
        tier: GlassTier.card,
        circle: true,
        child: Center(child: WebCrossConnectingIcon(size: compact ? 22 : 28)),
      ),
    );
  }
}

/// Full-area connection state view for pages that do not show stale content
/// while disconnected or reconnecting.
class DesktopConnectionView extends StatelessWidget {
  const DesktopConnectionView({
    super.key,
    required this.status,
    required this.failure,
    required this.onConnect,
    this.onPair,
  });

  final LinkStatus status;
  final DesktopLinkFailure? failure;
  final VoidCallback onConnect;
  final VoidCallback? onPair;

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    if (status == LinkStatus.connecting) {
      return EmptyView(
        compact: true,
        art: const WebCrossConnectingBadge(compact: true),
        title: copy.webCrossConnecting,
      );
    }
    final retrying = status == LinkStatus.retrying;
    final verifyFailed = !retrying && failure == DesktopLinkFailure.verification && onPair != null;
    return EmptyView(
      compact: true,
      art: retrying ? const WebCrossConnectingBadge(compact: true) : null,
      icon: verifyFailed
          ? AppIcons.qrCode
          : retrying
          ? null
          : AppIcons.disconnected,
      title: desktopFailureTitle(copy, failure),
      message: verifyFailed
          ? copy.webCrossPairHint
          : retrying
          ? copy.remoteReconnecting
          : null,
      actionLabel: verifyFailed
          ? copy.webCrossPair
          : retrying
          ? copy.shellRetryNow
          : copy.commonRetry,
      onAction: verifyFailed ? onPair : onConnect,
    );
  }
}

/// Compact single-row card for detail pages that still keep cached content below.
class DesktopConnectionBanner extends StatelessWidget {
  const DesktopConnectionBanner({
    super.key,
    required this.status,
    required this.failure,
    required this.onConnect,
    this.margin = const EdgeInsets.fromLTRB(16, 0, 16, 16),
  });

  final LinkStatus status;
  final DesktopLinkFailure? failure;
  final VoidCallback onConnect;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final connecting = status == LinkStatus.connecting;
    final retrying = status == LinkStatus.retrying;
    return ListPageCard(
      margin: margin,
      children: [
        ListPageRow(
          icon: connecting || retrying ? null : AppIcons.disconnected,
          leading: connecting || retrying ? const WebCrossConnectingIcon(size: 20) : null,
          title: connecting ? copy.webCrossConnecting : desktopFailureTitle(copy, failure),
          subtitle: retrying ? copy.remoteReconnecting : null,
          trailing: connecting
              ? null
              : TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: onConnect,
                  child: Text(retrying ? copy.shellRetryNow : copy.commonRetry),
                ),
        ),
      ],
    );
  }
}
