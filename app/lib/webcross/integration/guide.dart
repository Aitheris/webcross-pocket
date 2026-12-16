import '../../state/ask_ai.dart';

const _guideAssetPrefix = 'assets/webcross/guide';
const _guideAttachmentPrefix = 'webcross-guide';

String? _webCrossGuideSlug(String page, {AskAiTopic? topic}) {
  if (topic == AskAiTopic.overview) return 'overview';
  if (topic == AskAiTopic.remote || page == '03-engine-hosts') return 'remote';
  if (page == '10-settings') return 'settings';
  return null;
}

GuideAttachmentTarget resolveWebCrossGuideTarget(String page, {required bool english, AskAiTopic? topic}) {
  final slug = _webCrossGuideSlug(page, topic: topic);
  if (slug == null) return defaultGuideTarget(page, english: english, topic: topic);
  final lang = english ? 'en' : 'zh';
  return (asset: '$_guideAssetPrefix/$lang-$slug.md', filename: '$_guideAttachmentPrefix-$slug.md');
}
