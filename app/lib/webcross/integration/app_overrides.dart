import 'dart:async';

import 'package:dsh_client/dsh_client.dart' show AgentBackendsApi, HiveWatch, LocalizedText, MarketIndex;
import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import '../../companion/companion_voice_source.dart';
import '../../speech/speech_settings.dart';
import '../../links/page_link_registry.dart';
import '../../performance/performance_state.dart';
import '../../runtime/runtime_state.dart' show localRuntimeProvider;
import '../../state/agent_backend_state.dart' show agentBackendsProvider;
import '../../state/appearance_state.dart' show defaultThemePaletteProvider;
import '../../state/ask_ai.dart' show guideTargetResolverProvider;
import '../../state/connection_state.dart'
    show activeConnectionProvider, hostNameProvider, webRtcHostLinkFactoryProvider;
import '../state/distribution_policy.dart' show DistributionPolicy, distributionPolicyProvider;
import '../../l10n/l10n.dart';
import '../../state/hive_state.dart';
import '../../state/models_state.dart' show modelCatalogProvider;
import '../../state/hosts_state.dart' show HostRef, HostKind, activeHostProvider;
import '../../ui/chat/widgets/attachments.dart' show sessionAttachmentOpenerProvider;
import '../../state/mention_state.dart' show workflowMentionLookupProvider;
import '../../state/plugins_state.dart'
    show MarketCatalog, marketCatalogProvider, officialIndexUrl, officialMarketProvider;
import '../../state/ui_mode_state.dart';
import '../../state/market_stats.dart';
import '../../state/workshop_dependencies.dart' show workshopOriginProvider;
import '../../ui/features/schedules_page.dart' show scheduleTemplatesProvider;
import '../../ui/replay/conversation_out.dart' show conversationLinkMakerProvider;
import '../../state/android_features.dart' show operatingSystemProvider;
import '../../state/update_state.dart' show managedUpdatesProvider, updateSourcesProvider;
import '../../update/update_config.dart' show UpdateSources;
import '../update/update_client.dart';
import '../config/app_config.dart';
import '../ui/automation_templates.dart';
import '../ui/tasks/task_file_page.dart';
import '../state/account_state.dart';
import '../state/ai_consent_state.dart' show aiDataConsentRequiredProvider;
import '../state/desktop_controller.dart';
import '../../usage/usage_stats.dart';
import '../usage/usage_controller.dart';
import '../session/host_link.dart';
import '../session/workflow_mentions.dart';
import '../theme/palette.dart';
import '../ui/browser/browser_search_page.dart';
import 'guide.dart';
import 'unavailable_local_runtime.dart';

var _webCrossLicensesRegistered = false;

void registerWebCrossLicenses() {
  if (_webCrossLicensesRegistered) return;
  _webCrossLicensesRegistered = true;
  LicenseRegistry.addLicense(() async* {
    final licenseText = await rootBundle.loadString('assets/webcross/LICENSE');
    yield LicenseEntryWithLineBreaks(
      const <String>['WebCross (based on DSH Go)'],
      'WebCross — modified derivative of DSH Go (https://github.com/ccch1mneyyy/dsh-go).\n'
      'Copyright (C) 2026 ccch1mneyyy (DSH Go) and WebCross contributors.\n\n'
      'This program is free software: you can redistribute it and/or modify it under the terms '
      'of the GNU Affero General Public License as published by the Free Software Foundation, '
      'either version 3 of the License, or (at your option) any later version.\n\n'
      'This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; '
      'without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.\n\n'
      'Corresponding Source: ${WebCrossAppConfig.repositoryUrl}\n\n'
      '$licenseText',
    );
  });
}

void registerWebCrossPageLinks() {
  registerWebCrossLicenses();
  registerPageLink('web-search', () => const WebCrossBrowserSearchPage());
}

// HiveWatch may report support before the desktop publishes its first snapshot.
final _hiveDeadline = FutureProvider.autoDispose.family<void, HiveWatch>((ref, watch) {
  final deadline = Completer<void>();
  final timer = Timer(const Duration(seconds: 20), deadline.complete);
  ref.onDispose(timer.cancel);
  return deadline.future;
});

