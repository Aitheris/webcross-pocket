import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../ui/chat/render/markdown_body.dart';
import '../../../ui/common/app_sheet.dart' show groupTitleStyle;
import '../../../ui/common/brief_notice.dart';
import '../../../ui/common/empty_view.dart';
import '../../../ui/common/list_page_row.dart';
import '../../../ui/common/page_hero.dart';
import '../../../ui/common/status_chip.dart';
import '../../../ui/session/workspace_files.dart' show formatBytes;
import '../../../ui/shell/page_frame.dart';
import '../../../ui/theme/app_icons.dart';
import '../../../ui/theme/motion.dart';
import '../../account/account_models.dart';
import '../../state/desktop_controller.dart';
import '../../desktop/browser_models.dart';
import '../../desktop/task_models.dart';
import '../session/session_handoff.dart';
import 'task_file_page.dart';
import '../../state/tasks_state.dart';
import '../common/widgets.dart';
import 'task_labels.dart';
import 'task_status.dart';

Future<void> openTaskPage(
  BuildContext context,
  Computer computer,
  String id, {
  required void Function(BuildContext, PageTarget) onOpenPage,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => _TaskPage(computer: computer, id: id, onOpenPage: onOpenPage),
  ),
);

class _TaskPage extends ConsumerStatefulWidget {
  const _TaskPage({required this.computer, required this.id, required this.onOpenPage});

  final Computer computer;
  final String id;
  final void Function(BuildContext, PageTarget) onOpenPage;

  @override
  ConsumerState<_TaskPage> createState() => _TaskPageState();
}

class _TaskPageState extends ConsumerState<_TaskPage> {
  final _result = GlobalKey();
  final _files = GlobalKey();
  final _steps = GlobalKey();
  bool _scrollable = false;
  bool? _stepsExpanded;

