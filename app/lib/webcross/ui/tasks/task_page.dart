import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../ui/chat/render/markdown_body.dart';
import '../../../ui/common/empty_view.dart';
import '../../../ui/common/list_page_row.dart';
import '../../../ui/common/page_hero.dart';
import '../../../ui/common/status_chip.dart';
import '../../../ui/session/workspace_files.dart' show formatBytes;
import '../../../ui/shell/page_frame.dart';
import '../../../ui/theme/app_icons.dart';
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

class _TaskPage extends ConsumerWidget {
  const _TaskPage({required this.computer, required this.id, required this.onOpenPage});

  final Computer computer;
  final String id;
  final void Function(BuildContext, PageTarget) onOpenPage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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

    return AppPage(
      title: task?.title ?? copy.webCrossTaskDetail,
      hero: task == null || status == null
          ? null
          : PageHero(
              title: task.title,
              subtitle: Text(shortTime(context, task.updatedAt)),
              stats: [if (task.actionCount case final count?) (count.toString(), copy.webCrossTaskSteps)],
              leading: const Icon(AppIcons.todo, size: 28),
              trailing: StatusChip(tone: status.$2, label: status.$1),
            ),
      actions: [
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
        ] else
          SliverList.list(
            children: [
              if (!connected)
                DesktopConnectionBanner(
                  status: state.status,
                  failure: state.failure,
                  onConnect: () => ref.read(desktopControllerProvider(computer).notifier).connect(),
                ),
              if (task?.objective case final objective?)
                Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: Text(objective)),
              if (data != null) ...[
                ListPageCard(
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  children: [
                    if (task?.page case final page?)
                      ListPageRow(
                        icon: AppIcons.browser,
                        title: copy.webCrossOpenPage,
                        onTap: () => onOpenPage(context, page),
                      ),
                    if (data.sessionId case final sessionId?)
                      WebCrossChatLink(computer: computer, sessionId: sessionId),
                  ],
                ),
                if (data.result case final result?) _TaskResult(result),
              ],
              if (files) _TaskFiles(target: target, enabled: connected),
              if (data != null)
                _Steps(
                  timeline: data,
                  loadMore: !connected || !_hasMore(data) ? null : ref.read(provider.notifier).loadOlder,
                  onGroup: !connected || data.execution == null
                      ? null
                      : (id, action) => _openGroup(context, target, id, action, data.execution!.snapshot),
                ),
            ],
          ),
      ],
    );
  }
}

class _TaskResult extends StatelessWidget {
  const _TaskResult(this.result);

  final TaskResult result;

  @override
  Widget build(BuildContext context) {
    if (result.summary == null && result.failureReason == null && result.artifacts.isEmpty) {
      return const SizedBox.shrink();
    }
    return ListPageCard(
      title: context.l10n.webCrossTaskResult,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        if (result.summary case final summary?)
          Padding(
            padding: const EdgeInsets.all(16),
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
  const _TaskFiles({required this.target, required this.enabled});

  final TaskLocation target;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final copy = context.l10n;
    final provider = taskFilesProvider(target);
    final state = ref.watch(provider);
    final page = state.value;
    if (page?.items.isEmpty != false && !state.hasError) return const SizedBox.shrink();
    return ListPageCard(
      title: copy.webCrossTaskFiles,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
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
    return ListPageCard(
      title: copy.webCrossTaskSteps,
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
