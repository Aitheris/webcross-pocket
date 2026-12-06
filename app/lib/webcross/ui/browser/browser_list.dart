import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../ui/common/app_sheet.dart';
import '../../../ui/common/brief_notice.dart';
import '../../state/desktop_controller.dart';
import '../../account/account_models.dart';
import '../../desktop/browser_models.dart';
import '../../../ui/common/empty_view.dart';
import '../../../ui/common/expand_reveal.dart';
import '../../../ui/common/list_page_row.dart';
import '../../../ui/common/row_marks.dart';
import '../../../ui/common/search_capsule.dart';
import '../../../ui/common/segmented_pill.dart';
import '../../../ui/shell/page_frame.dart';
import '../../../ui/theme/app_icons.dart';
import '../../../ui/theme/motion.dart';
import '../common/widgets.dart';
import '../session/session_handoff.dart';
import 'browser_page.dart';

enum BrowserFilter { all, open, closed }

class BrowserList extends ConsumerStatefulWidget {
  const BrowserList({
    super.key,
    required this.computer,
    required this.search,
    required this.filter,
    required this.onFilter,
  });

  final Computer computer;
  final TextEditingController search;
  final BrowserFilter filter;
  final ValueChanged<BrowserFilter> onFilter;

  @override
  ConsumerState<BrowserList> createState() => _BrowserListState();
}

class _BrowserListState extends ConsumerState<BrowserList> {
  final _expandedBrowsers = <String>{};
  final _searchExpansion = <String, bool>{};
  bool _creatingTab = false;
  String? _confirmingTab;
  String? _closingTab;

  Future<void> _close(DesktopController controller, BrowserInstance browser) async {
    final copy = context.l10n;
    final approved = await confirmWebCross(
      context,
      title: copy.webCrossCloseBrowser,
      message: copy.webCrossCloseBrowserHint,
      action: copy.webCrossCloseBrowser,
      destructive: true,
    );
    if (mounted && approved) await controller.closeBrowser(browser.fleetId);
  }

  Future<void> _createTab(DesktopController controller, String fleetId) async {
    setState(() => _creatingTab = true);
    try {
      final pageId = await showAppSheet<String>(
        context,
        isScrollControlled: true,
        builder: (_) => _NewBrowserTab(create: (url) => controller.createBrowserTab(fleetId, url)),
      );
      if (!mounted || pageId == null) return;
      final state = ref.read(desktopControllerProvider(widget.computer));
      if (state.relayed) {
        setState(() {
          _expandedBrowsers.add(fleetId);
          _searchExpansion.remove(fleetId);
        });
        return;
      }
      openBrowserPage(context, widget.computer, PageTarget(fleetId, pageId));
    } finally {
      if (mounted) setState(() => _creatingTab = false);
    }
  }

