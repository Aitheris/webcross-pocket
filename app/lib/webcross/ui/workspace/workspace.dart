import 'dart:async';

import 'package:dsh_remote/dsh_remote.dart' show RemoteTransportMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../state/account_state.dart';
import '../../state/desktop_controller.dart';
import '../../../ui/common/brief_notice.dart';
import '../../../ui/common/empty_view.dart';
import '../../../ui/common/list_page_row.dart';
import '../../../ui/common/segmented_pill.dart';
import '../../../ui/shell/page_frame.dart';
import '../../../ui/theme/app_icons.dart';
import '../account/account_error.dart';
import '../account/account_page.dart';
import '../browser/browser_list.dart';
import '../browser/browser_page.dart';
import '../common/widgets.dart';
import '../tasks/task_list.dart';
import '../tasks/task_page.dart';
import 'computer_picker.dart';

enum WebCrossDestination {
  tasks,
  browser;

  String label(L10n copy) => switch (this) {
    tasks => copy.webCrossTasks,
    browser => copy.webCrossBrowser,
  };
}

Future<void> openWebCrossWorkspace(BuildContext context, WebCrossDestination destination) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => _Workspace(destination: destination)));

class _Workspace extends ConsumerStatefulWidget {
  const _Workspace({required this.destination});

  final WebCrossDestination destination;

  @override
  ConsumerState<_Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends ConsumerState<_Workspace> {
  late WebCrossDestination _destination = widget.destination;
  TaskFilter _taskFilter = TaskFilter.all;
  BrowserFilter _browserFilter = BrowserFilter.all;
  final _browserSearch = TextEditingController();
  // 页面按标签保存滚动位置，分段控件跨页面重建时保留滑块状态。
  final _destinationPillKey = GlobalKey();
  bool _checkedComputers = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(webCrossAccountProvider.select((state) => state.signedIn), (_, next) {
      if (next) {
        unawaited(_refreshComputers());
      } else if (_checkedComputers) {
        setState(() => _checkedComputers = false);
      }
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _browserSearch.dispose();
    super.dispose();
  }

  Future<void> _refreshComputers() async {
    await ref.read(webCrossAccountProvider.notifier).refreshComputers();
    if (mounted) setState(() => _checkedComputers = true);
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final account = ref.watch(webCrossAccountProvider);
    final computer = account.selected;
    final controller = computer == null || !account.signedIn ? null : desktopControllerProvider(computer);
    final desktop = controller == null
        ? null
        : ref.watch(
            controller.select(
              (state) => (
                status: state.status,
                path: state.path,
                locked: state.snapshot?.locked,
                hasSnapshot: state.snapshot != null,
                failure: state.failure,
              ),
            ),
          );
    final pathLabel = switch ((desktop?.status, desktop?.path)) {
      (LinkStatus.online, RemoteTransportMode.relay) => copy.webCrossRelay,
      (LinkStatus.online, RemoteTransportMode.lan) => copy.webCrossLanDirect,
      (LinkStatus.online, RemoteTransportMode.p2p) => copy.webCrossDirect,
      _ => null,
    };
    final stateLabel = switch ((desktop?.status, desktop?.locked)) {
      (LinkStatus.online, true) => copy.webCrossLocked,
      (LinkStatus.online, _) => pathLabel ?? copy.webCrossConnected,
      (LinkStatus.connecting || LinkStatus.retrying, _) => copy.webCrossConnecting,
      _ => copy.webCrossOffline,
    };
    final destination = _destination;
    final showNoComputersEmpty =
        account.ready &&
        account.signedIn &&
        computer == null &&
        _checkedComputers &&
        account.computers.isEmpty &&
        account.error == null;
    return AppPage(
      key: PageStorageKey((destination, computer?.id)),
      title: destination.label(copy),
      subtitle: computer == null || desktop == null
          ? null
          : Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _WorkspaceStatusLabel(stateLabel),
                if (desktop.locked == true && pathLabel != null) _WorkspaceStatusLabel(pathLabel),
                Text(computer.name),
              ],
            ),
      actions: [
        if (account.ready && account.signedIn && !showNoComputersEmpty)
          GlassIconButton(
            icon: AppIcons.computer,
            tooltip: copy.webCrossComputers,
            onPressed: () => showWebCrossComputers(context),
          ),
        if (desktop?.status == LinkStatus.online)
          WebCrossRefreshButton(
            tooltip: destination == WebCrossDestination.browser ? copy.webCrossRefreshBrowsers : null,
            onPressed: () {
              final desktop = ref.read(controller!.notifier);
              if (destination == WebCrossDestination.browser) {
                unawaited(desktop.refreshBrowsers());
              } else {
                unawaited(desktop.refresh());
              }
            },
          ),
      ],
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: SegmentedPill<WebCrossDestination>(
              key: _destinationPillKey,
              height: 44,
              segments: [for (final item in WebCrossDestination.values) PillSegment(item, item.label(copy))],
              selected: destination,
              onChanged: (value) => setState(() => _destination = value),
            ),
          ),
        ),
        if (!account.ready || (account.signedIn && computer == null && !_checkedComputers))
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: account.error != null
                  ? EmptyView(
                      icon: AppIcons.warning,
                      title: accountError(copy, account.error),
                      actionLabel: copy.commonRetry,
                      onAction: () => ref.read(webCrossAccountProvider.notifier).initialize(),
                    )
                  : const _Loading(),
            ),
          )
        else if (!account.signedIn)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: EmptyView(
                icon: AppIcons.account,
                title: copy.webCrossSignIn,
                message: account.error == null ? copy.webCrossSignInHint : accountError(copy, account.error),
                actionLabel: copy.webCrossLogIn,
                onAction: () => openWebCrossAccount(context),
              ),
            ),
          )
        else if (computer == null)
          if (account.computers.isEmpty && account.error == null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: _NoComputersView(onRefresh: _refreshComputers)),
            )
          else
            SliverToBoxAdapter(
              child: ComputerList(account: account, onRefresh: _refreshComputers),
            )
        else if (desktop != null)
          if (desktop.status != LinkStatus.online)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: DesktopConnectionView(
                  status: desktop.status,
                  failure: desktop.failure,
                  onConnect: () => ref.read(controller!.notifier).connect(),
                ),
              ),
            )
          else if (!desktop.hasSnapshot)
            const SliverFillRemaining(hasScrollBody: false, child: Center(child: _Loading()))
          else ...[
            if (desktop.locked == true)
              SliverToBoxAdapter(
                child: ListPageCard(
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  children: [ListPageRow(icon: AppIcons.taskBlocked, title: copy.webCrossLocked)],
                ),
              ),
            switch (destination) {
              WebCrossDestination.tasks => TaskList(
                computer: computer,
                filter: _taskFilter,
                onFilter: (filter) => setState(() => _taskFilter = filter),
                onOpenTask: (id) => openTaskPage(
                  context,
                  computer,
                  id,
                  onOpenPage: (detailContext, page) => openBrowserPage(detailContext, computer, page),
                ),
                onOpenPage: (page) => openBrowserPage(context, computer, page),
              ),
              WebCrossDestination.browser => BrowserList(
                computer: computer,
                search: _browserSearch,
                filter: _browserFilter,
                onFilter: (filter) => setState(() => _browserFilter = filter),
              ),
            },
          ],
      ],
    );
  }
}