  @override
  Widget build(BuildContext context) {
    final computer = widget.computer;
    final id = widget.id;
    final copy = context.l10n;
    final state = ref.watch(desktopControllerProvider(computer));
    final target = (computer: computer, id: id);
    final provider = taskTimelineProvider(target);
    final timeline = ref.watch(provider);
    final data = timeline.value;
    final connected = state.status == LinkStatus.online;
    final task = state.snapshot?.tasks.where((task) => task.id == id).firstOrNull ?? data?.currentTask;
    final status = task == null ? null : taskStatus(copy, task.status);
    final files = state.snapshot?.hasHarness == true && id.startsWith('dsh-') && state.snapshot?.locked == false;

    final result = data?.result;
    final showResult =
        result != null && (result.summary != null || result.failureReason != null || result.artifacts.isNotEmpty);
    final objective = showResult ? null : task?.objective;
    final expanded =
        _stepsExpanded ?? (!showResult || task?.status == TaskStatus.failed || task?.status.active == true);
    final fileState = files && data != null ? ref.watch(taskFilesProvider(target)) : null;
    final showFiles = fileState != null && (fileState.hasError || fileState.value?.items.isNotEmpty == true);

    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        if (notification.depth != 0) return false;
        final scrollable = notification.metrics.maxScrollExtent > notification.metrics.minScrollExtent;
        if (_scrollable != scrollable) setState(() => _scrollable = scrollable);
        return false;
      },
      child: AppPage(
        title: task?.title ?? copy.webCrossTaskDetail,
        hero: task == null || status == null
            ? null
            : PageHero(
                title: task.title,
                subtitle: Text(shortTime(context, task.updatedAt)),
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                trailing: StatusChip(tone: status.$2, label: status.$1),
              ),
        actions: [
          if (data != null && _scrollable)
            PopupMenuButton<VoidCallback>(
              tooltip: copy.webCrossTaskContents,
              icon: const Icon(AppIcons.menu),
              position: PopupMenuPosition.under,
              onSelected: (jump) => jump(),
              itemBuilder: (_) => [
                PopupMenuItem(value: () => _jumpToEdge(bottom: false), child: Text(copy.webCrossTaskTop)),
                if (showResult) _sectionItem(copy.webCrossTaskResult, _result),
                if (showFiles) _sectionItem(copy.webCrossTaskFiles, _files),
                _sectionItem(copy.webCrossTaskSteps, _steps),
                PopupMenuItem(value: () => _jumpToEdge(bottom: true), child: Text(copy.webCrossTaskBottom)),
              ],
            ),
          if (connected)
            WebCrossRefreshButton(
              onPressed: () {
                ref.invalidate(provider);
                if (files) ref.invalidate(taskFilesProvider(target));
              },
            ),
        ],
        slivers: [
          if (!connected && data == null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: DesktopConnectionView(
                  status: state.status,
                  failure: state.failure,
                  onConnect: () => ref.read(desktopControllerProvider(computer).notifier).connect(),
                ),
              ),
            )
          else if (data == null && connected) ...[
            if (task?.objective case final objective?)
              SliverToBoxAdapter(
                child: Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: Text(objective)),
              ),
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: timeline.hasError
                    ? EmptyView(
                        icon: AppIcons.warning,
                        title: copy.webCrossRequestFailed,
                        actionLabel: copy.commonRetry,
                        onAction: () => ref.invalidate(provider),
                      )
                    : const CircularProgressIndicator(),
              ),
            ),
          ] else ...[
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!connected)
                    DesktopConnectionBanner(
                      status: state.status,
                      failure: state.failure,
                      onConnect: () => ref.read(desktopControllerProvider(computer).notifier).connect(),
                    ),
                  if (objective != null)
                    Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: Text(objective)),
                ],
              ),
            ),
            if (showResult) SliverToBoxAdapter(key: _result, child: _TaskResult(result)),
            if (showFiles)
              SliverToBoxAdapter(
                key: _files,
                child: _TaskFiles(target: target, enabled: connected, state: fileState),
              ),
            if (data != null)
              SliverToBoxAdapter(
                key: _steps,
                child: Column(
                  children: [
                    const Divider(),
                    ListPageRow(
                      title: copy.webCrossTaskSteps,
                      meta: task?.actionCount?.toString(),
                      trailing: Icon(expanded ? AppIcons.collapse : AppIcons.expand),
                      chevron: false,
                      onTap: () => setState(() => _stepsExpanded = !expanded),
                    ),
                    if (expanded)
                      _Steps(
                        timeline: data,
                        loadMore: !connected || !_hasMore(data) ? null : ref.read(provider.notifier).loadOlder,
                        onGroup: !connected || data.execution == null
                            ? null
                            : (id, action) => _openGroup(context, target, id, action, data.execution!.snapshot),
                      ),
                  ],
                ),
              ),
            if (data != null && (task?.page != null || data.sessionId != null))
              SliverToBoxAdapter(
                child: ListPageCard(
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  children: [
                    if (task?.page case final page?)
                      ListPageRow(
                        icon: AppIcons.browser,
                        title: copy.webCrossOpenPage,
                        onTap: () => widget.onOpenPage(context, page),
                      ),
                    if (data.sessionId case final sessionId?)
                      WebCrossChatLink(computer: computer, sessionId: sessionId),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  PopupMenuItem<VoidCallback> _sectionItem(String label, GlobalKey key) => PopupMenuItem(
    value: () {
      if (key == _steps) setState(() => _stepsExpanded = true);
      WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToSection(key));
    },
    child: Text(label),
  );

  void _jumpToSection(GlobalKey key) {
    final anchor = key.currentContext;
    if (anchor == null) return;
    final sliver = anchor.findRenderObject()! as RenderSliver;
    final position = Scrollable.of(anchor).position;
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight + 12;
    _scroll(position, sliver.constraints.precedingScrollExtent - top);
  }

  void _jumpToEdge({required bool bottom}) {
    final position = Scrollable.of(_steps.currentContext!).position;
    _scroll(position, bottom ? position.maxScrollExtent : position.minScrollExtent);
  }

  void _scroll(ScrollPosition position, double offset) {
    final target = offset.clamp(position.minScrollExtent, position.maxScrollExtent);
    if (AppMotion.reduced(context)) {
      position.jumpTo(target);
    } else {
      position.animateTo(target, duration: AppMotion.emphasized, curve: AppMotion.glide);
    }
  }
}

class _TaskResult extends StatelessWidget {
  const _TaskResult(this.result);

  final TaskResult result;

  @override
  Widget build(BuildContext context) {
    final summary = result.summary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(context.l10n.webCrossTaskResult, style: Theme.of(context).textTheme.titleMedium),
                ),
              ),
              if (summary != null)
                IconButton(
                  tooltip: context.l10n.commonCopy,
                  icon: const Icon(AppIcons.copy, size: 18),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: summary));
                    if (context.mounted) showBriefNotice(context, context.l10n.commonCopied);
                  },
                ),
            ],
          ),
        ),
        if (summary != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: MarkdownBody(text: summary),
          ),
        if (result.failureReason case final failure?)
          ListPageRow(icon: AppIcons.warning, title: failure, titleMaxLines: 3, danger: true),
        for (final item in result.artifacts)
          ListPageRow(icon: AppIcons.document, title: item.title, subtitle: item.summary ?? item.kind),
      ],
    );
  }
}

class _TaskFiles extends ConsumerWidget {
  const _TaskFiles({required this.target, required this.enabled, required this.state});

  final AsyncValue<TaskFilesPage> state;

