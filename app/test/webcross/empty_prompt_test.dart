import 'dart:async';

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/android_features.dart';
import 'package:dsh_app/state/drawer_view_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/chat/empty_actions.dart' show EmptyPrimaryPill;
import 'package:dsh_app/ui/common/fluid_bits.dart' show QuietArc;
import 'package:dsh_app/ui/shell/home_shell.dart';
import 'package:dsh_app/ui/shell/sessions_drawer.dart';
import 'package:dsh_app/ui/common/overview_card.dart' show OverviewChevron;
import 'package:dsh_app/ui/theme/glass.dart';
import 'package:dsh_app/webcross/account/account_models.dart';
import 'package:dsh_app/webcross/config/app_config.dart';
import 'package:dsh_app/webcross/desktop/desktop_link.dart';
import 'package:dsh_app/webcross/desktop/desktop_snapshot.dart';
import 'package:dsh_app/webcross/integration/app_overrides.dart';
import 'package:dsh_app/ui/chat/widgets/whale_tail.dart';
import 'package:dsh_app/webcross/state/account_state.dart';
import 'package:dsh_app/webcross/state/desktop_controller.dart';
import 'package:dsh_app/webcross/ui/common/webcross_hero_mark.dart';
import 'package:dsh_app/webcross/ui/common/widgets.dart';
import 'package:dsh_app/webcross/ui/workspace/computer_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../shell/golden_harness.dart';