class _WorkspaceStatusLabel extends StatelessWidget {
  const _WorkspaceStatusLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: ShapeDecoration(color: theme.colorScheme.surfaceContainerHighest, shape: const StadiumBorder()),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(label, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ),
    );
  }
}

class _NoComputersView extends ConsumerStatefulWidget {
  const _NoComputersView({required this.onRefresh});

  final Future<void> Function() onRefresh;

  @override
  ConsumerState<_NoComputersView> createState() => _NoComputersViewState();
}

class _NoComputersViewState extends ConsumerState<_NoComputersView> {
  bool _refreshing = false;

  Future<void> _handleRefresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) {
        final current = ref.read(webCrossAccountProvider);
        final stillEmpty = current.signedIn && current.error == null && current.computers.isEmpty;
        setState(() => _refreshing = false);
        if (stillEmpty) {
          showBriefNotice(context, context.l10n.webCrossNoComputersRefreshed);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    ref.watch(webCrossVisibleComputersRefreshProvider);
    return EmptyView(
      icon: AppIcons.computer,
      title: copy.webCrossNoComputers,
      message: copy.webCrossPairHint,
      action: OutlinedButton(
        onPressed: _refreshing ? null : _handleRefresh,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_refreshing) ...[const WebCrossConnectingIcon(size: 16), const SizedBox(width: 8)],
            Text(copy.webCrossRefresh),
          ],
        ),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(28),
    child: Center(child: SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))),
  );
}
