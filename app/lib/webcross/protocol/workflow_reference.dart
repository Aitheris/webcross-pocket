import 'dart:convert';

const _prefix = 'WebCross workflow: ';
final _reference = RegExp(
  r'WebCross workflow: (\{"workshopId":"[0-9a-fA-F-]{36}","name":"(?:[^"\\\x00-\x1f]|\\(?:["\\/bfnrt]|u[0-9a-fA-F]{4}))*"\})',
);

String formatWorkflowReference(String id, String name) => '$_prefix${jsonEncode({'workshopId': id, 'name': name})}';

Iterable<({int start, int end, String label})> workflowReferences(String text) sync* {
  for (final match in _reference.allMatches(text)) {
    final value = jsonDecode(match[1]!) as Map<String, Object?>;
    yield (start: match.start, end: match.end, label: value['name']! as String);
  }
}