const _computer = Computer(id: 'desktop', name: '测试电脑', platform: 'macos');
final _host = HostRef.webrtc(_computer.id, name: _computer.name);
const _drawerKey = ValueKey('drawer');

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('两处空布局直达登录和电脑列表，登录返回后同步切换', (tester) async {
    final account = _Account(const WebCrossAccountState(ready: true));
    var drawerCloses = 0;
    await _pump(
      tester,
      account,
      onClose: () => drawerCloses++,
      extra: [
        webCrossAppConfigProvider.overrideWithValue(
          WebCrossAppConfig.parse(
            environment: 'prod',
            distribution: 'global',
            accountUrl: 'https://account.example.test',
            debug: false,
          ),
        ),
      ],
    );

    final loginButton = find.text(appL10n.webCrossLogIn);
    expect(_inDrawer(find.text(appL10n.webCrossSignIn)), findsOneWidget);
    expect(find.text(appL10n.webCrossSignInHint), findsNWidgets(2));
    expect(loginButton, findsNWidgets(2));
    expect(_onHome(find.byType(WebCrossHeroMark)), findsOneWidget);
    expect(_onHome(find.byType(WhaleTail)), findsNothing);
    expect(find.text(appL10n.localEnvUseRemote), findsNothing);

    await tester.tap(_inDrawer(loginButton));
    await tester.pumpAndSettle();
    expect(drawerCloses, 1);
    expect(find.byType(AutofillGroup), findsOneWidget);
    await tester.tap(find.byTooltip(appL10n.commonBack));
    await tester.pumpAndSettle();

    await tester.tap(_onHome(loginButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, appL10n.webCrossEmail), 'fixture@example.org');
    await tester.enterText(find.widgetWithText(TextField, appL10n.webCrossPassword), '示例密码');
    await tester.enterText(find.widgetWithText(TextField, appL10n.webCrossDeviceName), '测试手机');
    await tester.tap(find.text(appL10n.webCrossLogIn).last);
    await tester.pumpAndSettle();

    expect(loginButton, findsNothing);
    expect(account.deviceName, '测试手机');
    expect(find.text(appL10n.remoteLoading), findsNWidgets(2));
    expect(account.refreshes, 1);
    account.bindingResult.complete(const []);
    await tester.pumpAndSettle();

    final pair = find.text(appL10n.webCrossComputers);
    expect(pair, findsNWidgets(2));
    expect(_onHome(find.text(appL10n.webCrossIdleHint)), findsOneWidget);
    expect(_onHome(find.text(appL10n.webCrossPairHint)), findsNothing);
    for (final entry in [_onHome(pair), _inDrawer(pair)]) {
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(ComputerList), matching: find.text(appL10n.webCrossNoComputers)),
        findsOneWidget,
      );
      await tester.tapAt(const Offset(12, 12));
      await tester.pumpAndSettle();
      expect(pair, findsNWidgets(2));
    }
    expect(drawerCloses, 2);
  });

  testWidgets('电脑列表读取失败时提供重试，成功后才显示电脑入口', (tester) async {
    final account = _Account(const WebCrossAccountState(ready: true, signedIn: true, error: 'request-failed'));
    await _pump(tester, account);

    expect(find.text(appL10n.webCrossRequestFailed), findsNWidgets(2));
    expect(find.text(appL10n.webCrossComputers), findsNothing);
    expect(account.refreshes, 0);

    await tester.tap(_onHome(find.text(appL10n.commonRetry)));
    await tester.pumpAndSettle();
    expect(find.text(appL10n.remoteLoading), findsNWidgets(2));
    account.bindingResult.complete(const []);
    await tester.pumpAndSettle();
    expect(find.text(appL10n.webCrossComputers), findsNWidgets(2));
  });

  testWidgets('手机侧栏打开电脑列表后收起，关闭列表返回首页', (tester) async {
    final account = _Account(const WebCrossAccountState(ready: true, signedIn: true, computersLoaded: true));
    await _pump(
      tester,
      account,
      phoneHome: HomeShell(initiallyOpen: true, chatBuilder: (onOpenDrawer) => ChatScreen(onOpenDrawer: onOpenDrawer)),
    );

    final pair = find.text(appL10n.webCrossComputers);
    final drawerPair = find.descendant(of: find.byType(SessionsDrawer), matching: pair).hitTestable();
    await tester.tap(drawerPair);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(ComputerList), matching: find.text(appL10n.webCrossNoComputers)),
      findsOneWidget,
    );
    final cardRect = tester.getRect(find.descendant(of: find.byType(ComputerList), matching: find.byType(GlassSurface)));
    final viewportHeight = tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(viewportHeight - cardRect.bottom, greaterThanOrEqualTo(20));

    await tester.tapAt(const Offset(12, 12));
    await tester.pumpAndSettle();
    expect(drawerPair, findsNothing);
    expect(_onHome(pair).hitTestable(), findsOneWidget);
  });

  testWidgets('公网刷新完成前按已缓存电脑展示连接进度', (tester) async {
    SharedPreferences.setMockInitialValues({ActiveHostController.prefsKey: _host.encode()});
    final account = _Account(
      const WebCrossAccountState(ready: true, signedIn: true, computers: [_computer], selected: _computer),
    );
    await _pump(tester, account, desktop: _Desktop());
    expect(account.refreshes, 1);
    expect(find.text(appL10n.webCrossConnecting), findsNWidgets(2));
    account.bindingResult.complete([_computer]);
    await tester.pumpAndSettle();
  });

  testWidgets('冷启动恢复已授权电脑，按连接进度显示提示', (tester) async {
    SharedPreferences.setMockInitialValues({ActiveHostController.prefsKey: _host.encode()});
    final account = _Account(const WebCrossAccountState(ready: true, signedIn: true));
    final desktop = _Desktop();
    await _pump(tester, account, desktop: desktop);
    expect(find.text(appL10n.webCrossComputers), findsNothing);

    account.bindingResult.complete([_computer]);
    await tester.pumpAndSettle();
    expect(find.text(appL10n.webCrossConnecting), findsNWidgets(2));
    expect(find.text(appL10n.webCrossComputers), findsNWidgets(2));
    expect(_onHome(find.widgetWithText(EmptyPrimaryPill, appL10n.webCrossComputers)), findsOneWidget);
    expect(_onHome(find.widgetWithText(TextButton, appL10n.webCrossComputers)), findsNothing);
    expect(_onHome(find.byType(QuietArc)), findsOneWidget);
    expect(_inDrawer(find.byType(WebCrossConnectingBadge)), findsOneWidget);
    expect(account.refreshes, 1);

    desktop.update(const DesktopState(status: LinkStatus.retrying));
    await tester.pumpAndSettle();
    expect(find.text(appL10n.shellRetryNow), findsNWidgets(2));
    expect(find.text(appL10n.webCrossComputers), findsNWidgets(2));
    expect(_onHome(find.byType(QuietArc)), findsOneWidget);
    expect(_inDrawer(find.byType(WebCrossConnectingBadge)), findsOneWidget);

    desktop.update(const DesktopState(status: LinkStatus.disconnected, failure: DesktopLinkFailure.verification));
    await tester.pumpAndSettle();
    expect(find.text(appL10n.webCrossComputers), findsNWidgets(2));
    expect(_onHome(find.byType(QuietArc)), findsNothing);

    desktop.update(
      const DesktopState(
        status: LinkStatus.online,
        snapshot: DesktopSnapshot(
          locked: false,
          hasHarness: true,
          tasks: [],
          browsers: [],
          attentions: [],
          sessionAttentions: [],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(appL10n.webCrossAssistantUnavailable), findsNWidgets(2));
    expect(find.text(appL10n.webCrossComputers), findsNothing);
    expect(_onHome(find.byType(QuietArc)), findsNothing);
  });

  testWidgets('重连中可从空状态打开电脑列表并切换到其他在线电脑', (tester) async {
    const other = Computer(id: 'desktop-b', name: '备用电脑', platform: 'win32');
    SharedPreferences.setMockInitialValues({ActiveHostController.prefsKey: _host.encode()});
    final account = _SwitchableAccount(
      const WebCrossAccountState(
        ready: true,
        signedIn: true,
        computersLoaded: true,
        computers: [_computer, other],
        selected: _computer,
      ),
    );
    final desktopA = _Desktop()..initialStatus = LinkStatus.retrying;
    final desktopB = _Desktop(target: other)..initialStatus = LinkStatus.online;
    await _pump(
      tester,
      account,
      desktop: desktopA,
      extra: [desktopControllerProvider(other).overrideWith(() => desktopB)],
    );

    expect(find.text(appL10n.shellRetryNow), findsNWidgets(2));
    expect(_onHome(find.text(appL10n.webCrossComputers)), findsOneWidget);
    await tester.tap(_onHome(find.text(appL10n.webCrossComputers)));
    await tester.pumpAndSettle();

    expect(find.descendant(of: find.byType(ComputerList), matching: find.text(appL10n.remoteReconnecting)), findsOneWidget);
    expect(find.descendant(of: find.byType(ComputerList), matching: find.text(appL10n.webCrossAvailable)), findsOneWidget);
    expect(account.refreshes, greaterThanOrEqualTo(1));

    await tester.tap(find.descendant(of: find.byType(ComputerList), matching: find.text(other.name)));
    await tester.pumpAndSettle();

    expect(account.chosen, other);
    expect(find.byType(ComputerList), findsNothing);
  });

  testWidgets('使用 SSH 主机时保留现有对话列表', (tester) async {
    SharedPreferences.setMockInitialValues({ActiveHostController.prefsKey: HostRef.ssh('ssh-host').encode()});
    final account = _Account(const WebCrossAccountState(ready: true));
    final session = sampleSessions().first;
    await _pump(
      tester,
      account,
      extra: [
        drawerScopeProvider.overrideWithValue(DrawerScope(sessions: [session], bots: const [], scoped: false)),
      ],
    );

    expect(_inDrawer(find.text(sessionTitle(session))), findsOneWidget);
    expect(find.text(appL10n.webCrossSignIn), findsNothing);
    expect(find.text(appL10n.webCrossComputers), findsNothing);
  });

  testWidgets('连接中图标在开启动效时旋转，在减弱动效或暂停 Ticker 时静止归零', (tester) async {
    Future<void> pumpBadge({required bool animations, required bool tickerEnabled}) async {
      await tester.pumpWidget(
        goldenApp(
          home: TickerMode(
            enabled: tickerEnabled,
            child: const Scaffold(body: Center(child: WebCrossConnectingBadge(compact: true))),
          ),
          brightness: Brightness.light,
          animations: animations,
        ),
      );
      await tester.pump();
    }

    double currentTurns() => tester
        .widget<RotationTransition>(
          find.descendant(of: find.byType(WebCrossConnectingIcon), matching: find.byType(RotationTransition)),
        )
        .turns
        .value;

    await pumpBadge(animations: true, tickerEnabled: true);
    expect(currentTurns(), 0);
    await tester.pump(const Duration(milliseconds: 350));
    expect(currentTurns(), greaterThan(0));

    await pumpBadge(animations: true, tickerEnabled: false);
    expect(currentTurns(), 0);

    await pumpBadge(animations: false, tickerEnabled: true);
    expect(currentTurns(), 0);
    await tester.pumpAndSettle();
  });

  testWidgets('ComputerList 空态在弹窗与页面中均无箭头、展示完整指引并反馈刷新结果', (tester) async {
    Future<void> pumpList({
      required bool inSheet,
      required Future<void> Function() onRefresh,
      required Key listKey,
    }) async {
      const state = WebCrossAccountState(ready: true, signedIn: true, computersLoaded: true);
      final account = _StaticAccount(state);
      await tester.pumpWidget(
        goldenApp(
          home: Scaffold(
            body: ComputerList(key: listKey, account: state, inSheet: inSheet, onRefresh: onRefresh),
          ),
          brightness: Brightness.light,
          overrides: [...webCrossAppOverrides(), webCrossAccountProvider.overrideWith(() => account)],
        ),
      );
      await tester.pumpAndSettle();
    }

    final sheetRefresh = Completer<void>();
    var sheetCalls = 0;
    await pumpList(
      listKey: const ValueKey('sheet-list'),
      inSheet: true,
      onRefresh: () {
        sheetCalls++;
        return sheetRefresh.future;
      },
    );
    expect(find.byType(OverviewChevron), findsNothing);
    final hintText = tester.widget<Text>(find.text(appL10n.webCrossPairHint));
    expect(hintText.maxLines, greaterThan(1));
    await tester.tap(find.text(appL10n.webCrossRefresh));
    await tester.pump();
    expect(sheetCalls, 1);
    expect(find.byType(WebCrossConnectingIcon), findsOneWidget);
    sheetRefresh.complete();
    await tester.pumpAndSettle();
    expect(find.byType(WebCrossConnectingIcon), findsNothing);
    expect(
      find.descendant(of: find.byType(ComputerList), matching: find.text(appL10n.webCrossNoComputersRefreshed)),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsNothing);

    final pageRefresh = Completer<void>();
    var pageCalls = 0;
    await pumpList(
      listKey: const ValueKey('page-list'),
      inSheet: false,
      onRefresh: () {
        pageCalls++;
        return pageRefresh.future;
      },
    );
    await tester.tap(find.text(appL10n.webCrossRefresh));
    await tester.pump();
    expect(pageCalls, 1);
    expect(find.byType(WebCrossConnectingIcon), findsOneWidget);
    pageRefresh.complete();
    await tester.pumpAndSettle();
    expect(find.byType(WebCrossConnectingIcon), findsNothing);
    expect(
      find.descendant(of: find.byType(SnackBar), matching: find.text(appL10n.webCrossNoComputersRefreshed)),
      findsOneWidget,
    );
  });
}

Finder _inDrawer(Finder finder) => find.descendant(of: find.byKey(_drawerKey), matching: finder);
Finder _onHome(Finder finder) => find.descendant(of: find.byType(ChatScreen), matching: finder);

Future<void> _pump(
  WidgetTester tester,
  _Account account, {
  VoidCallback? onClose,
  _Desktop? desktop,
  List<Override> extra = const [],
  Widget? phoneHome,
}) async {
  if (phoneHome != null) {
    usePhoneSurface(tester);
  } else {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 844);
    addTearDown(tester.view.reset);
  }
  await tester.pumpWidget(
    goldenApp(
      home:
          phoneHome ??
          Scaffold(
            body: Row(
              children: [
                SizedBox(
                  width: 320,
                  child: SessionsDrawer(key: _drawerKey, onClose: onClose ?? () {}, onOpen: (_) {}),
                ),
                const Expanded(child: ChatScreen()),
              ],
            ),
          ),
      brightness: Brightness.dark,
      overrides: [
        ...webCrossAppOverrides(),
        operatingSystemProvider.overrideWithValue('ios'),
        webCrossAccountProvider.overrideWith(() => account),
        if (desktop != null) desktopControllerProvider(_computer).overrideWith(() => desktop),
        ...extra,
      ],
    ),
  );
  await tester.pumpAndSettle();
}

