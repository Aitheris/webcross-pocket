import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../runtime/local_footprint.dart' show UnavailableRuntimeStatus;
import '../../runtime/runtime_state.dart';
import '../../state/agent_backend_state.dart' show agentBackendChoiceProvider;
import '../../state/drawer_destination.dart';
import '../../state/hosts_state.dart';
import '../../ui/settings/settings_widgets.dart';
import '../../ui/shell/page_frame.dart' show GlassIconButton;
import '../../ui/theme/app_icons.dart';
import '../../ui/theme/theme.dart';
import '../desktop/desktop_link.dart';
import '../state/account_state.dart';
import '../state/desktop_controller.dart';
import '../ui/account/account_error.dart';
import '../ui/account/account_page.dart';
import '../ui/common/widgets.dart' show WebCrossConnectingBadge;
import '../ui/workspace/workspace.dart';
import '../ui/workspace/computer_picker.dart';
export '../ui/workspace/computer_picker.dart' show WebCrossHostSheetSection, WebCrossRemoteComputersSection;

bool watchWebCrossSignedIn(WidgetRef ref) =>
    ref.watch(webCrossAvailableProvider) && ref.watch(webCrossAccountProvider.select((state) => state.signedIn));

void _closeDrawerAfterNavigation(BuildContext context, VoidCallback onClose) {
  final motion = AppMotion.of(context, AppMotion.slow);
  if (motion == Duration.zero) {
    onClose();
    return;
  }
  unawaited(
    Future<void>.delayed(motion, () {
      if (context.mounted) onClose();
    }),
  );
}

class WebCrossAssistantTile extends ConsumerWidget {
  const WebCrossAssistantTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final copy = context.l10n;
    final selected = ref.watch(agentBackendChoiceProvider) == null;
    return SettingsTile(
      icon: AppIcons.askAi,
      tinted: false,
      title: copy.webCrossDesktopAssistant,
      subtitle: selected ? copy.webCrossAssistantSelected : copy.webCrossReturnToAssistant,
      trailing: selected ? const Icon(AppIcons.selected) : null,
      onTap: () {
        if (!selected) unawaited(ref.read(agentBackendChoiceProvider.notifier).select(null));
        Navigator.of(context).pop();
      },
    );
  }
}

class WebCrossDrawerLinks extends ConsumerWidget {
  const WebCrossDrawerLinks({super.key, this.onOpen});

  final ValueChanged<DrawerDestination>? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(webCrossAvailableProvider)) return const SizedBox.shrink();

    void navigate(WebCrossDestination destination) {
      final open = onOpen;
      if (open == null) {
        unawaited(openWebCrossWorkspace(context, destination));
        return;
      }
      open(switch (destination) {
        WebCrossDestination.tasks => DrawerDestination.webCrossTasks,
        WebCrossDestination.browser => DrawerDestination.webCrossBrowser,
      });
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
      child: Row(
        children: [
          for (final destination in WebCrossDestination.values)
            Expanded(
              child: TextButton.icon(
                key: ValueKey('webcross-drawer-${destination.name}'),
                style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: () => navigate(destination),
                icon: Icon(destination.icon, size: 19),
                label: Text(destination.label(context.l10n), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
        ],
      ),
    );
  }
}

class WebCrossRailLinks extends ConsumerWidget {
  const WebCrossRailLinks({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(webCrossAvailableProvider)) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final destination in WebCrossDestination.values) ...[
          const SizedBox(height: 8),
          GlassIconButton(
            key: ValueKey('webcross-rail-${destination.name}'),
            icon: destination.icon,
            tooltip: destination.label(context.l10n),
            onPressed: () => openWebCrossWorkspace(context, destination),
          ),
        ],
      ],
    );
  }
}

extension on WebCrossDestination {
  IconData get icon => switch (this) {
    WebCrossDestination.tasks => AppIcons.todo,
    WebCrossDestination.browser => AppIcons.browser,
  };
}

class WebCrossSettingsEntry extends ConsumerWidget {
  const WebCrossSettingsEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(webCrossAvailableProvider)) return const SizedBox.shrink();
    final (signedIn, accountPrimary) = ref.watch(
      webCrossAccountProvider.select((state) => (state.signedIn, state.accountPrimary)),
    );
    final copy = context.l10n;
    return SettingsSection(
      children: [
        SettingsTile(
          key: const ValueKey('webcross-account'),
          icon: AppIcons.account,
          title: signedIn ? copy.webCrossAccount : copy.webCrossSignIn,
          subtitle: signedIn ? accountPrimary : null,
          value: signedIn ? Text(copy.commonSignedIn) : null,
          onTap: () => openWebCrossAccount(context),
        ),
      ],
    );
  }
}

final _activeHostReadyProvider = FutureProvider.autoDispose<void>(
  (ref) => ref.watch(activeHostProvider.notifier).ready,
);

