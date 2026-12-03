import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../account/account_models.dart';
import '../../desktop/browser_models.dart';
import '../../desktop/desktop_snapshot.dart';
import '../../desktop/task_models.dart';
import '../../../ui/common/empty_view.dart';
import '../../../ui/common/list_page_row.dart';
import '../../../ui/common/segmented_pill.dart';
import '../../../ui/common/status_chip.dart';
import '../../../ui/theme/app_icons.dart';
import '../common/widgets.dart';
import '../session/session_handoff.dart';
import 'task_status.dart';

enum TaskFilter { all, attention, running, done }

class TaskList extends StatelessWidget {
  const TaskList({
    super.key,
    required this.computer,
    required this.snapshot,
    required this.filter,
    required this.onFilter,
    required this.onOpenTask,
    required this.onOpenPage,
  });

  final Computer computer;
  final DesktopSnapshot snapshot;
  final TaskFilter filter;
  final ValueChanged<TaskFilter> onFilter;
  final ValueChanged<String> onOpenTask;
  final ValueChanged<PageTarget> onOpenPage;

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final visible = switch (filter) {
      TaskFilter.all => snapshot.tasks,
      TaskFilter.attention => const <TaskSummary>[],
      TaskFilter.running => snapshot.tasks.where((task) => task.status.active).toList(),
      TaskFilter.done => snapshot.tasks.where((task) => !task.status.active).toList(),
    };
    final pending = filter == TaskFilter.all || filter == TaskFilter.attention;
    final hasPending = pending && (snapshot.attentions.isNotEmpty || snapshot.sessionAttentions.isNotEmpty);
    final linked = {for (final item in snapshot.attentions) ?item.linkedSessionId};
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: SegmentedPill<TaskFilter>(
            height: 44,
            segments: [
              PillSegment(TaskFilter.all, copy.webCrossAll),
              PillSegment(TaskFilter.attention, copy.webCrossAttention),
              PillSegment(TaskFilter.running, copy.webCrossRunning),
              PillSegment(TaskFilter.done, copy.webCrossDone),
            ],
            selected: filter,
            onChanged: onFilter,
          ),
        ),
        if (hasPending)
          ListPageCard(
            title: copy.webCrossAttention,
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              for (final attention in snapshot.attentions)
                ListPageRow(
                  key: ValueKey(attention.attentionId),
                  icon: AppIcons.paused,
                  title: copy.webCrossPagePaused,
                  subtitle: attention.reason,
                  onTap: attention.page == null ? null : () => onOpenPage(attention.page!),
                ),
              for (final attention in snapshot.sessionAttentions)
                if (!linked.contains(attention.id))
                  WebCrossChatLink(
                    computer: computer,
                    sessionId: attention.sessionId,
                    title: attention.reason ?? attention.tool ?? copy.webCrossAttention,
                    showUnavailable: true,
                  ),
            ],
          ),
        if (visible.isNotEmpty)
          ListPageCard(
            children: [
              for (final task in visible)
                ListPageRow(
                  key: ValueKey(task.id),
                  icon: AppIcons.todo,
                  title: task.title,
                  subtitle: task.objective ?? shortTime(context, task.updatedAt),
                  trailing: _TaskStatusChip(task.status),
                  onTap: () => onOpenTask(task.id),
                ),
            ],
          )
        else if (!hasPending)
          EmptyView(
            icon: AppIcons.todo,
            title: filter == TaskFilter.attention ? copy.webCrossNoAttention : copy.webCrossNoTasks,
          ),
      ],
    );
  }
}

class _TaskStatusChip extends StatelessWidget {
  const _TaskStatusChip(this.status);

  final TaskStatus status;

  @override
  Widget build(BuildContext context) {
    final (label, tone) = taskStatus(context.l10n, status);
    return StatusChip(tone: tone, label: label);
  }
}
