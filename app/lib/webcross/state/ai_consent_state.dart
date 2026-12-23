import 'dart:convert';

import 'package:dsh_client/dsh_client.dart' show ModelCatalog, ModelSelection, ProviderGroup;
import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:shared_preferences/shared_preferences.dart';

import '../../companion/companion_voice_source.dart'
    show CompanionVoiceSettings, CompanionVoiceSource, companionVoicePreset;
import '../../state/chat_state.dart' show chatProvider;
import '../../state/read_list_identity.dart' show readListLiveConnectionProvider;
import '../../state/models_state.dart'
    show currentModelCatalogProvider, modelCatalogProvider, pendingModelProvider;
import '../../state/providers_state.dart' show CustomProvider, ProvidersSnapshot, customProvidersProvider;
import 'distribution_policy.dart' show DistributionPolicy, ModelProviderPreset;

/// Enabled in WebCross Pocket builds so upstream DSH Go tests keep their
/// existing behavior without unexpected consent dialogs.
final aiDataConsentRequiredProvider = Provider<bool>((ref) => false);

enum AiDataUseKind { chat, voice }

@immutable
class AiProviderIdentity {
  const AiProviderIdentity({
    required this.id,
    required this.name,
    this.endpoint,
    required this.kind,
  });

  static const unknownChatId = 'llm:configured';

  const AiProviderIdentity.unknownChat()
    : id = unknownChatId,
      name = '',
      endpoint = null,
      kind = AiDataUseKind.chat;

  final String id;
  final String name;
  final String? endpoint;
  final AiDataUseKind kind;

  bool get isConcrete => id != unknownChatId;

  String displayLabel(String fallbackName) {
    if (!isConcrete) return fallbackName;
    final host = endpoint?.trim();
    if (host != null && host.isNotEmpty && host.toLowerCase() != name.toLowerCase()) {
      return '$name ($host)';
    }
    return name;
  }

  @override
  bool operator ==(Object other) =>
      other is AiProviderIdentity &&
      other.id == id &&
      other.name == name &&
      other.endpoint == endpoint &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(id, name, endpoint, kind);
}

@immutable
class AiDataConsentState {
  const AiDataConsentState({
    this.loaded = false,
    this.consented = false,
    this.approvedProviders = const {},
  });

  final bool loaded;
  final bool consented;
  final Map<String, String> approvedProviders;

  /// First-time sends require global consent; once granted, switching to a new
  /// concrete provider prompts again while an unresolved provider is allowed
  /// until its identity becomes known.
  bool needsConsent(AiProviderIdentity provider) {
    if (!consented) return true;
    if (!provider.isConcrete) return false;
    return !approvedProviders.containsKey(provider.id);
  }

  AiDataConsentState copyWith({
    bool? loaded,
    bool? consented,
    Map<String, String>? approvedProviders,
  }) => AiDataConsentState(
    loaded: loaded ?? this.loaded,
    consented: consented ?? this.consented,
    approvedProviders: approvedProviders ?? this.approvedProviders,
  );
}

final webCrossAiConsentProvider = NotifierProvider<AiDataConsentController, AiDataConsentState>(
  AiDataConsentController.new,
);

class AiDataConsentController extends Notifier<AiDataConsentState> {
  static const storageKey = 'webcross.ai_consent.v1';

  late Future<void> _ready;

  @override
  AiDataConsentState build() {
    _ready = _restore();
    return const AiDataConsentState();
  }

  Future<void> _restore() async {
    var consented = false;
    final providers = <String, String>{};
    try {
      final storage = await SharedPreferences.getInstance();
      final raw = storage.getString(storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, Object?> && decoded['consented'] == true) {
          consented = true;
          final saved = decoded['providers'];
          if (saved is Map<String, Object?>) {
            for (final entry in saved.entries) {
              final value = entry.value;
              if (entry.key.isNotEmpty && value is String && value.isNotEmpty) {
                providers[entry.key] = value;
              }
            }
          }
        }
      }
    } on Object {
      consented = false;
      providers.clear();
    }
    if (!ref.mounted) return;
    state = AiDataConsentState(
      loaded: true,
      consented: consented,
      approvedProviders: Map.unmodifiable(providers),
    );
  }

  Future<AiDataConsentState> ensureLoaded() async {
    await _ready;
    return state;
  }

  Future<void> grant(AiProviderIdentity? provider, {required String fallbackLabel}) async {
    await _ready;
    if (!ref.mounted) return;
    final providers = <String, String>{...state.approvedProviders};
    if (provider != null && provider.isConcrete) {
      providers[provider.id] = provider.displayLabel(fallbackLabel);
    }
    state = state.copyWith(
      loaded: true,
      consented: true,
      approvedProviders: Map.unmodifiable(providers),
    );
    try {
      final storage = await SharedPreferences.getInstance();
      await storage.setString(
        storageKey,
        jsonEncode({'consented': true, 'providers': providers}),
      );
    } on Object {
      // Keep the in-memory approval for this session even if persistence fails.
    }
  }

  Future<void> revokeAll() async {
    await _ready;
    if (!ref.mounted) return;
    state = const AiDataConsentState(loaded: true, consented: false, approvedProviders: {});
    try {
      final storage = await SharedPreferences.getInstance();
      await storage.remove(storageKey);
    } on Object {
      // Revocation already applies in memory.
    }
  }
}

