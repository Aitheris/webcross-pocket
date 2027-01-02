import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/links/page_links.dart';
import 'package:dsh_app/remote/secret_store.dart';
import 'package:dsh_app/runtime/local_footprint.dart' show RuntimeMissing;
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/access_state.dart'
    show AccessReadings, AccessReadingsController, accessReadingsProvider;
import 'package:dsh_app/state/android_features.dart' show operatingSystemProvider;
import 'package:dsh_app/state/app_mode_state.dart';
import 'package:dsh_app/state/connection_state.dart' show activeConnectionProvider;
import 'package:dsh_app/state/drawer_destination.dart';
import 'package:dsh_app/state/engine_settings_state.dart' show engineSettingsProvider;
import 'package:dsh_app/state/hosts_state.dart'
    show HostRef, activeHostProvider, relayBackendProvider, secretStoreProvider;
import 'package:dsh_app/state/notify_state.dart';
import 'package:dsh_app/state/quick_panel_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/state/slim_mode_state.dart';
import 'package:dsh_app/state/ui_mode_state.dart';
import 'package:dsh_app/state/workshop_dependencies.dart' show workshopOriginProvider;
import 'package:dsh_app/ui/chat/activity_copy.dart' show tipPhrasesFor;
import 'package:dsh_app/ui/chat/empty_state.dart' show defaultTips;
import 'package:dsh_app/ui/common/app_sheet.dart' show SheetGroup;
import 'package:dsh_app/ui/common/list_page_row.dart';
import 'package:dsh_app/ui/features/feature_catalog.dart';
import 'package:dsh_app/ui/plugins/plugins_screen.dart';
import 'package:dsh_app/ui/providers/providers_page.dart';
import 'package:dsh_app/ui/remote/host_switcher.dart' show HostSheet;
import 'package:dsh_app/ui/remote/remote_screen.dart';
import 'package:dsh_app/ui/replay/conversation_out.dart' show conversationLinkMakerProvider;
import 'package:dsh_app/ui/settings/background_guide_page.dart';
import 'package:dsh_app/ui/settings/interface_page.dart';
import 'package:dsh_app/ui/settings/notification_settings.dart';
import 'package:dsh_app/ui/settings/personalization_page.dart';
import 'package:dsh_app/ui/settings/search/settings_search_page.dart';
import 'package:dsh_app/ui/settings/system_access_page.dart';
import 'package:dsh_app/ui/settings/voice_settings_page.dart';
import 'package:dsh_app/ui/shell/root_gate.dart';
import 'package:dsh_app/ui/shell/sessions_drawer.dart' show SessionsDrawer;
import 'package:dsh_app/ui/speech/call/call_backdrop.dart' show showCallBackdropSheet;
import 'package:dsh_app/ui/web/dsh_web_launcher.dart';
import 'package:dsh_app/ui/web/mode_home.dart';
import 'package:dsh_app/ui/workshop/workshop_screen.dart' show workshopAvailableProvider;
import 'package:dsh_app/webcross/account/account_models.dart';
import 'package:dsh_app/webcross/integration/app_overrides.dart';
import 'package:dsh_app/webcross/state/account_state.dart';
import 'package:dsh_app/webcross/state/desktop_controller.dart';
import 'package:dsh_app/webcross/ui/workspace/computer_picker.dart' show ComputerList;
import 'package:dsh_client/dsh_client.dart' show DshClient;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine_settings/support.dart' as engine;
import '../phone/support.dart' show FixedActiveHost;
import '../remote/support/fake_relay.dart';
import '../shell/golden_harness.dart';

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('the host switcher omits the host card when every host source is empty', (tester) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        home: Scaffold(body: HostSheet(onManage: () {})),
        brightness: Brightness.light,
        overrides: [
          ...webCrossAppOverrides(),
          operatingSystemProvider.overrideWithValue('ios'),
          secretStoreProvider.overrideWithValue(MemorySecretStore()),
          relayBackendProvider.overrideWithValue(FakeRelayBackend()),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SheetGroup), findsOneWidget);
    expect(find.text('连接电脑'), findsOneWidget);
  });

  testWidgets('已登录时切换主机面板直接平铺 WebCross 电脑并可切换或断开', (tester) async {
    usePhoneSurface(tester);
    const primary = Computer(id: 'pc-a', name: '办公室 Mac', platform: 'macos');
    const secondary = Computer(id: 'pc-b', name: '家里 Windows', platform: 'win32');
    final account = _FakeWebCrossAccount(
      const WebCrossAccountState(
        ready: true,
        signedIn: true,
        computersLoaded: true,
        computers: [primary, secondary],
        selected: primary,
      ),
    );
    await tester.pumpWidget(
      goldenApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => HostSheet(onManage: () {}),
              ),
              child: const Text('打开切换'),
            ),
          ),
        ),
        brightness: Brightness.light,
        overrides: [
          ...webCrossAppOverrides(),
          operatingSystemProvider.overrideWithValue('ios'),
          secretStoreProvider.overrideWithValue(MemorySecretStore()),
          relayBackendProvider.overrideWithValue(FakeRelayBackend()),
          webCrossAccountProvider.overrideWith(() => account),
          desktopControllerProvider(primary).overrideWith(() => _FakeDesktop(primary, LinkStatus.retrying)),
          desktopControllerProvider(secondary).overrideWith(() => _FakeDesktop(secondary, LinkStatus.online)),
        ],
      ),
    );
    await tester.tap(find.text('打开切换'));
    await tester.pumpAndSettle();

    expect(find.byType(HostSheet), findsOneWidget);
    expect(find.byType(ComputerList), findsOneWidget);
    expect(find.text('办公室 Mac'), findsOneWidget);
    expect(find.text(appL10n.remoteReconnecting), findsOneWidget);
    expect(find.text(appL10n.webCrossUseRelay), findsOneWidget);
    expect(find.text(appL10n.webCrossDisconnectAction), findsOneWidget);
    expect(find.text('家里 Windows'), findsOneWidget);
    expect(find.text(appL10n.remoteManageHosts), findsOneWidget);
    expect(find.text(appL10n.webCrossConnectComputer), findsNothing);
    expect(account.refreshes, greaterThanOrEqualTo(1));

    await tester.tap(find.text('家里 Windows'));
    await tester.pumpAndSettle();

    expect(account.chosen, secondary);
    expect(find.byType(HostSheet), findsNothing);
  });

  testWidgets('已登录时远程主机页内联展示电脑列表且断开不退出页面', (tester) async {
    usePhoneSurface(tester);
    const primary = Computer(id: 'pc-a', name: '办公室 Mac', platform: 'macos');
    const secondary = Computer(id: 'pc-b', name: '家里 Windows', platform: 'win32');
    final account = _FakeWebCrossAccount(
      const WebCrossAccountState(
        ready: true,
        signedIn: true,
        computersLoaded: true,
        computers: [primary, secondary],
        selected: primary,
      ),
    );
    await tester.pumpWidget(
      goldenApp(
        home: const RemoteScreen(),
        brightness: Brightness.light,
        overrides: [
          ...webCrossAppOverrides(),
          operatingSystemProvider.overrideWithValue('ios'),
          activeHostProvider.overrideWith(() => FixedActiveHost(const HostRef.webrtc('pc-a', name: '办公室 Mac'))),
          webCrossAccountProvider.overrideWith(() => account),
          desktopControllerProvider(primary).overrideWith(() => _FakeDesktop(primary, LinkStatus.retrying)),
          desktopControllerProvider(secondary).overrideWith(() => _FakeDesktop(secondary, LinkStatus.online)),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ComputerList), findsOneWidget);
    expect(find.text(appL10n.webCrossComputers), findsOneWidget);
    expect(find.text(appL10n.remoteReconnecting), findsOneWidget);
    expect(find.text(appL10n.webCrossDisconnectAction), findsOneWidget);

    await tester.tap(find.text(appL10n.webCrossDisconnectAction));
    await tester.pumpAndSettle();
    expect(account.disconnectedReason, 'userDisconnected');
    expect(find.byType(RemoteScreen), findsOneWidget);
  });

  testWidgets('后台运行仅保留锁定应用指引', (tester) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        home: const BackgroundGuidePage(),
        brightness: Brightness.light,
        overrides: [...webCrossAppOverrides(), operatingSystemProvider.overrideWithValue('android')],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('最近任务'), findsWidgets);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsNothing);
    expect(find.text(appL10n.pluginsKeepEngineNotification), findsNothing);
  });

  for (final phase in ['notInstalled', 'installed']) {
    testWidgets('本机能力关闭时 $phase 直接进入主界面且不启动本机引擎', (tester) async {
      const channel = MethodChannel('dsh/runtime');
      final calls = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method != 'getStatus') return null;
        return {'phase': phase, 'bundledVersion': 'r1', if (phase == 'installed') 'installedVersion': 'r1'};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await tester.pumpWidget(
        goldenApp(
          home: const RootGate(home: Scaffold(body: Text('主界面'))),
          brightness: Brightness.light,
          overrides: [
            ...webCrossAppOverrides(),
            settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true, autoStartLocal: true))),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('主界面'), findsOneWidget);
      final container = ProviderScope.containerOf(tester.element(find.byType(RootGate)));
      expect(container.read(localRuntimeProvider).status.runtimeMissing, isTrue);
      final runtime = container.read(localRuntimeProvider.notifier);
      final unavailable = isA<PlatformException>().having((error) => error.code, 'code', 'local_runtime_unavailable');
      await expectLater(runtime.start(), throwsA(unavailable));
      await expectLater(runtime.install(), throwsA(unavailable));
      expect(calls.where({'getStatus', 'install', 'start'}.contains), isEmpty);
    });
  }

  testWidgets('隐藏本机快捷入口、设置搜索结果和深链并保留远程主机', (tester) async {
    SharedPreferences.setMockInitialValues({
      QuickPanelController.itemsKey: ['engine', 'web', 'settings'],
    });
    await tester.pumpWidget(
      goldenApp(home: const SettingsSearchPage(), brightness: Brightness.light, overrides: webCrossAppOverrides()),
    );
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(tester.element(find.byType(SettingsSearchPage)));
    container.read(quickPanelProvider);
    await tester.pumpAndSettle();
    expect(container.read(quickPanelProvider).items, [DrawerDestination.settings]);

    final resolve = container.read(pageLinkResolverProvider);
    expect(resolve('engine', null), isNull);
    expect(resolve('auto-start', null), isNull);
    expect(resolve('account', null), isNull);
    expect(resolve('pets', null), isNull);
    expect(resolve('remote', null), isA<RemoteScreen>());
    expect(resolve('engine-settings', null), isNotNull);

    await tester.enterText(find.byKey(const ValueKey('settings-search-field')), '宠物');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListPageRow, '宠物'), findsNothing);

    await tester.enterText(find.byKey(const ValueKey('settings-search-field')), '自动启动');
    await tester.pumpAndSettle();
    expect(find.text('打开 App 时自动启动'), findsNothing);
    expect(find.text('本机引擎'), findsNothing);

    await tester.enterText(find.byKey(const ValueKey('settings-search-field')), appL10n.hubInterfaceOpenWeb);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListPageRow, appL10n.hubInterfaceOpenWeb), findsNothing);
    for (final query in ['DSH Remote', '保留 SSH', '精简历史']) {
      await tester.enterText(find.byKey(const ValueKey('settings-search-field')), query);
      await tester.pumpAndSettle();
      expect(find.byType(ListPageRow), findsNothing, reason: query);
    }
    expect(
      container.read(featureSectionsProvider).expand((section) => section.items).where((item) => item.webOnly),
      isEmpty,
    );
  });

  testWidgets('旧网页偏好在原生首页启动，网页启动器也无法打开网页', (tester) async {
    SharedPreferences.setMockInitialValues({UiModeController.key: 'web'});
    final pageKey = GlobalKey();
    await tester.pumpWidget(
      goldenApp(
        home: ModeHome(
          web: (_) => const Scaffold(body: Text('网页首页')),
          native: DshWebOpenScope(
            onOpen: (_) => fail('已关闭的网页入口不应调用页面打开逻辑'),
            child: Consumer(
              builder: (context, ref, _) => Scaffold(
                key: pageKey,
                body: TextButton(onPressed: () => openDshWeb(context, ref), child: const Text('尝试打开网页')),
              ),
            ),
          ),
        ),
        brightness: Brightness.light,
        overrides: webCrossAppOverrides(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(pageKey), findsOneWidget);
    final container = ProviderScope.containerOf(pageKey.currentContext!);
    await container.read(uiModeProvider.notifier).set(UiMode.web);
    expect(container.read(uiModeProvider).mode, UiMode.native);
    expect(container.read(dshWebAccessProvider), isA<NoDshWeb>());
    await tester.tap(find.text('尝试打开网页'));
    await tester.pumpAndSettle();
    expect(find.byKey(pageKey), findsOneWidget);
    expect(find.text('网页首页'), findsNothing);
  });

  testWidgets('界面设置隐藏网页模式与单次网页入口', (tester) async {
    await tester.pumpWidget(
      goldenApp(home: const InterfacePage(), brightness: Brightness.light, overrides: webCrossAppOverrides()),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ui-mode-web')), findsNothing);
    expect(find.text(appL10n.hubInterfaceOpenWeb), findsNothing);
    expect(find.byKey(const ValueKey('interface-startup-mode')), findsNothing);
  });

  testWidgets('未连接远程主机时，模型渠道页隐藏手机端的 DeepSeek 登录', (tester) async {
    await tester.pumpWidget(
      goldenApp(home: const ProvidersPage(), brightness: Brightness.light, overrides: webCrossAppOverrides()),
    );
    await tester.pumpAndSettle();

    expect(find.text('没有连上引擎'), findsOneWidget);
    expect(find.widgetWithText(ListPageRow, 'DeepSeek'), findsNothing);
  });

  testWidgets('抽屉在未选择主机时显示远程主机入口', (tester) async {
    await tester.pumpWidget(
      goldenApp(
        home: Scaffold(
          body: SessionsDrawer(onClose: () {}, onOpen: (_) {}),
        ),
        brightness: Brightness.light,
        overrides: webCrossAppOverrides(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('远程主机'), findsOneWidget);
    expect(find.byKey(const ValueKey('identity-host-details')), findsNothing);
    expect(find.byKey(const ValueKey('identity-host-switcher')), findsOneWidget);
  });

  testWidgets('远程主机仅通过账号关联电脑，隐藏 SSH、DSH Remote 和扫码配对区', (tester) async {
    await tester.pumpWidget(
      goldenApp(
        home: const RemoteScreen(),
        brightness: Brightness.light,
        overrides: [
          ...webCrossAppOverrides(),
          operatingSystemProvider.overrideWithValue('ios'),
          activeHostProvider.overrideWith(() => FixedActiveHost(const HostRef.webrtc('pc', name: 'Surface-Air.local'))),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('webcross-account')), findsOneWidget);
    expect(find.text(appL10n.webCrossPairHint), findsOneWidget);
    expect(find.text('Surface-Air.local'), findsOneWidget);
    expect(find.text(appL10n.remoteActiveHost('Surface-Air.local')), findsNothing);
    expect(find.text(appL10n.remoteSshHosts), findsNothing);
    expect(find.text(appL10n.remoteAddSshHost), findsNothing);
    expect(find.text(appL10n.remoteSshRequirements), findsNothing);
    expect(find.text(appL10n.remoteConnectionSettings), findsNothing);
    for (final key in const [
      'remote-transport',
      'remote-cellular-relay',
      'remote-retain-ssh',
      'remote-compact-history',
      'remote-auto-connect',
    ]) {
      expect(find.byKey(ValueKey(key)), findsNothing, reason: key);
    }
    expect(find.text(appL10n.remoteRelaySignInTitle), findsNothing);
    expect(find.text(appL10n.computerPairEntry), findsNothing);
    expect(find.text(appL10n.computerSectionFooter), findsNothing);
    expect(find.text(appL10n.remoteWebConsole), findsNothing);
  });

  testWidgets('iOS Pocket 隐藏上游社区、插件市场、手机操控及本机引擎说明', (tester) async {
    await tester.pumpWidget(
      goldenApp(
        home: const SettingsSearchPage(),
        brightness: Brightness.light,
        overrides: [...webCrossAppOverrides(), operatingSystemProvider.overrideWithValue('ios')],
      ),
    );
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(tester.element(find.byType(SettingsSearchPage)));
    expect(container.read(workshopOriginProvider), isNull);
    expect(container.read(workshopAvailableProvider), isFalse);
    expect(container.read(conversationLinkMakerProvider), isNull);
    expect(container.read(slimModeProvider).modes, [AppMode.work]);
    final sections = container.read(featureSectionsProvider);
    expect(sections.every((s) => s.items.isNotEmpty), isTrue);
    final itemIds = sections.expand((s) => s.items).map((i) => i.id).toSet();
    expect(
      itemIds.intersection(const {'forum', 'community', 'ds-bot', 'share-profile', 'phone', 'system-actions'}),
      isEmpty,
    );

    final resolve = container.read(pageLinkResolverProvider);
    for (final hidden in const ['forum', 'community', 'ds-bot', 'tavern', 'shared-links', 'phone']) {
      expect(resolve(hidden, null), isNull, reason: hidden);
    }

    for (final query in ['手机操控', '社区', '插件市场', '创意工坊']) {
      await tester.enterText(find.byKey(const ValueKey('settings-search-field')), query);
      await tester.pumpAndSettle();
      expect(find.byType(ListPageRow), findsNothing, reason: query);
    }

    await tester.pumpWidget(
      goldenApp(
        home: const PluginsScreen(),
        brightness: Brightness.light,
        overrides: [...webCrossAppOverrides(), operatingSystemProvider.overrideWithValue('ios')],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(appL10n.pluginsMarketTitle), findsNothing);
    expect(find.text(appL10n.pluginsBrowseMarket), findsNothing);

    await tester.pumpWidget(
      goldenApp(
        home: const BackgroundGuidePage(),
        brightness: Brightness.light,
        overrides: [...webCrossAppOverrides(), operatingSystemProvider.overrideWithValue('ios')],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(appL10n.phoneEngineLocal), findsNothing);
    expect(find.text(appL10n.harmonyBackgroundRemoteTitle), findsOneWidget);
  });

  testWidgets('Android Pocket 系统权限隐藏手机操控与文件访问，保留后台运行与语音输入', (tester) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        home: const SystemAccessPage(),
        brightness: Brightness.dark,
        overrides: [
          ...webCrossAppOverrides(),
          operatingSystemProvider.overrideWithValue('android'),
          accessReadingsProvider.overrideWith(
            () => _FixedAccessReadings(
              const AccessReadings(mic: true, storage: false, notifications: true, battery: false, accessibility: false),
            ),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(appL10n.accessFeaturePhone), findsNothing);
    expect(find.text(appL10n.accessA11yTitle), findsNothing);
    expect(find.text(appL10n.accessFeatureFiles), findsNothing);
    expect(find.text(appL10n.accessFeatureBackground), findsOneWidget);
    expect(find.text(appL10n.accessFeatureVoice), findsOneWidget);
  });

  testWidgets('Pocket 在个性化页与设置搜索中隐藏可视化回复', (tester) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        home: const PersonalizationPage(),
        brightness: Brightness.light,
        overrides: [...webCrossAppOverrides(), operatingSystemProvider.overrideWithValue('android')],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(appL10n.hubSettingsVisualReplies), findsNothing);
    expect(find.text(appL10n.featuresAgentPresets), findsOneWidget);

    await tester.pumpWidget(
      goldenApp(
        home: const SettingsSearchPage(),
        brightness: Brightness.light,
        overrides: [...webCrossAppOverrides(), operatingSystemProvider.overrideWithValue('android')],
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('settings-search-field')), appL10n.hubSettingsVisualReplies);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListPageRow, appL10n.hubSettingsVisualReplies), findsNothing);

    await tester.enterText(find.byKey(const ValueKey('settings-search-field')), appL10n.webCrossStructuredDisplay);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListPageRow, appL10n.webCrossStructuredDisplay), findsOneWidget);
  });

  testWidgets('通知、语音、通话背景与小技巧不再暴露桌宠和小屋残留', (tester) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        home: const NotificationSettingsPage(),
        brightness: Brightness.light,
        overrides: [
          ...webCrossAppOverrides(),
          operatingSystemProvider.overrideWithValue('android'),
          notifySystemStatusProvider.overrideWith((_) async => const NotifySystemStatus.unavailable()),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text(appL10n.webCrossNotifyHideDetailsHint), 300);
    expect(find.text(appL10n.webCrossNotifyHideDetailsHint), findsOneWidget);
    expect(find.textContaining('桌宠'), findsNothing);

    await tester.pumpWidget(
      goldenApp(
        home: const VoiceSettingsPage(),
        brightness: Brightness.light,
        overrides: [...webCrossAppOverrides(), operatingSystemProvider.overrideWithValue('android')],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(appL10n.webCrossSpeechReadFooter), findsOneWidget);
    expect(find.textContaining('小屋'), findsNothing);

    await tester.pumpWidget(
      goldenApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showCallBackdropSheet(context),
              child: const Text('打开背景'),
            ),
          ),
        ),
        brightness: Brightness.light,
        overrides: [...webCrossAppOverrides(), operatingSystemProvider.overrideWithValue('android')],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('打开背景'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('backdrop-companion')), findsNothing);
    expect(find.text(appL10n.speechBackdropNoCompanion), findsNothing);

    final tips = defaultTips();
    expect(tips, isNot(contains(appL10n.viewTipPetBubble)));
    expect(tips, isNot(contains(appL10n.viewTipPetPlay)));
    for (final os in const ['android', 'ios', 'ohos']) {
      final activityTips = tipPhrasesFor(os);
      for (final hidden in [
        appL10n.activityTipPetDrag,
        appL10n.activityTipCompanionPat,
        appL10n.activityTipAndroidFloatPet,
        appL10n.activityTipAndroidPetJump,
        appL10n.activityTipIosPetPip,
        appL10n.activityTipOhosWidget,
      ]) {
        expect(activityTips, isNot(contains(hidden)), reason: '$os: $hidden');
      }
    }
  });

  testWidgets('个性化页图文增强开关随桌面 dsh-lens 设置展示、切换和只读禁用', (tester) async {
    usePhoneSurface(tester);
    Map<String, Object?> lensDescribe({required bool writable}) => {
      'writable': writable,
      'hasDocument': true,
      'namespaces': [
        {
          'ns': 'dsh-lens',
          'schema': {
            'type': 'object',
            'dict': {
              'generationEnabled': {'type': 'boolean', 'meta': {'default': true}},
            },
          },
          'base': {'generationEnabled': true},
          'user': <String, Object?>{},
          'value': {'generationEnabled': true},
          'revision': 1,
        },
      ],
    };

    // Disconnected: hidden.
    await tester.pumpWidget(
      goldenApp(
        home: const PersonalizationPage(),
        brightness: Brightness.light,
        overrides: [...webCrossAppOverrides(), operatingSystemProvider.overrideWithValue('android')],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('webcross-structured-display')), findsNothing);

    // Writable host: shown ON, tapping mutates generationEnabled -> false.
    final host = engine.FakeSettingsHost(describe: lensDescribe(writable: true));
    final client = DshClient.withCarrier(host);
    addTearDown(client.close);
    await tester.pumpWidget(
      goldenApp(
        home: const PersonalizationPage(),
        brightness: Brightness.light,
        overrides: [
          ...webCrossAppOverrides(),
          operatingSystemProvider.overrideWithValue('android'),
          activeConnectionProvider.overrideWithValue(AsyncData(engine.fakeConnection(client, local: false))),
        ],
      ),
    );
    final container = ProviderScope.containerOf(tester.element(find.byType(PersonalizationPage)));
    await tester.runAsync(() => container.read(engineSettingsProvider.future));
    await tester.pumpAndSettle();

    final tile = find.byKey(const ValueKey('webcross-structured-display'));
    expect(tile, findsOneWidget);
    expect(find.text(appL10n.webCrossStructuredDisplay), findsOneWidget);
    expect(find.text(appL10n.webCrossStructuredDisplayHint), findsOneWidget);
    expect(tester.widget<Switch>(find.descendant(of: tile, matching: find.byType(Switch))).value, isTrue);

    await tester.tap(tile);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(host.mutates(), [
      {
        'ns': 'dsh-lens',
        'expectedRevision': 1,
        'ops': [
          {'op': 'set', 'path': ['generationEnabled'], 'value': false},
        ],
      },
    ]);
    expect(tester.widget<Switch>(find.descendant(of: tile, matching: find.byType(Switch))).value, isFalse);

    // Read-only host: switch disabled.
    final readOnlyHost = engine.FakeSettingsHost(describe: lensDescribe(writable: false), writable: false);
    final readOnlyClient = DshClient.withCarrier(readOnlyHost);
    addTearDown(readOnlyClient.close);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          ...webCrossAppOverrides(),
          operatingSystemProvider.overrideWithValue('android'),
          activeConnectionProvider.overrideWithValue(AsyncData(engine.fakeConnection(readOnlyClient, local: false))),
        ],
        child: MaterialApp(
          theme: ThemeData.light(),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          locale: const Locale('zh'),
          home: const PersonalizationPage(),
        ),
      ),
    );
    final readOnlyContainer = ProviderScope.containerOf(tester.element(find.byType(PersonalizationPage)));
    await tester.runAsync(() => readOnlyContainer.read(engineSettingsProvider.future));
    await tester.pumpAndSettle();
    final readOnlyTile = find.byKey(const ValueKey('webcross-structured-display'));
    expect(readOnlyTile, findsOneWidget);
    expect(
      tester.widget<Switch>(find.descendant(of: readOnlyTile, matching: find.byType(Switch))).onChanged,
      isNull,
    );
  });
}

class _FixedAccessReadings extends AccessReadingsController {
  _FixedAccessReadings(this.readings);

  final AccessReadings readings;

  @override
  Future<AccessReadings> build() async => readings;

  @override
  Future<AccessReadings> refresh() async => readings;
}

class _FakeWebCrossAccount extends WebCrossAccountController {
  _FakeWebCrossAccount(this.initial);

  final WebCrossAccountState initial;
  int refreshes = 0;
  Computer? chosen;
  String? disconnectedReason;

  @override
  WebCrossAccountState build() => initial;

  @override
  Future<void> refreshComputers() async {
    refreshes++;
  }

  @override
  Future<void> chooseComputer(Computer computer, {String? takeover}) async {
    chosen = computer;
    state = state.copyWith(selected: computer);
  }

  @override
  Future<void> disconnected(Computer target, String reason) async {
    disconnectedReason = reason;
    state = state.copyWith(selected: null);
  }
}

class _FakeDesktop extends DesktopController {
  _FakeDesktop(super.computer, this.initialStatus);

  final LinkStatus initialStatus;

  @override
  DesktopState build() => DesktopState(status: initialStatus);
}
