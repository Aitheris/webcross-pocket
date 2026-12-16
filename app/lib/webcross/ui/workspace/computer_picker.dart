import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../state/account_state.dart';
import '../../state/desktop_controller.dart';
import '../../account/account_models.dart';
import '../../../ui/common/app_sheet.dart';
import '../../../ui/common/brief_notice.dart';
import '../../../ui/common/list_page_row.dart';
import '../../../ui/theme/app_icons.dart';
import '../account/account_error.dart';
import '../common/widgets.dart';

Future<void> showWebCrossComputers(BuildContext context) =>
    showAppSheet<void>(context, isScrollControlled: true, builder: (_) => const _ComputerPicker());

final webCrossVisibleComputersRefreshProvider = Provider.autoDispose<void>((ref) {
  unawaited(
    Future<void>.microtask(() {
      if (ref.mounted && ref.read(webCrossAccountProvider).signedIn) {
        unawaited(ref.read(webCrossAccountProvider.notifier).refreshComputers());
      }
    }),
  );
  final timer = Timer.periodic(const Duration(seconds: 10), (_) {
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      unawaited(ref.read(webCrossAccountProvider.notifier).refreshComputers());
    }
  });
  ref.onDispose(timer.cancel);
});

class WebCrossHostSheetSection extends ConsumerWidget {
  const WebCrossHostSheetSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(webCrossAvailableProvider)) return const SizedBox.shrink();
    final account = ref.watch(webCrossAccountProvider);
    if (!account.signedIn) return const SizedBox.shrink();
    return ComputerList(
      account: account,
      inSheet: true,
      margin: const EdgeInsets.fromLTRB(kSheetGutter, 0, kSheetGutter, 12),
      onRefresh: ref.read(webCrossAccountProvider.notifier).refreshComputers,
    );
  }
}

class WebCrossRemoteComputersSection extends ConsumerWidget {
  const WebCrossRemoteComputersSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(webCrossAvailableProvider)) return const SizedBox.shrink();
    final account = ref.watch(webCrossAccountProvider);
    if (!account.signedIn) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(context.l10n.webCrossComputers, style: groupTitleStyle(context)),
        ),
        ComputerList(
          account: account,
          inSheet: false,
          showSelectedControls: true,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          onRefresh: ref.read(webCrossAccountProvider.notifier).refreshComputers,
        ),
      ],
    );
  }
}

class _ComputerPicker extends ConsumerWidget {
  const _ComputerPicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(webCrossAccountProvider);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SheetHeader(context.l10n.webCrossComputers),
            ComputerList(
              account: account,
              inSheet: true,
              onRefresh: ref.read(webCrossAccountProvider.notifier).refreshComputers,
            ),
          ],
        ),
      ),
    );
  }
}

class ComputerList extends ConsumerStatefulWidget {
  const ComputerList({
    super.key,
    required this.account,
    required this.onRefresh,
    this.inSheet = false,
    this.margin,
    this.showSelectedControls,
  });

  final WebCrossAccountState account;
  final Future<void> Function() onRefresh;
  final bool inSheet;
  final EdgeInsetsGeometry? margin;
  final bool? showSelectedControls;

  @override
  ConsumerState<ComputerList> createState() => _ComputerListState();
}

class _ComputerListState extends ConsumerState<ComputerList> {
  bool _refreshing = false;
  bool _refreshedEmpty = false;