List<Override> webCrossAppOverrides() => [
  managedUpdatesProvider.overrideWith(
    (ref) => PocketUpdateClient(ref.watch(webCrossAppConfigProvider), ref.watch(operatingSystemProvider)),
  ),
  updateSourcesProvider.overrideWithValue(const UpdateSources(useGithubApi: false, mirrors: [])),
  defaultThemePaletteProvider.overrideWithValue(webCrossDefaultPalette),
  aiDataConsentRequiredProvider.overrideWithValue(true),
  distributionPolicyProvider.overrideWith((ref) {
    final distribution = ref.watch(webCrossAppConfigProvider)?.distribution ?? WebCrossDistribution.cn;
    return distribution == WebCrossDistribution.global ? DistributionPolicy.global : DistributionPolicy.cn;
  }),
  agentBackendsProvider.overrideWith((ref) async => null),
  hiveDshHintProvider.overrideWith((ref) {
    final catalog = ref.watch(modelCatalogProvider);
    if (catalog.isLoading) return appL10n.remoteConnecting;
    if (catalog.hasError) return appL10n.webCrossRequestFailed;
    return catalog.value?.models.isNotEmpty == true ? null : appL10n.webCrossHiveNoModel;
  }),
  hiveNoticeProvider.overrideWith((ref) {
    final connection = ref.watch(activeConnectionProvider);
    final client = connection.value?.client;
    if (connection.isLoading) return (message: appL10n.remoteConnecting, retry: null);
    if (client == null) {
      final selected = ref.watch(webCrossAccountProvider.select((state) => state.selected));
      if (selected == null) return (message: appL10n.webCrossLinkUnavailable, retry: null);
      final desktop = desktopControllerProvider(selected);
      final status = ref.watch(desktop.select((state) => state.status));
      if (status == LinkStatus.online) return (message: appL10n.webCrossAssistantUnavailable, retry: null);
      if (status == LinkStatus.connecting || status == LinkStatus.retrying) {
        return (message: appL10n.remoteConnecting, retry: null);
      }
      return (message: appL10n.webCrossLinkUnavailable, retry: () => ref.read(desktop.notifier).connect());
    }
    if (!client.canReachAgentBackends) return (message: appL10n.webCrossSettingsUnavailable, retry: null);
    final view = ref.watch(hiveViewProvider(client));
    if (!view.hasError) {
      if (view.value?.id.isNotEmpty == true) return (message: appL10n.webCrossHiveEmpty, retry: null);
      final watch = ref.watch(hiveWatchProvider(client));
      if (ref.watch(_hiveDeadline(watch)).isLoading) return (message: appL10n.webCrossHiveLoading, retry: null);
    }
    return (message: appL10n.webCrossHiveFailed, retry: () => ref.invalidate(hiveWatchProvider(client)));
  }),
  performanceDefaultsProvider.overrideWith(
    (ref) => PerformanceDefaults.resolve(
      ref.watch(performanceProvider),
      ref.watch(performancePrefsProvider),
      petEnabled: false,
    ),
  ),
  guideTargetResolverProvider.overrideWithValue(resolveWebCrossGuideTarget),
  speechVoiceSettingsProvider.overrideWith(_PocketSpeechVoiceController.new),
  uiModeProvider.overrideWith(_NativeUiModeController.new),
  localRuntimeProvider.overrideWith(UnavailableLocalRuntime.new),
  usageStatsProvider.overrideWith(PocketUsageController.new),
  marketEngagementProvider.overrideWith(PocketMarketController.new),
  marketStatsProvider.overrideWith((ref) async => MarketStatsSnapshot.empty),
  officialMarketProvider.overrideWith(
    (ref) async => MarketCatalog(MarketIndex(url: Uri.parse(officialIndexUrl), title: LocalizedText.plain(''))),
  ),
  marketCatalogProvider.overrideWith(
    (ref) async => MarketCatalog(MarketIndex(url: Uri.parse(officialIndexUrl), title: LocalizedText.plain(''))),
  ),
  workshopOriginProvider.overrideWithValue(null),
  conversationLinkMakerProvider.overrideWithValue(null),
  scheduleTemplatesProvider.overrideWithValue(const AutomationTemplates()),
  hostNameProvider(HostRef.local).overrideWithValue(null),
  webRtcHostLinkFactoryProvider.overrideWithValue(webCrossHostLink),
  sessionAttachmentOpenerProvider.overrideWith((ref) {
    final host = ref.watch(activeHostProvider);
    if (host.kind != HostKind.webrtc) return null;
    final computer = ref.watch(
      webCrossAccountProvider.select((state) => state.selected?.id == host.id ? state.selected : null),
    );
    if (computer == null || !ref.watch(desktopControllerProvider(computer).select((state) => state.relayed))) {
      return null;
    }
    return (context, sessionId, id, name) => openSessionAttachment(context, computer, sessionId, id, name);
  }),
  workflowMentionLookupProvider.overrideWith((ref) {
    return () => listWebCrossWorkflowMentions(ref.read(activeConnectionProvider).value?.client);
  }),
];

class _PocketSpeechVoiceController extends SpeechVoiceSettingsController {
  @override
  CompanionVoiceSettings get defaults => const CompanionVoiceSettings(source: CompanionVoiceSource.system);
}

// Pocket 固定原生首页，忽略旧网页偏好。
class _NativeUiModeController extends UiModeController {
  @override
  UiModeState build() => const UiModeState(loaded: true);

  @override
  Future<void> set(UiMode mode) async {}
}
