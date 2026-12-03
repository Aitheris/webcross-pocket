import '../protocol/wire.dart';
import 'browser_models.dart';
import 'task_models.dart';

class DesktopSnapshot {
  const DesktopSnapshot({
    required this.locked,
    required this.hasHarness,
    this.assistantReady = false,
    this.assistantEndpoints = const {},
    required this.tasks,
    required this.browsers,
    required this.attentions,
    required this.sessionAttentions,
  });

  factory DesktopSnapshot.fromJson(Json json) => DesktopSnapshot(
    locked: field<bool>(json, 'locked'),
    hasHarness: field<bool>(json, 'hasHarness'),
    assistantReady: field<bool?>(json, 'assistantReady') ?? false,
    assistantEndpoints: (field<List<Object?>?>(json, 'assistantEndpoints') ?? const []).cast<String>().toSet(),
    tasks: rows(json, 'tasks', TaskSummary.fromJson),
    browsers: rows(json, 'browsers', BrowserInstance.fromJson),
    attentions: rows(json, 'attentions', Attention.fromJson),
    sessionAttentions: rows(json, 'sessionAttentions', SessionAttention.fromJson),
  );

  final bool locked;
  final bool hasHarness;
  final bool assistantReady;
  final Set<String> assistantEndpoints;
  final List<TaskSummary> tasks;
  final List<BrowserInstance> browsers;
  final List<Attention> attentions;
  final List<SessionAttention> sessionAttentions;

  DesktopSnapshot copyWith({required bool locked}) => DesktopSnapshot(
    locked: locked,
    hasHarness: hasHarness,
    assistantReady: assistantReady,
    assistantEndpoints: assistantEndpoints,
    tasks: tasks,
    browsers: browsers,
    attentions: attentions,
    sessionAttentions: sessionAttentions,
  );
}

class Attention {
  const Attention(this.attentionId, this.linkedSessionId, this.reason, this.page);

  factory Attention.fromJson(Json json) {
    final pageId = field<String?>(json, 'pageId');
    final fleetId = field<String?>(json, 'fleetId');
    return Attention(
      string(json, 'attentionId'),
      field<String?>(json, 'linkedSessionAttentionId'),
      field<String?>(json, 'reason'),
      pageId == null || fleetId == null ? null : PageTarget(fleetId, pageId, pauseId: field<String?>(json, 'pauseId')),
    );
  }

  final String attentionId;
  final String? linkedSessionId;
  final String? reason;
  final PageTarget? page;
}

class SessionAttention {
  const SessionAttention(this.id, this.sessionId, this.tool, this.reason);

  factory SessionAttention.fromJson(Json json) => SessionAttention(
    string(json, 'id'),
    string(json, 'sessionId'),
    field<String?>(json, 'tool'),
    field<String?>(json, 'reason'),
  );

  final String id;
  final String sessionId;
  final String? tool;
  final String? reason;
}
