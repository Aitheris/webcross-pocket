import '../../../l10n/l10n.dart';
import '../../../ui/common/status_chip.dart';
import '../../desktop/task_models.dart';

(String, StatusTone) taskStatus(L10n copy, TaskStatus status) => switch (status) {
  TaskStatus.queued => (copy.webCrossTaskStatusQueued, StatusTone.idle),
  TaskStatus.running => (copy.webCrossTaskStatusRunning, StatusTone.busy),
  TaskStatus.paused => (copy.webCrossTaskStatusPaused, StatusTone.warn),
  TaskStatus.cancelling => (copy.webCrossTaskStatusCancelling, StatusTone.busy),
  TaskStatus.succeeded => (copy.webCrossTaskStatusSucceeded, StatusTone.ok),
  TaskStatus.failed => (copy.webCrossTaskStatusFailed, StatusTone.error),
  TaskStatus.cancelled => (copy.webCrossTaskStatusCancelled, StatusTone.idle),
  TaskStatus.interrupted => (copy.webCrossTaskStatusInterrupted, StatusTone.warn),
  TaskStatus.superseded => (copy.webCrossTaskStatusSuperseded, StatusTone.idle),
  TaskStatus.unknown => (copy.webCrossTaskStatusUnknown, StatusTone.idle),
};
