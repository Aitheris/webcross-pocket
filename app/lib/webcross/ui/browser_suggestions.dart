import '../../l10n/l10n.dart';
import '../../ui/chat/empty_actions.dart';
import '../../ui/chat/empty_state.dart';
import '../../ui/theme/app_icons.dart';

List<ChatSuggestion> webCrossSuggestions(L10n l10n) => [
  ChatSuggestion(
    AppIcons.search,
    l10n.webCrossSuggestResearch,
    l10n.webCrossSuggestResearchPrompt,
    detail: l10n.webCrossSuggestResearchHint,
    tint: SuggestionTint.teal,
  ),
  ChatSuggestion(
    AppIcons.balance,
    l10n.webCrossSuggestCompare,
    l10n.webCrossSuggestComparePrompt,
    detail: l10n.webCrossSuggestCompareHint,
    tint: SuggestionTint.violet,
  ),
  ChatSuggestion(
    AppIcons.document,
    l10n.webCrossSuggestSummary,
    l10n.webCrossSuggestSummaryPrompt,
    detail: l10n.webCrossSuggestSummaryHint,
    tint: SuggestionTint.amber,
  ),
  ChatSuggestion(
    AppIcons.spreadsheet,
    l10n.webCrossSuggestCollect,
    l10n.webCrossSuggestCollectPrompt,
    detail: l10n.webCrossSuggestCollectHint,
    tint: SuggestionTint.blue,
  ),
];