class _Account extends WebCrossAccountController {
  _Account(this.initial);

  final WebCrossAccountState initial;
  final bindingResult = Completer<List<Computer>>();
  int refreshes = 0;
  String? deviceName;

  @override
  WebCrossAccountState build() => initial;

  @override
  Future<void> login(
    String email,
    String password, {
    String? deviceName,
    Future<String?> Function()? requestFactor,
    Future<String?> Function(List<SignedInDevice>)? confirmReplacement,
  }) async {
    this.deviceName = deviceName;
    state = state.copyWith(signedIn: true);
  }

  @override
  Future<void> refreshComputers() async {
    if (state.busy) return;
    refreshes++;
    state = state.copyWith(busy: true, error: null);
    final computers = await bindingResult.future;
    state = state.copyWith(busy: false, computersLoaded: true, computers: computers, selected: computers.firstOrNull);
  }
}

class _SwitchableAccount extends _Account {
  _SwitchableAccount(super.initial);

  Computer? chosen;

  @override
  Future<void> refreshComputers() async {
    refreshes++;
  }

  @override
  Future<void> chooseComputer(Computer computer, {String? takeover}) async {
    chosen = computer;
    state = state.copyWith(selected: computer);
  }
}

class _StaticAccount extends WebCrossAccountController {
  _StaticAccount(this.initial);

  final WebCrossAccountState initial;

  @override
  WebCrossAccountState build() => initial;

  @override
  Future<void> refreshComputers() async {}
}

class _Desktop extends DesktopController {
  _Desktop({Computer target = _computer}) : super(target);

  LinkStatus initialStatus = LinkStatus.connecting;

  @override
  DesktopState build() => DesktopState(status: initialStatus);

  void update(DesktopState next) => state = next;
}
