import '../../l10n/l10n.dart';

({String name, String description})? webCrossAgentPresetCopy(String id) => switch (id) {
  'webcross-workflow-review' => (
    name: appL10n.webCrossWorkflowReviewPreset,
    description: appL10n.webCrossWorkflowReviewDescription,
  ),
  _ => null,
};
