import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/connection_state.dart';
import '../../state/hosts_state.dart';
import '../account/account_models.dart';

final webCrossChatTargetProvider = FutureProvider.autoDispose.family<HostRef?, (Computer, String)>((ref, target) async {
  final (computer, sessionId) = target;
  final host = HostRef.webrtc(computer.id, name: computer.name);
  if (ref.watch(activeHostProvider) != host) return null;
  final connection = ref.watch(activeConnectionProvider).asData?.value;
  if (connection == null || connection.kind != host.kind || connection.hostId != host.id) return null;
  return await connection.client.projections(sessionId) == null ? null : host;
}, retry: (_, _) => null);