  final TaskLocation target;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final copy = context.l10n;
    final provider = taskFilesProvider(target);
    final page = state.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Semantics(header: true, child: Text(copy.webCrossTaskFiles, style: groupTitleStyle(context))),
        ),
        if (state.hasError && enabled)
          ListPageRow(
            icon: AppIcons.warning,
            title: copy.webCrossRequestFailed,
            subtitle: copy.commonRetry,
            onTap: () => ref.invalidate(provider),
          ),
        if (page != null)
          for (final file in page.items)
            ListPageRow(
              icon: file.mimeType == 'application/pdf' ? AppIcons.pdf : AppIcons.document,
              title: file.name,
              meta: file.bytes == null ? null : formatBytes(file.bytes!),
              subtitle: switch (file.status) {
                'pending' => copy.webCrossTaskStatusRunning,
                'failed' =>
                  file.errorCode == 'source-file-missing' ? copy.webCrossFileMissing : copy.webCrossFileUnavailable,
                _ => file.actionPurpose ?? taskActionLabel(copy, file.actionName),
              },
              onTap: !enabled || file.status != 'ready' ? null : () => openTaskFile(context, target, file),
            ),
        if (enabled && page?.nextCursor != null) LoadMore(ref.read(provider.notifier).loadMore),
      ],
    );
  }
}

bool _hasMore(TaskTimeline timeline) => timeline.execution == null
    ? timeline.nextCursor != null
    : timeline.execution!.page < timeline.execution!.totalPages;

Future<void> _openGroup(BuildContext context, TaskLocation target, int id, String action, int snapshot) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _StepGroup(target: target, id: id, action: action, snapshot: snapshot),
      ),
    );

class _Steps extends StatelessWidget {
  const _Steps({required this.timeline, this.loadMore, this.onGroup});

  final TaskTimeline timeline;
  final Future<void> Function()? loadMore;
  final void Function(int, String)? onGroup;

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    return Column(
      children: [
        if (timeline.items.isEmpty)
          ListPageRow(title: copy.webCrossNoSteps)
        else
          for (final item in timeline.items)
            switch (item) {
              TimelineCall() => ListPageRow(
                icon: AppIcons.history,
                title: taskActionLabel(copy, item.action ?? item.kind),
                subtitle: item.purpose ?? item.errorCode ?? shortTime(context, item.timestamp),
                meta: _activityStatus(copy, item.status, incomplete: item.incomplete),
                onTap: item.id == null || item.childCount == 0 || onGroup == null
                    ? null
                    : () => onGroup!(item.id!, item.action ?? item.kind),
              ),
              TimelineEvent() => ListPageRow(
                icon: AppIcons.history,
                title: item.summary,
                subtitle: shortTime(context, item.timestamp),
                titleMaxLines: 3,
                danger: item.severity == 'error',
              ),
            },
        if (loadMore != null) LoadMore(loadMore!),
      ],
    );
  }
}

String _activityStatus(L10n copy, String status, {bool incomplete = false}) => switch (status) {
  'ok' || 'succeeded' || 'success' || 'completed' => copy.webCrossTaskStatusSucceeded,
  'failed' || 'error' => copy.webCrossTaskStatusFailed,
  'cancelled' => copy.webCrossTaskStatusCancelled,
  'running' || 'started' => copy.webCrossTaskStatusRunning,
  'interrupted' => copy.webCrossTaskStatusInterrupted,
  _ => incomplete ? copy.webCrossTaskStatusInterrupted : status,
};

class _StepGroup extends ConsumerStatefulWidget {
  const _StepGroup({required this.target, required this.id, required this.action, required this.snapshot});

  final TaskLocation target;
  final int id;
  final String action;
  final int snapshot;

  @override
  ConsumerState<_StepGroup> createState() => _StepGroupState();
}

class _StepGroupState extends ConsumerState<_StepGroup> {
  late Future<TaskTimeline> _initial = _load(1);
  TaskTimeline? _paged;

  Future<TaskTimeline> _load(int page) =>
      ref.read(taskTimelineProvider(widget.target).notifier).loadGroupPage(widget.id, page, widget.snapshot);

  Future<void> _more(TaskTimeline data) async {
    final next = await _load(data.execution!.page + 1);
    if (mounted) setState(() => _paged = data.append(next));
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final online = ref.watch(
      desktopControllerProvider(widget.target.computer).select((state) => state.status == LinkStatus.online),
    );
    return AppPage.list(
      title: taskActionLabel(copy, widget.action),
      children: [
        FutureBuilder<TaskTimeline>(
          future: _initial,
          builder: (context, future) {
            final timeline = _paged ?? future.data;
            if (timeline == null) {
              return future.hasError
                  ? EmptyView(
                      icon: AppIcons.warning,
                      title: online ? copy.webCrossRequestFailed : copy.webCrossOffline,
                      actionLabel: online ? copy.commonRetry : null,
                      onAction: () => setState(() => _initial = _load(1)),
                    )
                  : const Center(child: CircularProgressIndicator());
            }
            return _Steps(
              timeline: timeline,
              loadMore: online && _hasMore(timeline) ? () => _more(timeline) : null,
              onGroup: online ? (id, action) => _openGroup(context, widget.target, id, action, widget.snapshot) : null,
            );
          },
        ),
      ],
    );
  }
}