  @override
  void didUpdateWidget(ComputerList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.account.computers.isNotEmpty || widget.account.error != null) {
      _refreshedEmpty = false;
    }
  }

  Future<void> _handleRefresh() async {
    if (_refreshing) return;
    setState(() {
      _refreshing = true;
      _refreshedEmpty = false;
    });
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) {
        final current = ref.read(webCrossAccountProvider);
        final stillEmpty = current.signedIn && current.error == null && current.computers.isEmpty;
        setState(() {
          _refreshing = false;
          // Modal sheets sit above the underlying Scaffold, so show empty-refresh
          // confirmation inline rather than as a SnackBar hidden behind the sheet.
          _refreshedEmpty = widget.inSheet && stillEmpty;
        });
        if (!widget.inSheet && stillEmpty) {
          showBriefNotice(context, context.l10n.webCrossNoComputersRefreshed);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final account = widget.account;
    final inSheet = widget.inSheet;
    ref.watch(webCrossVisibleComputersRefreshProvider);
    final controller = ref.read(webCrossAccountProvider.notifier);
    final showControls = widget.showSelectedControls ?? inSheet;
    return ListPageCard(
      margin:
          widget.margin ??
          (inSheet
              ? const EdgeInsets.symmetric(horizontal: kSheetGutter, vertical: 6)
              : const EdgeInsets.fromLTRB(16, 0, 16, 0)),
      children: [
        if (account.error != null)
          ListPageRow(
            icon: _refreshing ? null : AppIcons.warning,
            leading: _refreshing ? const WebCrossConnectingIcon(size: 20) : null,
            title: accountError(copy, account.error),
            subtitle: copy.commonRetry,
            chevron: false,
            onTap: account.busy || _refreshing ? null : _handleRefresh,
          )
        else if (!account.computersLoaded && account.computers.isEmpty)
          ListPageRow(icon: AppIcons.loading, title: copy.remoteLoading)
        else if (account.computers.isEmpty)
          ListPageRow(
            icon: AppIcons.computer,
            title: copy.webCrossNoComputers,
            subtitle: copy.webCrossPairHint,
            subtitleMaxLines: 4,
          ),
        for (final computer in account.computers) ...[
          ListPageRow(
            icon: AppIcons.computer,
            title: computer.name,
            subtitle: account.selected == computer
                ? switch (ref.watch(desktopControllerProvider(computer).select((value) => value.status))) {
                    LinkStatus.online => copy.webCrossConnected,
                    LinkStatus.connecting => copy.webCrossConnecting,
                    LinkStatus.retrying => copy.remoteReconnecting,
                    LinkStatus.disconnected => copy.webCrossOffline,
                  }
                : computer.occupiedBy ?? (computer.online ? copy.webCrossAvailable : copy.webCrossOffline),
            trailing: account.selected == computer ? const Icon(AppIcons.selected) : null,
            onTap: account.busy || !computer.online || account.selected == computer
                ? null
                : () async {
                    await controller.refreshComputers();
                    if (!context.mounted) return;
                    if (ref.read(webCrossAccountProvider).error != null) return;
                    final current = ref
                        .read(webCrossAccountProvider)
                        .computers
                        .where((item) => item == computer)
                        .firstOrNull;
                    if (current == null || !current.online) return;
                    if (current.connectionId != null) {
                      final accepted = await confirmWebCross(
                        context,
                        title: copy.webCrossTakeover,
                        message: copy.webCrossTakeoverHint(current.occupiedBy!),
                        action: copy.webCrossTakeover,
                      );
                      if (!accepted || !context.mounted) return;
                    }
                    await controller.chooseComputer(current, takeover: current.connectionId);
                    if (context.mounted && inSheet && ref.read(webCrossAccountProvider).selected == computer) {
                      Navigator.of(context).pop();
                    }
                  },
          ),
          if (showControls && account.selected == computer) ...[
            _ConnectionChoice(computer),
            ListPageRow(
              icon: AppIcons.disconnected,
              title: copy.webCrossDisconnectAction,
              onTap: () async {
                await controller.disconnected(computer, 'userDisconnected');
                if (inSheet && context.mounted) Navigator.of(context).pop();
              },
            ),
          ],
        ],
        if (account.error == null && (account.computersLoaded || account.computers.isNotEmpty))
          ListPageRow(
            icon: _refreshing ? null : AppIcons.reconnecting,
            leading: _refreshing ? const WebCrossConnectingIcon(size: 20) : null,
            title: copy.webCrossRefresh,
            subtitle: inSheet && _refreshedEmpty && account.computers.isEmpty
                ? copy.webCrossNoComputersRefreshed
                : null,
            chevron: false,
            onTap: _refreshing ? null : _handleRefresh,
          ),
      ],
    );
  }
}

class _ConnectionChoice extends ConsumerWidget {
  const _ConnectionChoice(this.computer);
  final Computer computer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = desktopControllerProvider(computer);
    final relay = ref.watch(provider.select((state) => state.relayed));
    final connecting = ref.watch(provider.select((state) => state.status == LinkStatus.connecting));
    final copy = context.l10n;
    return ListPageRow(
      icon: AppIcons.reconnecting,
      title: relay ? copy.webCrossRetryDirect : copy.webCrossUseRelay,
      subtitle: copy.webCrossRelayHint,
      onTap: connecting ? null : () => ref.read(provider.notifier).switchTransport(relay: !relay),
    );
  }
}