typedef _KnownProvider = ({String id, String name, String host});

const _knownChatProviders = <String, _KnownProvider>{
  'deepseek': (id: 'deepseek', name: 'DeepSeek', host: 'api.deepseek.com'),
  'deepseek-official': (id: 'deepseek', name: 'DeepSeek', host: 'api.deepseek.com'),
  'deepseek-account': (id: 'deepseek', name: 'DeepSeek', host: 'api.deepseek.com'),
  'openai': (id: 'openai', name: 'OpenAI', host: 'api.openai.com'),
  'openai-codex': (id: 'openai', name: 'OpenAI', host: 'api.openai.com'),
  'chatgpt-official': (id: 'openai', name: 'OpenAI', host: 'api.openai.com'),
  'anthropic': (id: 'anthropic', name: 'Anthropic', host: 'api.anthropic.com'),
  'google': (id: 'google', name: 'Google Gemini', host: 'generativelanguage.googleapis.com'),
  'gemini': (id: 'google', name: 'Google Gemini', host: 'generativelanguage.googleapis.com'),
  'zhipu': (id: 'zhipu', name: '智谱 GLM', host: 'open.bigmodel.cn'),
  'zai': (id: 'zhipu', name: '智谱 GLM', host: 'open.bigmodel.cn'),
  'zai-coding-cn': (id: 'zhipu', name: '智谱 GLM', host: 'open.bigmodel.cn'),
  'kimi': (id: 'kimi', name: 'Kimi', host: 'api.moonshot.cn'),
  'kimi-coding': (id: 'kimi', name: 'Kimi', host: 'api.moonshot.cn'),
  'moonshotai': (id: 'kimi', name: 'Kimi', host: 'api.moonshot.cn'),
  'moonshotai-cn': (id: 'kimi', name: 'Kimi', host: 'api.moonshot.cn'),
  'minimax': (id: 'minimax', name: 'MiniMax', host: 'api.minimaxi.com'),
  'minimax-cn': (id: 'minimax', name: 'MiniMax', host: 'api.minimaxi.com'),
};

/// Returns only the host portion so paths, queries, and credentials never leak.
String? extractHost(String? rawUrl) {
  final trimmed = rawUrl?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  final host = uri?.host.trim();
  if (host == null || host.isEmpty) return null;
  return host;
}

ModelProviderPreset? _presetForRoute(String? routeId, CustomProvider? custom) {
  if (custom != null && custom.baseUrl.isNotEmpty) {
    final byUrl = DistributionPolicy.cn.providerPresetForBaseUrl(custom.baseUrl);
    if (byUrl != null) return byUrl;
  }
  final normalized = routeId?.trim().toLowerCase();
  if (normalized == null || normalized.isEmpty) return null;
  for (final preset in DistributionPolicy.cn.providerPresets) {
    if (preset.id == normalized || preset.piProvider == normalized) return preset;
  }
  return null;
}

