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
import '../account/pairing_page.dart';
import '../common/widgets.dart';

Future<void> showWebCrossComputers(BuildContext context) =>
    showAppSheet<void>(context, isScrollControlled: true, builder: (_) => const _ComputerPicker());

class _ComputerPicker extends ConsumerWidget {
  const _ComputerPicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(webCrossAccountProvider);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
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

  Future<void> _remove(BuildContext context, WidgetRef ref, Computer computer) async {
    final copy = context.l10n;
    final approved = await confirmWebCross(
      context,
      title: copy.webCrossUnbind,
      message: copy.webCrossUnbindHint,
      action: copy.webCrossUnbind,
      destructive: true,
    );
    if (context.mounted && approved) await ref.read(webCrossAccountProvider.notifier).removeComputer(computer);
  }

  Future<void> _pair(BuildContext context) async {
    final paired = await openWebCrossPairing(context);
    if (context.mounted && inSheet && paired == true) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final copy = context.l10n;
    final controller = ref.read(webCrossAccountProvider.notifier);
    return ListPageCard(
      children: [
        if (account.error != null)
          ListPageRow(
            icon: AppIcons.warning,
            title: accountError(copy, account.error),
            subtitle: copy.commonRetry,
            onTap: account.busy ? null : onRefresh,
          )
        else if (account.computers.isEmpty)
          ListPageRow(icon: AppIcons.computer, title: copy.webCrossNoComputers),
        for (final computer in account.computers) ...[
          ListPageRow(
            icon: AppIcons.computer,
            title: computer.name,
            trailing: account.selected == computer ? const Icon(AppIcons.selected) : null,
            onTap: account.busy
                ? null
                : () async {
                    await controller.chooseComputer(computer);
                    if (context.mounted && inSheet && ref.read(webCrossAccountProvider).selected == computer) {
                      Navigator.of(context).pop();
                    }
                  },
          ),
          if (inSheet && account.selected == computer) _ConnectionChoice(computer),
          if (account.selected == computer)
            ListPageRow(
              icon: AppIcons.disconnected,
              title: copy.webCrossUnbind,
              onTap: account.busy ? null : () => _remove(context, ref, computer),
            ),
        ],
        ListPageRow(icon: AppIcons.qrCode, title: copy.webCrossPair, onTap: account.busy ? null : () => _pair(context)),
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
