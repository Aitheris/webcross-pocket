import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/connection_state.dart';
import '../../state/draft_store.dart';
import '../../state/hosts_state.dart';
import '../../state/sessions_state.dart';
import '../../state/workspaces_state.dart';
import '../account/account_models.dart';
import 'account_state.dart';

final webCrossChatTargetProvider = FutureProvider.autoDispose.family<HostRef?, (Computer, String)>((ref, target) async {
  final (computer, sessionId) = target;
  final host = HostRef.webrtc(computer.id, name: computer.name);
  if (ref.watch(activeHostProvider) != host) return null;
  final connection = ref.watch(activeConnectionProvider).asData?.value;
  if (connection == null || connection.kind != host.kind || connection.hostId != host.id) return null;
  return await connection.client.projections(sessionId) == null ? null : host;
}, retry: (_, _) => null);

final webCrossBrowserSessionProvider = Provider(
  (ref) => (Computer computer, bool Function() isMounted) async {
    final host = HostRef.webrtc(computer.id, name: computer.name);
    if (ref.read(activeHostProvider) != host) {
      await ref.read(webCrossAccountProvider.notifier).chooseComputer(computer);
    }
    bool isCurrent() => isMounted() && ref.read(activeHostProvider) == host;
    if (!isCurrent()) return null;

    final connection = await ref.read(remoteConnectionProvider(host).future);
    if (!isCurrent() || connection == null) return null;
    ref.read(workspacesProvider);
    final sessions = await connection.client.listSessions();
    if (!isCurrent()) return null;

    final selected = await workspaceForNewSession(ref);
    if (!isCurrent()) return null;
    final registry = await _browserWorkspaces(ref);
    if (!isCurrent()) return null;
    final workspace =
        registry.byId(selected) ??
        (selected == null && connection.workingDirectory == null
            ? recentWorkspace(registry.workspaces, sessions)
            : null);
    final drafts = ref.read(draftStoreProvider);
    if (registry.ready && drafts.loaded) {
      final current = ref.read(currentSessionProvider);
      String? reusable;
      for (final session in sessions) {
        final id = session.sessionId;
        final draft = drafts.drafts[id];
        if (!session.blank || session.running || session.isSubagent || registry.archivedSessionIds.contains(id)) {
          continue;
        }
        if (session.projections.agentPreset == 'webcross-workflow-review') continue;
        if (draft != null && (draft.text.isNotEmpty || draft.attachments.isNotEmpty)) continue;
        if (workspace != null) {
          if (!workspace.sessionIds.contains(id)) continue;
        } else if (selected != null ||
            (connection.workingDirectory != null && session.cwd != connection.workingDirectory) ||
            (connection.workingDirectory == null && registry.workspaces.isNotEmpty)) {
          continue;
        }
        if (id == current) {
          reusable = id;
          break;
        }
        reusable ??= id;
      }
      if (reusable != null) {
        final session = await connection.client.createSession(sessionId: reusable, workspaceId: workspace?.workspaceId);
        return isCurrent() ? session.sessionId : null;
      }
    }
    return ref.read(sessionsProvider.notifier).createForConnection(connection, isCurrent: isCurrent);
  },
);

Future<WorkspacesState> _browserWorkspaces(Ref ref) async {
  final initial = ref.read(workspacesProvider);
  if (initial.status != WorkspacesStatus.loading) return initial;
  final ready = Completer<WorkspacesState>();
  final subscription = ref.listen(workspacesProvider, (_, next) {
    if (next.status != WorkspacesStatus.loading && !ready.isCompleted) ready.complete(next);
  });
  try {
    return await ready.future.timeout(const Duration(seconds: 3), onTimeout: () => ref.read(workspacesProvider));
  } finally {
    subscription.close();
  }
}
