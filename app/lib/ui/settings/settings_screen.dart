import '../engine_settings/schema_form.dart';
import '../../state/engine_settings_state.dart' show SchemaMeta;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../desktop/platform.dart';
import '../../desktop/ui/desktop_bits.dart';
import '../../desktop/ui/desktop_layout_state.dart' show desktopFirstRunDoneProvider;
import '../../desktop/window.dart';
import '../../l10n/l10n.dart';
import '../../runtime/runtime_state.dart';
// import '../../state/agent_backend_state.dart';
import '../../state/android_features.dart';
import '../../state/ask_ai.dart' show askAiAvailableProvider;
import '../../state/connection_state.dart';
import '../../state/features_state.dart';
import '../../state/hosts_state.dart';
/* import '../../state/phone_state.dart'; */
import '../../state/plugins_state.dart';
import '../../state/quick_panel_state.dart';
import '../../state/sessions_state.dart';
import '../../state/settings_state.dart';
import '../../ui_config/ui_config.dart' show UiHideItem, uiHiddenProvider;
import '../../state/slim_mode_state.dart';
import '../../state/system_actions_state.dart';
import '../../state/ui_mode_state.dart';
import '../../state/update_state.dart';
import '../../webcross/integration/entrypoints.dart' show WebCrossSettingsEntry;
import '../common/ask_ai.dart';
import '../common/overview_card.dart';
import '../common/search_capsule.dart';
import '../common/status_chip.dart';
// import '../engine/engine_screen.dart';
// import '../engine/engine_status.dart';
import '../engine_settings/engine_settings_hub.dart';
import '../engine_settings/field_sheets.dart' show showNumberSheet;
import '../engine_settings/schema_fields.dart' show FieldUnit;
/* Pocket routes web search to the WebCross browser guide and has no searchProvider setting.
import '../engine_settings/web_search_page.dart';
*/
import 'media_settings_page.dart';
import '../features/all_features_page.dart';
import '../features/feature_catalog.dart' show communityPage;
import '../features/feature_format.dart' show permissionName;
import '../features/permission_page.dart';
import '../pets/pet_settings_page.dart';
/* import '../phone/phone_control_screen.dart'; */
import '../phone/system_actions_page.dart';
import '../plugins/native/native_settings_items.dart';
import '../plugins/plugins_screen.dart';
import '../plugins/seats/plugin_settings_tiles.dart';
import '../plugins/seats/seat_probe.dart';
import '../providers/providers_page.dart';
// import '../remote/agents_page.dart';
import '../remote/host_status.dart';
import '../remote/remote_screen.dart';
import '../shell/brand_mark.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'appearance/appearance_page.dart';
import 'background_guide_page.dart';
import 'chat_text_size_tile.dart';
// import 'diagnostics_page.dart';
import 'index/settings_pages.dart' show openSpot;
import 'interface_page.dart';
import 'language_tile.dart';
import 'linux_environment_page.dart';
import 'notification_settings.dart';
import 'performance_page.dart';
import 'personalization_page.dart';
import 'privacy_page.dart';
import 'index/spot_anchor.dart' show SpotFocus;
import 'search/settings_search_page.dart';
import 'settings_widgets.dart';
import 'system_access_page.dart';
import 'voice_settings_page.dart';

/// One hue per group on the hub: rows of a group share it.
abstract final class SettingsHues {
  static const ai = 0;
  static const abilities = 4;
  static const appearance = 1;
  static const general = 5;
  static const hosts = 6;
  static const help = 7;
}