AiProviderIdentity resolveChatAiProvider({
  ModelSelection? selection,
  ModelCatalog? catalog,
  ProvidersSnapshot? providers,
}) {
  var routeId = selection?.provider ?? catalog?.defaultSelection?.provider;
  if ((routeId == null || routeId.trim().isEmpty) && providers != null && providers.providers.length == 1) {
    routeId = providers.providers.single.id;
  }
  final trimmedRoute = routeId?.trim();
  final custom = trimmedRoute == null || trimmedRoute.isEmpty
      ? null
      : providers?.providers.where((p) => p.id == trimmedRoute).firstOrNull;
  if ((trimmedRoute == null || trimmedRoute.isEmpty) && custom == null) {
    return const AiProviderIdentity.unknownChat();
  }
  final ProviderGroup? group = trimmedRoute == null
      ? null
      : catalog?.groups.where((g) => g.id == trimmedRoute).firstOrNull;
  final preset = _presetForRoute(trimmedRoute, custom);
  final known = trimmedRoute == null ? null : _knownChatProviders[trimmedRoute.toLowerCase()];

  final host = extractHost(custom?.baseUrl) ?? extractHost(preset?.baseUrl) ?? known?.host;
  final customName = custom?.displayName.trim();
  final groupName = group?.name.trim();
  final name = preset?.name ??
      (customName != null && customName.isNotEmpty ? customName : null) ??
      (groupName != null && groupName.isNotEmpty ? groupName : null) ??
      known?.name ??
      trimmedRoute!;
  final canonicalId = (preset?.id ?? known?.id ?? host ?? trimmedRoute!).trim().toLowerCase();
  return AiProviderIdentity(
    id: 'llm:$canonicalId',
    name: name,
    endpoint: host,
    kind: AiDataUseKind.chat,
  );
}

typedef ProviderReader = T Function<T>(ProviderListenable<T> provider);

AiProviderIdentity resolveActiveChatAiProvider(ProviderReader read, {String? sessionId}) {
  final selection = sessionId != null ? read(chatProvider(sessionId)).model : read(pendingModelProvider);
  final catalog = read(currentModelCatalogProvider) ?? read(modelCatalogProvider).value;
  final providers = read(customProvidersProvider).value;
  return resolveChatAiProvider(selection: selection, catalog: catalog, providers: providers);
}

/// Loads catalog/provider metadata lazily when `autoDispose` providers haven't
/// been watched yet, so the consent dialog shows the real endpoint and keeps a
/// stable `canonicalId` across sessions.
Future<AiProviderIdentity> loadActiveChatAiProvider(
  ProviderReader read, {
  String? sessionId,
  ModelSelection? selectionOverride,
}) async {
  final selection =
      selectionOverride ?? (sessionId != null ? read(chatProvider(sessionId)).model : read(pendingModelProvider));
  var catalog = read(currentModelCatalogProvider) ?? read(modelCatalogProvider).value;
  var providers = read(customProvidersProvider).value;
  final initial = resolveChatAiProvider(selection: selection, catalog: catalog, providers: providers);
  if (initial.isConcrete && initial.endpoint != null) return initial;
  if (read(readListLiveConnectionProvider) == null) return initial;
  if (catalog == null) {
    try {
      catalog = await read(modelCatalogProvider.future).timeout(const Duration(seconds: 2));
    } on Object {
      catalog = null;
    }
  }
  if (providers == null) {
    try {
      providers = await read(customProvidersProvider.future).timeout(const Duration(seconds: 2));
    } on Object {
      providers = null;
    }
  }
  return resolveChatAiProvider(selection: selection, catalog: catalog, providers: providers);
}

/// Returns `null` for on-device system TTS, which does not share data with a
/// third-party AI service.
AiProviderIdentity? resolveVoiceAiProvider(CompanionVoiceSettings settings) => switch (settings.source) {
  CompanionVoiceSource.system => null,
  CompanionVoiceSource.deepseek => const AiProviderIdentity(
    id: 'tts:deepseek',
    name: 'DeepSeek',
    endpoint: 'api.deepseek.com',
    kind: AiDataUseKind.voice,
  ),
  CompanionVoiceSource.preset => () {
    final preset = companionVoicePreset(settings.preset);
    return AiProviderIdentity(
      id: 'tts:preset:${preset.id}',
      name: preset.name,
      endpoint: preset.site,
      kind: AiDataUseKind.voice,
    );
  }(),
  CompanionVoiceSource.openai => () {
    final host = extractHost(settings.openaiBase) ?? 'api.openai.com';
    return AiProviderIdentity(
      id: 'tts:openai:${host.toLowerCase()}',
      name: 'OpenAI',
      endpoint: host,
      kind: AiDataUseKind.voice,
    );
  }(),
  CompanionVoiceSource.custom => () {
    final host = extractHost(settings.customUrl);
    return AiProviderIdentity(
      id: 'tts:custom:${(host ?? 'custom').toLowerCase()}',
      name: host ?? 'Custom Speech API',
      endpoint: host,
      kind: AiDataUseKind.voice,
    );
  }(),
};
