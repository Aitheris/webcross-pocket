import 'package:dsh_client/dsh_client.dart';

import '../../state/mention_state.dart';
import '../protocol/wire.dart';
import '../protocol/workflow_reference.dart';

Future<List<WorkflowMentionCandidate>> listWebCrossWorkflowMentions(DshClient? client) async {
  const endpoint = 'workshop.getMentionItems';
  if (client == null || !client.supportsEndpoint(endpoint)) return const [];
  final value = object(await client.rpc.call(endpoint));
  if (value['items'] == null) return const [];
  return rows(value, 'items', (row) {
    final id = string(row, 'workshopId');
    final label = string(row, 'name');
    return (
      id: id,
      label: label,
      description: string(row, 'description'),
      reference: formatWorkflowReference(id, label),
    );
  });
}