/// Settings hub: search, the remote host overview card, then
/// six groups by what people come to do — AI, 能力, 外观, 通用, 主机, 帮助与
/// 关于. Every row that opens a page says
/// where it stands; nothing here loosens a safeguard or deletes anything:
/// those live on their own pages.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key, this.initialSection});

  /// Optional settings section id (`ai`, `abilities`, `appearance`, `general`,
  /// `hosts`, `help`, `plugins`) to scroll into view via [SpotFocus] on open.
  final String? initialSection;

  static String? _sectionSpotId(String? section) => switch (section) {
    'ai' => SettingsIndex.entry(SettingsPageId.models).id,
    'abilities' => SettingsIndex.entry(SettingsPageId.webSearch).id,
    'appearance' => SettingsIndex.entry(SettingsPageId.appearance).id,
    'general' => SettingsIndex.entry(SettingsPageId.interface).id,
    'hosts' => SettingsIndex.entry(SettingsPageId.remote).id,
    'help' => SettingsIndex.entry(SettingsPageId.diagnostics).id,
    'plugins' => SettingsIndex.entry(SettingsPageId.plugins).id,
    _ => null,
  };

  void _push(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final settings = ref.watch(settingsProvider);
    final desktop = isDesktop;
    /* Pocket hides the local engine status.
    final runtime = desktop ? null : ref.watch(localRuntimeProvider);
    final engine = runtime == null ? null : EngineStatusView.of(runtime);
    */
    final colors = DshColors.of(context);
    final notifier = ref.read(settingsProvider.notifier);
    final android = !desktop && ref.watch(androidSystemFeaturesProvider);
    final os = ref.watch(operatingSystemProvider);
    final uiMode = ref.watch(uiModeProvider.select((s) => s.mode));
    final slim = ref.watch(slimModeProvider);
    final host = ref.watch(activeHostProvider);
    Widget? text(String? value, {Color? color}) =>
        value == null ? null : Text(value, style: color == null ? null : TextStyle(color: color));

    // AI.
    final permission = _permissionValue(ref);
    final prefs = canEditReplyPrefs(ref)
        ? (replyPrefsSummary(ref) == null ? l10n.commonNotSet : l10n.hubValueSet)
        : null;
    // 能力.
    /* Pocket does not monitor local phone automation.
    final ios = !desktop && os == 'ios';
    final phone = android ? ref.watch(phoneProvider) : null;
    final phoneValue = phone == null || !phone.loaded || !phone.status.ready
        ? null
        : !phone.status.enabled
        ? l10n.hubValueOff
        : (ios ? phone.status.bridgeListening : phone.status.a11y.ok)
        ? l10n.pluginsTurnedOn
        : l10n.hubValueOneStep;
    */
    final plugins = ref.watch(installedPluginsProvider.select((s) => s.value?.where((b) => b.installed).length));
    /* Pocket routes web search to the WebCross browser guide and has no searchProvider setting.
    // Read only once the host's settings are at hand: the hub asks for nothing.
    final search = ref.exists(engineSettingsProvider) ? ref.watch(engineSettingsProvider).value : null;
    final searchProvider = search?.valueOf(const FieldRef(WebSearchSettingsPage.webNs, ['searchProvider']));
    final searchLabel = switch (searchProvider) {
      'deepseek-search-api' => l10n.engineSearchNewApiBadge,
      'deepseek-official' => l10n.commonDefault,
      final String id => id,
      _ => search == null ? null : l10n.commonDefault,
    };
    */
    // 通用. HarmonyOS has no battery exemption to report.
    final exempt = android ? ref.watch(batteryExemptProvider).value : null;
    // 主机.
    final ssh = ref.watch(hostsProvider.select((s) => s.ssh.length));
    final hostName = host.isLocal
        ? (desktop ? l10n.desktopThisComputer : l10n.commonThisPhone)
        : ref.watch(hostNameProvider(host)) ?? l10n.commonRemoteHost;
    // 帮助与关于.
    final update = ref.watch(appUpdateProvider);
    final version = update.current.name;

    final page = AppPage.list(
      title: l10n.commonSettings,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, desktop ? 4 : 0, 16, desktop ? 20 : 16),
          child: desktop
              ? _DesktopSettingsSearch(
                  key: const ValueKey('settings-search'),
                  hint: l10n.searchSettingsHint,
                  onTap: () => Navigator.of(context).push(SettingsSearchPage.route()),
                )
              : SearchCapsuleButton(
                  key: const ValueKey('settings-search'),
                  hint: l10n.searchSettingsHint,
                  onTap: () => Navigator.of(context).push(SettingsSearchPage.route()),
                ),
        ),
        if (!host.isLocal) const SettingsOverview(),
        const WebCrossSettingsEntry(),
        /* Pocket hides the DSH Go release keepsake.
        if (slim.shows(SlimFeature.whaleIsland)) const WhaleIslandSettingsBanner(),
        */
        SettingsSection(
          title: l10n.hubGroupAi,
          children: [
            SettingsTile(
              icon: AppIcons.providers,
              tint: SettingsHues.ai,
              spot: SettingsIndex.entry(SettingsPageId.models),
              onTap: () => _push(context, const ProvidersPage()),
            ),
            /* Pocket 隐藏外部 Agent 入口。
            // Which agent chats run on, and everything about the others.
            SettingsTile(
              icon: AppIcons.engine,
              tint: SettingsHues.ai,
              spot: Spots.agents,
              value: text(switch (ref.watch(activeAgentBackendProvider)) {
                null => l10n.agentBackendDsh,
                final id =>
                  ref.watch(agentBackendsProvider).value?.backends.where((b) => b.id == id).firstOrNull?.label,
              }),
              onTap: () => _push(context, const AgentsPage()),
            ),
            */
            SettingsTile(
              icon: AppIcons.permissions,
              tint: SettingsHues.ai,
              spot: SettingsIndex.entry(SettingsPageId.permission),
              value: text(permission?.$1, color: permission?.$2 == true ? colors.warning : null),
              onTap: () => _push(context, PermissionPage(sessionId: ref.read(currentSessionProvider))),
            ),
            SettingsTile(
              icon: AppIcons.profile,
              tint: SettingsHues.ai,
              spot: SettingsIndex.entry(SettingsPageId.personalization),
              value: text(prefs),
              onTap: () => _push(context, const PersonalizationPage()),
            ),
            ...nativeSettingsItems(context, ref, groups: const ['ai'], tint: SettingsHues.ai),
          ],
        ),
        SettingsSection(
          title: l10n.hubGroupCapabilities,
          children: [
            if (!desktop && !ref.watch(quickPanelProvider.select((p) => p.showFeaturesButton)))
              SettingsTile(
                key: const ValueKey('settings-all-features'),
                icon: AppIcons.allFeatures,
                tint: SettingsHues.abilities,
                spot: SettingsIndex.entry(SettingsPageId.allFeatures),
                onTap: () => _push(context, const AllFeaturesPage()),
              ),
            /* Pocket hides local phone controls.
            if (!desktop)
              if (android)
                SettingsTile(
                  icon: AppIcons.phoneControl,
                  tint: SettingsHues.abilities,
                  spot: SettingsIndex.entry(SettingsPageId.phone),
                  value: text(phoneValue, color: phoneValue == l10n.hubValueOneStep ? colors.warning : null),
                  onTap: () => _push(context, const PhoneControlScreen()),
                )
            */
            if (!desktop && os == 'ohos')
                SettingsTile(
                  icon: AppIcons.phoneControl,
                  tint: SettingsHues.abilities,
                  spot: SettingsIndex.entry(SettingsPageId.systemActions),
                  value: text(
                    ref.watch(systemActionsProvider.select((s) => s.enabled)) ? l10n.pluginsTurnedOn : l10n.hubValueOff,
                  ),
                  onTap: () => _push(context, const SystemActionsPage()),
                ),
            if (!desktop) ...nativeSettingsItems(context, ref, groups: const ['phone'], tint: SettingsHues.abilities),
            SettingsTile(
              icon: AppIcons.webSearch,
              tint: SettingsHues.abilities,
              spot: SettingsIndex.entry(SettingsPageId.webSearch),
              onTap: () => openSpot(context, SettingsIndex.entry(SettingsPageId.webSearch)),
            ),
            SettingsTile(
              icon: AppIcons.generateMedia,
              tint: SettingsHues.abilities,
              spot: SettingsIndex.entry(SettingsPageId.media),
              onTap: () => _push(context, const MediaSettingsPage()),
            ),
            if (os == 'ohos') const LinuxEnvironmentTile(tint: SettingsHues.abilities),
            SettingsTile(
              icon: AppIcons.plugin,
              tint: SettingsHues.abilities,
              spot: SettingsIndex.entry(SettingsPageId.plugins),
              value: plugins == null || plugins == 0
                  ? null
                  : Text(
                      l10n.hubValuePlugins(plugins),
                      style: AppType.tabular(Theme.of(context).textTheme.bodyMedium!),
                    ),
              onTap: () => _push(context, const PluginsScreen()),
            ),
            // The plugins' own settings sections, when the host has any.
            ...pluginSettingsTiles(ref, tint: SettingsHues.abilities),
            ...nativeSettingsItems(
              context,
              ref,
              groups: desktop ? const ['plugins', 'phone'] : const ['plugins'],
              tint: SettingsHues.abilities,
            ),
          ],
        ),
        SettingsSection(
          title: l10n.hubSettingsAppearance,
          children: [
            const AppearanceEntryTile(tint: SettingsHues.appearance),
            const ChatTextSizeTile(tint: SettingsHues.appearance),
            if (desktop)
              SettingsSwitchTile(
                icon: AppIcons.fullscreen,
                tint: SettingsHues.appearance,
                spot: Spots.chatFollowWindow,
                subtitle: l10n.hubSettingsChatFollowWindowHint,
                value: settings.chatFollowWindow,
                onChanged: (v) => unawaited(notifier.setChatFollowWindow(v)),
              ),
            SettingsSwitchTile(
              icon: AppIcons.foldTurns,
              tint: SettingsHues.appearance,
              spot: Spots.foldTurns,
              value: settings.foldCompletedTurns,
              onChanged: (v) => unawaited(notifier.setFoldCompletedTurns(v)),
            ),
            if (settings.foldCompletedTurns) ...[
              SettingsTile(
                icon: AppIcons.tool,
                tint: SettingsHues.appearance,
                spot: Spots.liveProcessCount,
                value: Text('${settings.liveProcessCount}'),
                onTap: () => unawaited(_editLiveProcessCount(context, notifier, settings.liveProcessCount)),
              ),
              SettingsSwitchTile(
                icon: AppIcons.reply,
                tint: SettingsHues.appearance,
                spot: Spots.keepFoldedReplies,
                value: settings.keepFoldedReplies,
                onChanged: (v) => unawaited(notifier.setKeepFoldedReplies(v)),
              ),
            ] else
              SettingsSwitchTile(
                icon: AppIcons.expand,
                tint: SettingsHues.appearance,
                title: l10n.hubSettingsExpandProcessDetails,
                subtitle: l10n.hubSettingsExpandProcessDetailsHint,
                value: settings.expandProcessDetails,
                onChanged: (v) => unawaited(notifier.setExpandProcessDetails(v)),
              ),
            SettingsSwitchTile(
              icon: AppIcons.hideSecret,
              tint: SettingsHues.appearance,
              spot: Spots.hideInlineThinking,
              subtitle: ref.watch(uiHiddenProvider(UiHideItem.reasoningDetails))
                  ? l10n.hubSettingsThinkingHiddenByHost
                  : null,
              value: settings.hideInlineThinking,
              onChanged: (v) => unawaited(notifier.setHideInlineThinking(v)),
            ),
            SettingsSwitchTile(
              icon: AppIcons.scrollToTop,
              tint: SettingsHues.appearance,
              spot: Spots.jumpToReplyStart,
              value: settings.jumpToReplyStart,
              onChanged: (v) => unawaited(notifier.setJumpToReplyStart(v)),
            ),
            if (slim.shows(SlimFeature.pets)) const PetEntryTile(tint: SettingsHues.appearance),
            ...nativeSettingsItems(context, ref, groups: const ['appearance'], tint: SettingsHues.appearance),
          ],
        ),
        SettingsSection(
          title: l10n.hubGroupGeneral,
          children: [
            SettingsTile(
              icon: AppIcons.swap,
              tint: SettingsHues.general,
              spot: SettingsIndex.entry(SettingsPageId.interface),
              value: Text(slim.on ? l10n.slimInterfaceValue(uiMode.label) : uiMode.label),
              onTap: () => _push(context, const InterfacePage()),
            ),
            const LanguageSettingsTile(tint: SettingsHues.general),
            if (!desktop) const NotificationSettingsTile(tint: SettingsHues.general),
            if (!desktop) const VoiceSettingsTile(tint: SettingsHues.general),
            const PerformanceSettingsTile(tint: SettingsHues.general),
            if (desktop) ...[
              ValueListenableBuilder<bool>(
                valueListenable: DesktopWindow.instance.autoStart,
                builder: (context, autoStart, _) => SettingsSwitchTile(
                  key: const ValueKey('settings-auto-start'),
                  icon: AppIcons.autostart,
                  tint: SettingsHues.general,
                  title: l10n.desktopAutoStart,
                  subtitle: desktopHabits(l10n).autoStartHint,
                  value: autoStart,
                  onChanged: (v) => unawaited(DesktopWindow.instance.setAutoStart(v)),
                ),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: DesktopWindow.instance.closeToTray,
                builder: (context, closeToTray, _) => SettingsSwitchTile(
                  key: const ValueKey('settings-close-to-tray'),
                  icon: AppIcons.computer,
                  tint: SettingsHues.general,
                  title: desktopHabits(l10n).closing,
                  subtitle: desktopHabits(l10n).closingHint,
                  value: closeToTray,
                  onChanged: (v) => unawaited(DesktopWindow.instance.setCloseToTray(v)),
                ),
              ),
              SettingsTile(
                key: const ValueKey('settings-reopen-wizard'),
                icon: AppIcons.featured,
                tint: SettingsHues.general,
                title: l10n.desktopReopenWizard,
                subtitle: l10n.desktopReopenWizardHint,
                onTap: () {
                  unawaited(ref.read(desktopFirstRunDoneProvider.notifier).reopen());
                  Navigator.of(context).maybePop();
                },
              ),
            ],
            if (!desktop) ...[
              SettingsTile(
                icon: AppIcons.keepAlive,
                tint: SettingsHues.general,
                spot: SettingsIndex.entry(SettingsPageId.background),
                value: text(
                  exempt == null ? null : (exempt ? l10n.hubValueAllowed : l10n.hubValueNeedsSetup),
                  color: exempt == false ? colors.warning : null,
                ),
                onTap: () => _push(context, const BackgroundGuidePage()),
              ),
              SettingsTile(
                icon: AppIcons.systemAccess,
                tint: SettingsHues.general,
                spot: SettingsIndex.entry(SettingsPageId.systemAccess),
                onTap: () => _push(context, const SystemAccessPage()),
              ),
            ],
            SettingsTile(
              icon: AppIcons.privacy,
              tint: SettingsHues.general,
              spot: SettingsIndex.entry(SettingsPageId.privacy),
              onTap: () => _push(context, const PrivacyPage()),
            ),
            ...nativeSettingsItems(context, ref, groups: const ['general'], tint: SettingsHues.general),
          ],
        ),
        SettingsSection(
          title: l10n.hubGroupHosts,
          children: [
            /* Pocket 隐藏本机引擎设置入口。
            if (!desktop && engine != null)
              SettingsTile(
                icon: AppIcons.engine,
                tint: SettingsHues.hosts,
                spot: SettingsIndex.entry(SettingsPageId.engine),
                value: StatusChip(tone: engine.tone, label: engine.label),
                onTap: () => _push(context, const EngineScreen()),
              ),
            */
            SettingsTile(
              icon: AppIcons.remoteHosts,
              tint: SettingsHues.hosts,
              spot: SettingsIndex.entry(SettingsPageId.remote),
              value: ssh == 0 ? null : Text(l10n.hubValueHosts(ssh)),
              onTap: () => _push(context, const RemoteScreen()),
            ),
            SettingsTile(
              icon: AppIcons.configure,
              tint: SettingsHues.hosts,
              spot: SettingsIndex.entry(SettingsPageId.engineParams),
              value: Text(hostName),
              onTap: () => _push(context, const EngineSettingsHubPage()),
            ),
            ...nativeSettingsItems(context, ref, groups: const ['host'], tint: SettingsHues.hosts),
          ],
        ),
        SettingsSection(
          title: l10n.hubGroupHelp,
          children: [
            if (ref.watch(askAiAvailableProvider))
              SettingsTile(
                key: const ValueKey('settings-ask-ai'),
                icon: AppIcons.askAi,
                tint: SettingsHues.help,
                spot: Spots.askAi,
                value: Text(l10n.askAiTooltip),
                onTap: () => unawaited(askAi(context, AskAiTopic.overview)),
              ),
            if (slim.shows(SlimFeature.community))
              SettingsTile(
                icon: AppIcons.community,
                tint: SettingsHues.help,
                spot: Spots.community,
                onTap: () => _push(context, communityPage()),
              ),
            /* Pocket 隐藏诊断入口。
            SettingsTile(
              icon: AppIcons.diagnostics,
              tint: SettingsHues.help,
              spot: SettingsIndex.entry(SettingsPageId.diagnostics),
              onTap: () => _push(context, const DiagnosticsPage()),
            ),
            */
            SettingsTile(
              icon: AppIcons.info,
              tint: SettingsHues.help,
              spot: SettingsIndex.entry(SettingsPageId.about),
              /* Pocket 的关于入口不展示 DSH Go 发布源的更新徽标。
              value: newVersion
                  ? UpdateBadge(l10n.hubAboutNewVersion)
                  : ref.watch(easterEggProvider.select((s) => s.isStargazer))
                  ? StargazerHubPill(version: update.current.name)
                  : Text(update.current.name, style: AppType.tabular(Theme.of(context).textTheme.bodyMedium!)),
              */
              value: Text(version, style: AppType.tabular(Theme.of(context).textTheme.bodyMedium!)),
              onTap: () => openSpot(context, SettingsIndex.entry(SettingsPageId.about)),
            ),
          ],
        ),
        Padding(
          padding: EdgeInsets.only(top: desktop ? 12 : 8, bottom: desktop ? 8 : 0),
          child: Center(child: BrandMark(size: 18, color: colors.textDisabled)),
        ),
      ],
    );
    final themedPage = desktop
        ? Theme(
            data: Theme.of(
              context,
            ).copyWith(hoverColor: desktopHoverFill(context), highlightColor: desktopHoverFill(context, pressed: true)),
            child: page,
          )
        : page;
    // Reads which plugins sit where when the engine hasn't said yet; outside
    // the list, so it is built at once and never part of its layout.
    final stack = Stack(
      fit: StackFit.expand,
      children: [
        themedPage,
        const Positioned(left: 0, top: 0, child: SeatProbe()),
      ],
    );
    final spot = _sectionSpotId(initialSection);
    return spot == null ? stack : SpotFocus(target: spot, child: stack);
  }

  /// 权限's value: the default for new conversations, and whether it is one
  /// that stops asking (shown in the warning colour).
  (String, bool)? _permissionValue(WidgetRef ref) {
    final local = ref.watch(activeHostProvider).isLocal;
    final auto = ref.watch(settingsProvider.select((s) => s.autoApproveCommands));
    final safe = ref.watch(localRuntimeProvider.select((s) => s.status.inSafeMode));
    // On the phone, 完全权限 for new conversations is the app's own switch.
    if (local && auto && !safe) return (permissionName('danger-full-access'), true);
    if (ref.watch(activeConnectionProvider).value == null) return null;
    final state = ref.watch(permissionStateProvider(null)).value;
    final value = state?.hostDefault;
    if (state == null || value == null || state.invalidDefault) return null;
    final name = state.options.where((o) => o.value == value).firstOrNull?.name;
    return (permissionName(value, name), value == 'danger-full-access' || value == 'auto');
  }
}