  Future<void> _closeTab(DesktopController controller, String fleetId, String pageId) async {
    setState(() {
      _confirmingTab = null;
      _closingTab = pageId;
    });
    try {
      final result = await controller.closeBrowserTab(fleetId, pageId);
      if (!mounted || result == BrowserTabCloseOutcome.closed) return;
      final copy = context.l10n;
      showBriefNotice(context, switch (result) {
        BrowserTabCloseOutcome.locked => copy.webCrossTabBusy,
        _ => copy.webCrossCloseTabCancelled,
      });
    } on Object {
      if (mounted) showBriefNotice(context, context.l10n.webCrossCloseTabFailed);
    } finally {
      if (mounted) setState(() => _closingTab = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final desktop = desktopControllerProvider(widget.computer);
    final query = widget.search.text.trim().toLowerCase();
    final (hasBrowsers, visible) = ref.watch(
      desktop.select((state) {
        final browsers = state.snapshot?.browsers ?? const <BrowserInstance>[];
        return (
          browsers.isNotEmpty,
          PocketVisibleIds([
            for (final browser in browsers)
              if (_matchesFilter(browser) &&
                  (_matchesBrowser(browser, query) || browser.pages.any((page) => _matchesPage(page, query))))
                browser.fleetId,
          ]),
        );
      }),
    );
    if (!hasBrowsers) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: EmptyView(icon: AppIcons.browser, title: copy.webCrossNoBrowsers),
        ),
      );
    }
    return SliverMainAxisGroup(
      slivers: [
        SliverList.list(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: SearchCapsule(
                controller: widget.search,
                hint: copy.webCrossSearchBrowsers,
                onChanged: (_) => setState(_searchExpansion.clear),
                onClear: () {
                  widget.search.clear();
                  setState(_searchExpansion.clear);
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: SegmentedPill<BrowserFilter>(
                height: 44,
                segments: [
                  PillSegment(BrowserFilter.all, copy.webCrossAll),
                  PillSegment(BrowserFilter.open, copy.webCrossStatusOpen),
                  PillSegment(BrowserFilter.closed, copy.webCrossBrowserStopped),
                ],
                selected: widget.filter,
                onChanged: widget.onFilter,
              ),
            ),
            for (final id in visible.values)
              Consumer(
                key: ValueKey(id),
                builder: (context, ref, _) {
                  final (browser, operation, connected, relayed) = ref.watch(
                    desktop.select(
                      (state) => (
                        state.snapshot?.browsers.where((browser) => browser.fleetId == id).firstOrNull,
                        state.browserOperations[id],
                        state.status == LinkStatus.online && state.snapshot?.locked == false,
                        state.relayed,
                      ),
                    ),
                  );
                  if (browser == null) return const SizedBox.shrink();
                  return _browserCard(browser, query, operation, connected: connected, relayed: relayed);
                },
              ),
          ],
        ),
        if (visible.values.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: EmptyView(icon: AppIcons.search, title: copy.webCrossNoMatchingBrowsers),
            ),
          ),
      ],
    );
  }

  bool _matchesFilter(BrowserInstance browser) {
    final open = switch (browser.runtimePhase) {
      BrowserRuntimePhase.running || BrowserRuntimePhase.closing => true,
      null => browser.hasLivePages || browser.canClose,
      _ => false,
    };
    return switch (widget.filter) {
      BrowserFilter.all => true,
      BrowserFilter.open => open,
      BrowserFilter.closed => !open,
    };
  }

  bool _matchesBrowser(BrowserInstance browser, String query) =>
      browser.name.toLowerCase().contains(query) || browser.fleetId.toLowerCase().contains(query);

  bool _matchesPage(BrowserTab page, String query) =>
      page.title.toLowerCase().contains(query) || page.url.toString().toLowerCase().contains(query);

  Widget _browserCard(
    BrowserInstance browser,
    String query,
    BrowserOperationStatus? operation, {
    required bool connected,
    required bool relayed,
  }) {
    final searching = query.isNotEmpty;
    final matched = searching
        ? browser.pages.where((page) => _matchesPage(page, query)).toList()
        : const <BrowserTab>[];
    final pages = _matchesBrowser(browser, query) ? browser.pages : matched;
    final copy = context.l10n;
    final fleetId = browser.fleetId;
    final disclosureColor = Theme.of(context).colorScheme.onSurfaceVariant;
    final controller = ref.read(desktopControllerProvider(widget.computer).notifier);
    final canRunAction = connected && operation?.isPending != true;
    final canExpand = browser.hasLivePages && pages.isNotEmpty;
    final defaultExpanded = matched.isNotEmpty || _expandedBrowsers.contains(fleetId);
    final expanded = canExpand && (_searchExpansion[fleetId] ?? defaultExpanded);
    final status = _browserStatus(copy, browser, operation);
    final detail = canExpand
        ? (expanded ? copy.webCrossCollapseTabs : copy.webCrossExpandTabs)
        : (browser.hasLivePages ? copy.webCrossNoTabs : null);

    return ListPageCard(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                container: canExpand,
                button: canExpand ? true : null,
                expanded: canExpand ? expanded : null,
                child: ListPageRow(
                  icon: AppIcons.browser,
                  title: browser.name,
                  subtitle: detail == null ? status : '$status  $detail',
                  subtitleColor: canExpand ? disclosureColor : null,
                  trailing: canExpand ? RowExpandArrow(open: expanded) : null,
                  onTap: canExpand ? () => _toggleExpansion(fleetId, searching, expanded) : null,
                ),
              ),
            ),
            if (browser.canOpen || browser.canClose)
              Padding(
                padding: const EdgeInsets.only(right: ListPageRow.horizontal),
                child: Row(
                  children: [
                    if (browser.canOpen)
                      GlassIconButton(
                        icon: AppIcons.play,
                        tooltip: copy.webCrossStartBrowser,
                        onPressed: canRunAction ? () => controller.openBrowser(fleetId) : null,
                      ),
                    if (browser.canClose)
                      GlassIconButton(
                        icon: AppIcons.stop,
                        tooltip: copy.webCrossCloseBrowser,
                        onPressed: canRunAction ? () => _close(controller, browser) : null,
                      ),
                  ],
                ),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(
            spacing: 8,
            children: [
              WebCrossBrowserChatButton(computer: widget.computer, fleetId: fleetId, labelled: true),
              TextButton.icon(
                onPressed: canRunAction && browser.hasLivePages && !_creatingTab
                    ? () => _createTab(controller, fleetId)
                    : null,
                icon: const Icon(AppIcons.add),
                label: Text(copy.webCrossNewTab),
              ),
            ],
          ),
        ),
        ExpandReveal(
          open: expanded,
          duration: AppMotion.standard,
          child: ExcludeSemantics(
            excluding: !expanded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final tab in pages) ...[
                  Row(
                    children: [
                      Expanded(
                        child: ListPageRow(
                          icon: AppIcons.webApp,
                          title: tab.title.isEmpty ? copy.webCrossBrowserTab : tab.title,
                          subtitle: [
                            if (tab.active) copy.webCrossCurrentTab,
                            if (tab.url.host.isNotEmpty) tab.url.host,
                          ].join(' · '),
                          onTap: expanded && connected && !relayed
                              ? () => openBrowserPage(context, widget.computer, PageTarget(fleetId, tab.pageId))
                              : null,
                        ),
                      ),
                      WebCrossBrowserChatButton(computer: widget.computer, fleetId: fleetId, tab: tab),
                      IconButton(
                        tooltip: copy.webCrossCloseTab,
                        icon: const Icon(AppIcons.close),
                        onPressed: canRunAction && _closingTab == null
                            ? () => setState(() => _confirmingTab = tab.pageId)
                            : null,
                      ),
                    ],
                  ),
                  if (_confirmingTab == tab.pageId)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          Expanded(child: Text(copy.webCrossCloseTabConfirm)),
                          TextButton(
                            onPressed: () => setState(() => _confirmingTab = null),
                            child: Text(copy.commonCancel),
                          ),
                          FilledButton(
                            onPressed: canRunAction && _closingTab == null
                                ? () => _closeTab(controller, fleetId, tab.pageId)
                                : null,
                            child: Text(copy.webCrossCloseTab),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _toggleExpansion(String fleetId, bool searching, bool expanded) {
    setState(() {
      if (searching) {
        _searchExpansion[fleetId] = !expanded;
      } else if (expanded) {
        _expandedBrowsers.remove(fleetId);
      } else {
        _expandedBrowsers.add(fleetId);
      }
    });
  }
}

class _NewBrowserTab extends StatefulWidget {
  const _NewBrowserTab({required this.create});

  final Future<String> Function(Uri) create;

  @override
  State<_NewBrowserTab> createState() => _NewBrowserTabState();
}

class _NewBrowserTabState extends State<_NewBrowserTab> {
  final _address = TextEditingController();
  String? _error;
  bool _creating = false;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_creating) return;
    final address = _address.text.trim();
    var url = Uri.tryParse(address);
    if (url != null && !url.hasAuthority && !address.contains('://')) {
      url = Uri.tryParse('https://$address');
    }
    if (url == null ||
        (url.scheme != 'http' && url.scheme != 'https') ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.host.contains('%')) {
      setState(() => _error = context.l10n.webCrossInvalidTabUrl);
      return;
    }
    setState(() {
      _creating = true;
      _error = null;
    });
    try {
      final pageId = await widget.create(url);
      if (mounted) Navigator.of(context).pop(pageId);
    } on Object {
      if (mounted) setState(() => _error = context.l10n.webCrossCreateTabFailed);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(copy.webCrossNewTab),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _address,
                      autofocus: true,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.go,
                      autocorrect: false,
                      onSubmitted: (_) => _submit(),
                      decoration: InputDecoration(labelText: copy.webCrossTabUrl, errorText: _error),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(onPressed: _creating ? null : _submit, child: Text(copy.commonOpen)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _browserStatus(L10n copy, BrowserInstance browser, BrowserOperationStatus? operation) => switch (operation) {
  BrowserOperationStatus.opening => copy.webCrossBrowserStarting,
  BrowserOperationStatus.closing => copy.webCrossBrowserClosing,
  BrowserOperationStatus.checkingOpen || BrowserOperationStatus.checkingClose => copy.webCrossBrowserChecking,
  BrowserOperationStatus.openFailed => copy.webCrossBrowserOpenFailed,
  BrowserOperationStatus.limitReached => copy.webCrossBrowserLimit,
  BrowserOperationStatus.closeFailed => copy.webCrossBrowserCloseFailed,
  BrowserOperationStatus.cancelled => copy.webCrossTaskStatusCancelled,
  null => switch (browser.runtimePhase) {
    BrowserRuntimePhase.starting => copy.webCrossBrowserStarting,
    BrowserRuntimePhase.closing => copy.webCrossBrowserClosing,
    BrowserRuntimePhase.running => copy.webCrossStatusOpen,
    BrowserRuntimePhase.stopped => copy.webCrossBrowserStopped,
    BrowserRuntimePhase.failed => copy.webCrossBrowserOffline,
    null => browser.hasLivePages ? copy.webCrossStatusOpen : copy.webCrossBrowserOffline,
  },
};
