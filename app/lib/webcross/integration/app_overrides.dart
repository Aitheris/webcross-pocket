import 'package:dsh_client/dsh_client.dart' show LocalizedText, MarketIndex;
import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import '../../companion/companion_voice_source.dart';
import '../../speech/speech_settings.dart';
import '../../links/link_router.dart';
import '../../links/page_link_registry.dart';
import '../../performance/performance_state.dart';
import '../../runtime/runtime_state.dart' show localRuntimeProvider;
import '../../state/agent_backend_state.dart' show agentBackendsProvider;
import '../../state/appearance_state.dart' show defaultThemePaletteProvider;
import '../../state/ask_ai.dart' show guideTargetResolverProvider;
import '../../state/connection_state.dart'
    show activeConnectionProvider, hostNameProvider, webRtcHostLinkFactoryProvider;
import '../state/distribution_policy.dart' show DistributionPolicy, distributionPolicyProvider;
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
import '../config/app_config.dart';
import '../ui/account/pairing_page.dart';
import '../ui/automation_templates.dart';
import '../ui/tasks/task_file_page.dart';
import '../state/account_state.dart';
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

List<Override> webCrossAppOverrides() => [
  linkRouterProvider.overrideWith((ref) {
    final router = LinkRouter(ref.watch(appLinksProvider).links);
    ref.onDispose(router.dispose);
    final origin = ref.watch(webCrossAppConfigProvider)?.accountOrigin;
    if (origin != null) {
      router.registerLinkHandler('${origin.host}/pocket/pair', (uri) async {
        final context = router.context;
        if (context == null || uri.scheme != origin.scheme || uri.origin != origin.origin) return false;
        await openPairingLink(context, uri);
        return true;
      });
    }
    return router;
  }),
  defaultThemePaletteProvider.overrideWithValue(webCrossDefaultPalette),
  distributionPolicyProvider.overrideWith((ref) {
    final distribution = ref.watch(webCrossAppConfigProvider)?.distribution ?? WebCrossDistribution.cn;
    return distribution == WebCrossDistribution.global ? DistributionPolicy.global : DistributionPolicy.cn;
  }),
  agentBackendsProvider.overrideWith((ref) async => null),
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
      webCrossAccountProvider.select((state) => state.computers.where((item) => item.id == host.id).firstOrNull),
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