final _loadComputersProvider = Provider.autoDispose<void>((ref) {
  final needsComputers = ref.watch(
    webCrossAccountProvider.select(
      (state) => state.signedIn && !state.computersLoaded && !state.busy && state.error == null,
    ),
  );
  if (!needsComputers) return;
  unawaited(
    Future<void>.microtask(() async {
      if (ref.mounted) await ref.read(webCrossAccountProvider.notifier).refreshComputers();
    }),
  );
});

class WebCrossEmptyPrompt {
  const WebCrossEmptyPrompt(
    this.icon,
    this.title, {
    this.art,
    this.message,
    this.label,
    this.onTap,
    this.secondaryLabel,
    this.onSecondaryTap,
    this.busy = false,
  });

  final IconData icon;
  final Widget? art;
  final String title;
  final String? message;
  final String? label;
  final VoidCallback? onTap;
  final String? secondaryLabel;
  final VoidCallback? onSecondaryTap;
  final bool busy;
}

WebCrossEmptyPrompt? watchWebCrossEmptyPrompt(BuildContext context, WidgetRef ref, {VoidCallback? onNavigate}) {
  if (!ref.watch(webCrossAvailableProvider)) return null;
  final host = ref.watch(activeHostProvider);
  if (host.isLocal) {
    if (!ref.watch(localRuntimeProvider.select((state) => state.status is UnavailableRuntimeStatus))) return null;
  } else if (host.kind != HostKind.webrtc) {
    return null;
  }

  final copy = context.l10n;
  final account = ref.watch(webCrossAccountProvider);
  final hostReady = ref.watch(_activeHostReadyProvider);
  final loading = WebCrossEmptyPrompt(AppIcons.loading, copy.remoteLoading, busy: true);
  if (hostReady.isLoading) return loading;

  void navigate(Future<void> Function(BuildContext) open) {
    unawaited(open(context));
    if (onNavigate != null) _closeDrawerAfterNavigation(context, onNavigate);
  }

  if (account.ready && !account.signedIn) {
    return WebCrossEmptyPrompt(
      AppIcons.account,
      copy.webCrossSignIn,
      message: copy.webCrossSignInHint,
      label: copy.webCrossLogIn,
      onTap: () => navigate(openWebCrossAccount),
    );
  }

  final computer = host.kind == HostKind.webrtc && account.selected?.id == host.id ? account.selected : null;
  if (!account.computersLoaded) ref.watch(_loadComputersProvider);
  if (!account.ready || (computer == null && !account.computersLoaded)) {
    if (account.busy) return loading;
    if (account.error case final error?) {
      return WebCrossEmptyPrompt(
        AppIcons.warning,
        accountError(copy, error),
        label: copy.commonRetry,
        onTap: () {
          final controller = ref.read(webCrossAccountProvider.notifier);
          unawaited(account.ready ? controller.refreshComputers() : controller.initialize());
        },
      );
    }
    return loading;
  }

  DesktopLinkFailure? failure;
  if (computer != null) {
    final controller = desktopControllerProvider(computer);
    final (status, assistantReady, reason) = ref.watch(
      controller.select((state) => (state.status, state.snapshot?.assistantReady == true, state.failure)),
    );
    switch (status) {
      case LinkStatus.online:
        return assistantReady ? null : WebCrossEmptyPrompt(AppIcons.computer, copy.webCrossAssistantUnavailable);
      case LinkStatus.connecting:
        return WebCrossEmptyPrompt(
          AppIcons.reconnecting,
          copy.webCrossConnecting,
          art: const WebCrossConnectingBadge(compact: true),
          busy: true,
          label: copy.webCrossComputers,
          onTap: () => navigate(showWebCrossComputers),
        );
      case LinkStatus.retrying:
        return WebCrossEmptyPrompt(
          AppIcons.reconnecting,
          copy.remoteReconnecting,
          art: const WebCrossConnectingBadge(compact: true),
          busy: true,
          label: copy.shellRetryNow,
          onTap: () => unawaited(ref.read(controller.notifier).connect()),
          secondaryLabel: copy.webCrossComputers,
          onSecondaryTap: () => navigate(showWebCrossComputers),
        );
      case LinkStatus.disconnected:
        if (reason == DesktopLinkFailure.relayDisabled) {
          return WebCrossEmptyPrompt(
            AppIcons.disconnected,
            copy.webCrossRelayDisabled,
            label: copy.webCrossRetryDirect,
            onTap: () => unawaited(ref.read(controller.notifier).connect()),
            secondaryLabel: copy.webCrossComputers,
            onSecondaryTap: () => navigate(showWebCrossComputers),
          );
        }
        failure = reason;
    }
  }

  return WebCrossEmptyPrompt(
    AppIcons.computer,
    switch (failure) {
      DesktopLinkFailure.verification => copy.webCrossVerifyFailed,
      _ when account.error != null => accountError(copy, account.error),
      _ when account.computers.isEmpty => copy.webCrossNoComputers,
      _ => copy.webCrossOffline,
    },
    message: copy.webCrossIdleHint,
    label: copy.webCrossComputers,
    onTap: () => navigate(showWebCrossComputers),
  );
}
