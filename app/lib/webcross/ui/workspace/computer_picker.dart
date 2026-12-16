import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../state/account_state.dart';
import '../../state/desktop_controller.dart';
import '../../account/account_models.dart';
import '../../../ui/common/app_sheet.dart';
import '../../../ui/common/list_page_row.dart';
import '../../../ui/theme/app_icons.dart';
import '../account/account_error.dart';
import '../common/widgets.dart';

Future<void> showWebCrossComputers(BuildContext context) =>
    showAppSheet<void>(context, isScrollControlled: true, builder: (_) => const _ComputerPicker());

final _refreshVisibleList = Provider.autoDispose<void>((ref) {
  final timer = Timer.periodic(const Duration(seconds: 10), (_) {
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      unawaited(ref.read(webCrossAccountProvider.notifier).refreshComputers());
    }
  });
  ref.onDispose(timer.cancel);
});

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

class ComputerList extends ConsumerWidget {
  const ComputerList({super.key, required this.account, required this.onRefresh, this.inSheet = false});

  final WebCrossAccountState account;
  final Future<void> Function() onRefresh;
  final bool inSheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final copy = context.l10n;
    ref.watch(_refreshVisibleList);
    final controller = ref.read(webCrossAccountProvider.notifier);
    return ListPageCard(
      margin: inSheet
          ? const EdgeInsets.symmetric(horizontal: kSheetGutter, vertical: 6)
          : const EdgeInsets.fromLTRB(16, 0, 16, 0),
      children: [
        if (account.error != null)
          ListPageRow(
            icon: AppIcons.warning,
            title: accountError(copy, account.error),
            subtitle: copy.commonRetry,
            onTap: account.busy ? null : onRefresh,
          )
        else if (account.computers.isEmpty)
          ListPageRow(
            icon: AppIcons.computer,
            title: copy.webCrossNoComputers,
            subtitle: copy.webCrossPairHint,
            onTap: onRefresh,
          ),
        for (final computer in account.computers) ...[
          ListPageRow(
            icon: AppIcons.computer,
            title: computer.name,
            subtitle: account.selected == computer
                ? switch (ref.watch(desktopControllerProvider(computer).select((value) => value.status))) {
                    LinkStatus.online => copy.webCrossConnected,
                    LinkStatus.connecting || LinkStatus.retrying => copy.webCrossConnecting,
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
          if (inSheet && account.selected == computer) ...[
            _ConnectionChoice(computer),
            ListPageRow(
              icon: AppIcons.disconnected,
              title: copy.webCrossDisconnectAction,
              onTap: () async {
                await controller.disconnected(computer, 'userDisconnected');
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
          ],
        ],
        if (account.computers.isNotEmpty)
          ListPageRow(icon: AppIcons.reconnecting, title: copy.webCrossRefresh, onTap: onRefresh),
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
