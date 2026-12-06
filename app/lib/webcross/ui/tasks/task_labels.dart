import '../../../l10n/l10n.dart';

final _acronymBoundary = RegExp(r'([A-Z]+)([A-Z][a-z])');
final _wordBoundary = RegExp(r'([a-z0-9])([A-Z])');

/// Accepts both qualified action names and the stored MCP identifiers.
///
/// Maintain Pocket labels in l10n/parts/webcross_{en,zh}.arb.
/// Use the same action identifiers as WebCross Desktop.
String taskActionLabel(L10n copy, String action) {
  final key = action
      .replaceAllMapped(_acronymBoundary, (match) => '${match[1]}_${match[2]}')
      .replaceAllMapped(_wordBoundary, (match) => '${match[1]}_${match[2]}')
      .replaceAll('.', '_')
      .toLowerCase();
  return copy.webCrossTaskActionLabel(key, action);
}
