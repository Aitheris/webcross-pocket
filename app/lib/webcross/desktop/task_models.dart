import '../protocol/wire.dart';
import 'browser_models.dart';

enum TaskStatus {
  queued,
  running,
  paused,
  cancelling,
  succeeded,
  failed,
  cancelled,
  interrupted,
  superseded,
  unknown;

  bool get active => switch (this) {
    queued || running || paused || cancelling => true,
    _ => false,
  };
}

class TaskSummary {
  const TaskSummary(this.id, this.title, this.status, this.updatedAt, {this.objective, this.actionCount, this.page});

  factory TaskSummary.fromJson(Json json) {
    final progress = object(json['progress']);
    return TaskSummary(
      string(json, 'taskId'),
      string(json, 'title'),
      TaskStatus.values.asNameMap()[string(json, 'status')] ?? TaskStatus.unknown,
      field<num>(json, 'updatedAt').toInt(),
      objective: field<String?>(json, 'objective'),
      actionCount: field<int?>(progress, 'actionCount') ?? field<int?>(progress, 'completedCalls'),
      page: json['page'] == null ? null : PageTarget.fromJson(object(json['page'])),
    );
  }

  final String id;
  final String title;
  final TaskStatus status;
  final int updatedAt;
  final String? objective;
  final int? actionCount;
  final PageTarget? page;
}

class TaskTimeline {
  const TaskTimeline({
    required this.currentTask,
    required this.items,
    this.sessionId,
    this.nextCursor,
    this.execution,
    this.result,
  });

  factory TaskTimeline.fromJson(Json json) => TaskTimeline(
    currentTask: TaskSummary.fromJson(object(json['currentTask'])),
    items: rows(json, 'items', TaskTimelineEntry.fromJson),
    sessionId: field<String?>(json, 'sessionId'),
    nextCursor: field<String?>(json, 'nextCursor'),
    execution: json['execution'] == null ? null : TaskExecutionPagination.fromJson(object(json['execution'])),
    result: json['result'] == null ? null : TaskResult.fromJson(object(json['result'])),
  );

  final TaskSummary currentTask;
  final List<TaskTimelineEntry> items;
  final String? sessionId;
  final String? nextCursor;
  final TaskExecutionPagination? execution;
  final TaskResult? result;

  TaskTimeline append(TaskTimeline older) => TaskTimeline(
    currentTask: currentTask,
    items: [...items, ...older.items],
    sessionId: sessionId,
    nextCursor: older.nextCursor,
    execution: older.execution,
    result: result,
  );
}

class TaskExecutionPagination {
  const TaskExecutionPagination(this.page, this.totalPages, this.snapshot);

  factory TaskExecutionPagination.fromJson(Json json) =>
      TaskExecutionPagination(field<int>(json, 'page'), field<int>(json, 'totalPages'), field<int>(json, 'snapshot'));

  final int page;
  final int totalPages;
  final int snapshot;
}

class TaskResult {
  const TaskResult(this.summary, this.failureReason, this.artifacts);

  factory TaskResult.fromJson(Json json) => TaskResult(
    field<String?>(json, 'summary'),
    field<String?>(json, 'failureReason'),
    rows(json, 'artifacts', TaskArtifact.fromJson),
  );

  final String? summary;
  final String? failureReason;
  final List<TaskArtifact> artifacts;
}

class TaskArtifact {
  const TaskArtifact(this.kind, this.title, this.summary);

  factory TaskArtifact.fromJson(Json json) =>
      TaskArtifact(string(json, 'kind'), string(json, 'title'), field<String?>(json, 'summary'));

  final String kind;
  final String title;
  final String? summary;
}

sealed class TaskTimelineEntry {
  const TaskTimelineEntry(this.timestamp);

  factory TaskTimelineEntry.fromJson(Json json) {
    final timestamp = field<num>(json, 'timestamp').toInt();
    return switch (string(json, 'kind')) {
      'call' => TimelineCall(timestamp, object(json['call'])),
      'event' => TimelineEvent(timestamp, object(json['event'])),
      _ => throw const FormatException('未知的任务记录类型'),
    };
  }

  final int timestamp;
}

final class TimelineCall extends TaskTimelineEntry {
  TimelineCall(super.timestamp, Json json)
    : kind = string(json, 'kind'),
      status = string(json, 'status'),
      action = field<String?>(json, 'action'),
      label = field<String?>(json, 'label'),
      purpose = field<String?>(json, 'purpose'),
      id = field<int?>(json, 'id'),
      childCount = field<int?>(json, 'childCount') ?? 0,
      errorCode = field<String?>(json, 'errorCode'),
      incomplete = field<bool?>(json, 'incomplete') ?? false;

  final String kind;
  final String status;
  final String? action;
  final String? label;
  final String? purpose;
  final int? id;
  final int childCount;
  final String? errorCode;
  final bool incomplete;
}

final class TimelineEvent extends TaskTimelineEntry {
  TimelineEvent(super.timestamp, Json json) : summary = string(json, 'summary'), severity = string(json, 'severity');

  final String summary;
  final String severity;
}

class TaskFile {
  TaskFile.fromJson(Json json)
    : id = field<int>(json, 'id'),
      name = string(json, 'name'),
      actionName = string(json, 'actionName'),
      actionPurpose = field<String?>(json, 'actionPurpose'),
      status = string(json, 'status'),
      mimeType = field<String?>(json, 'mimeType'),
      bytes = field<int?>(json, 'bytes'),
      errorCode = field<String?>(json, 'errorCode');

  final int id;
  final String name;
  final String actionName;
  final String? actionPurpose;
  final String status;
  final String? mimeType;
  final int? bytes;
  final String? errorCode;
}

class TaskFilesPage {
  const TaskFilesPage({required this.items, this.nextCursor});

  factory TaskFilesPage.fromJson(Json json) =>
      TaskFilesPage(items: rows(json, 'items', TaskFile.fromJson), nextCursor: field<int?>(json, 'nextCursor'));

  final List<TaskFile> items;
  final int? nextCursor;
}
