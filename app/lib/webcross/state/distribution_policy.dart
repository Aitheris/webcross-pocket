import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A built-in model provider preset for China Mainland compliant distribution.
class ModelProviderPreset {
  const ModelProviderPreset({
    required this.id,
    required this.name,
    required this.api,
    required this.baseUrl,
    required this.anthropicBaseUrl,
    required this.piProvider,
  });

  final String id;
  final String name;
  final ProviderApi api;
  final String baseUrl;
  final String anthropicBaseUrl;
  final String piProvider;
}

const cnProviderPresets = <ModelProviderPreset>[
  ModelProviderPreset(
    id: 'deepseek',
    name: 'DeepSeek',
    api: ProviderApi.openaiCompletions,
    baseUrl: 'https://api.deepseek.com/v1',
    anthropicBaseUrl: 'https://api.deepseek.com/anthropic',
    piProvider: 'deepseek',
  ),
  ModelProviderPreset(
    id: 'zhipu',
    name: '智谱 GLM',
    api: ProviderApi.openaiCompletions,
    baseUrl: 'https://open.bigmodel.cn/api/paas/v4',
    anthropicBaseUrl: 'https://open.bigmodel.cn/api/anthropic',
    piProvider: 'zai-coding-cn',
  ),
  ModelProviderPreset(
    id: 'kimi',
    name: 'Kimi',
    api: ProviderApi.openaiCompletions,
    baseUrl: 'https://api.moonshot.cn/v1',
    anthropicBaseUrl: 'https://api.moonshot.cn/anthropic',
    piProvider: 'moonshotai-cn',
  ),
  ModelProviderPreset(
    id: 'minimax',
    name: 'MiniMax',
    api: ProviderApi.openaiCompletions,
    baseUrl: 'https://api.minimaxi.com/v1',
    anthropicBaseUrl: 'https://api.minimaxi.com/anthropic',
    piProvider: 'minimax-cn',
  ),
];

/// Controls which model channels, subscriptions, and presets are exposed in the UI
/// for the current distribution target (`cn` vs `global`).
class DistributionPolicy {
  const DistributionPolicy({required this.cnRestricted});

  static const cn = DistributionPolicy(cnRestricted: true);
  static const global = DistributionPolicy(cnRestricted: false);

  final bool cnRestricted;

  bool get allowSubscriptions => !cnRestricted;
  bool get allowCustomProviderEndpoint => !cnRestricted;
  bool get allowForeignVoicePresets => !cnRestricted;
  bool get allowForeignMediaPresets => !cnRestricted;
  bool get allowForeignAgentPresets => !cnRestricted;

  List<ModelProviderPreset> get providerPresets => cnProviderPresets;

  bool allowsVoicePreset(String id) => !cnRestricted || id != 'openai';

  bool allowsMediaProvider(String provider) =>
      !cnRestricted || !const {'openai', 'gemini'}.contains(provider.toLowerCase());

  bool allowsAgentChannelPreset(String id) =>
      !cnRestricted || const {'deepseek', 'kimi', 'zhipu', 'minimax'}.contains(id);

  bool allowsAgentProviderId(String id) =>
      !cnRestricted ||
      const {
        'deepseek',
        'kimi-coding',
        'moonshotai',
        'moonshotai-cn',
        'zai',
        'zai-coding-cn',
        'minimax',
        'minimax-cn',
      }.contains(id);

  ModelProviderPreset? providerPresetForBaseUrl(String baseUrl) {
    final normalized = _normalizeEndpoint(baseUrl);
    if (normalized.isEmpty) return null;
    for (final preset in cnProviderPresets) {
      if (_normalizeEndpoint(preset.baseUrl) == normalized ||
          _normalizeEndpoint(preset.anthropicBaseUrl) == normalized) {
        return preset;
      }
    }
    return null;
  }

  static String _normalizeEndpoint(String value) =>
      value.trim().toLowerCase().replaceFirst(RegExp(r'/+$'), '');
}

const _definedDistribution = String.fromEnvironment('WEBCROSS_DISTRIBUTION');

/// Defaults to [DistributionPolicy.global] when running upstream tests without
/// WebCross overrides or `WEBCROSS_DISTRIBUTION` defines; Pocket overrides it
/// from [webCrossAppConfigProvider].
final distributionPolicyProvider = Provider<DistributionPolicy>((ref) => switch (_definedDistribution) {
  'cn' => DistributionPolicy.cn,
  'global' => DistributionPolicy.global,
  _ => DistributionPolicy.global,
});