/// The selected remote host and its current link state.
class SettingsOverview extends ConsumerWidget {
  const SettingsOverview({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final host = ref.watch(activeHostProvider);
    final link = HostStatusView.ofLink(ref.watch(hostLinkStatusProvider(host)).value ?? HostLinkStatus.idle);
    final title = ref.watch(hostNameProvider(host)) ?? l10n.commonRemoteHost;
    final warn = link.tone == StatusTone.error || link.tone == StatusTone.warn;
    return OverviewCard(
      leading: OverviewGlyph(hostKindIcon(host.kind), tint: hostKindTint(host.kind)),
      title: Text(title),
      subtitle: Text(
        [l10n.commonRemoteHost, link.label].join(' · '),
        style: warn ? TextStyle(color: DshColors.of(context).warning) : null,
      ),
      semanticLabel: l10n.hubSettingsHostSemantics(title, link.label),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RemoteScreen())),
      /* Pocket 隐藏总览卡上的本机引擎详情。
      footer: OverviewFooter(
        tone: engine.tone,
        text: [l10n.hubSettingsEngine, engine.label, if (dsh != null) 'DSH $dsh'].join(' · '),
      ),
      onFooterTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EngineScreen())),
      */
    );
  }
}

/// Desktop settings search capsule: frosted [GlassTier.card] surface with 0.5px
/// hairline, pointer cursor, and subtle hover fill cohesive with [DevicesPage]
/// and [DesktopFirstRun].
class _DesktopSettingsSearch extends StatelessWidget {
  const _DesktopSettingsSearch({super.key, required this.hint, required this.onTap});

  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dsh = DshColors.of(context);
    final style = theme.textTheme.bodyMedium!;
    final height = SearchCapsule.heightOf(context);
    return GlassSurface(
      tier: GlassTier.card,
      stadium: true,
      child: DesktopHover(
        onTap: onTap,
        semanticLabel: hint,
        borderRadius: BorderRadius.circular(999),
        cursor: SystemMouseCursors.click,
        child: SizedBox(
          height: height,
          child: Row(
            children: [
              SizedBox(
                width: SearchCapsule.slot,
                height: height,
                child: Icon(AppIcons.search, size: 19, color: dsh.textTertiary),
              ),
              const SizedBox(width: SearchCapsule.textGap),
              Expanded(
                child: Text(
                  hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.copyWith(color: dsh.textTertiary),
                ),
              ),
              const SizedBox(width: 16),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _editLiveProcessCount(BuildContext context, SettingsController notifier, int count) => showNumberSheet(
  context,
  title: context.l10n.hubSettingsLiveProcessCount,
  hint: context.l10n.hubSettingsLiveProcessCountHint,
  meta: const SchemaMeta(min: 0, step: 1),
  unit: FieldUnit.plain,
  current: count,
  inherited: AppSettings.defaultLiveProcessCount,
  modified: count != AppSettings.defaultLiveProcessCount,
  onSubmit: (value) => notifier.setLiveProcessCount(value.toInt()),
  onReset: () => notifier.setLiveProcessCount(AppSettings.defaultLiveProcessCount),
);
