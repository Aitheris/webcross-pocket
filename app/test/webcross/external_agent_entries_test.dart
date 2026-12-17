import 'package:dsh_app/state/hosts_state.dart' show relayBackendProvider, HostRef, activeHostProvider;
import 'package:dsh_app/state/sessions_state.dart' show currentSessionProvider;
import 'package:dsh_app/state/agent_backend_state.dart';
import 'package:dsh_app/ui/remote/agent_engine_bar.dart' show AgentEngineBar;
import 'package:dsh_app/ui/remote/host_switcher.dart' show HostSheet;
import 'package:dsh_app/ui/shell/sessions_drawer.dart' show SessionsDrawer;
import 'package:dsh_app/webcross/integration/app_overrides.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../phone/support.dart' show FixedActiveHost;
import '../providers/support.dart' show settle;
import '../remote/support/fake_relay.dart';
import '../shell/golden_harness.dart' show goldenApp, loadGoldenFonts, usePhoneSurface;

void main() {
  test('Pocket disables external agent backends', () async {
    final container = ProviderContainer(overrides: webCrossAppOverrides());
    addTearDown(container.dispose);
    expect(await container.read(agentBackendsProvider.future), isNull);
  });

  testWidgets('The paired host sheet restores the previous assistant chat without Hive', (tester) async {
    await tester.runAsync(loadGoldenFonts);
    usePhoneSurface(tester);
    SharedPreferences.setMockInitialValues({});
    const host = HostRef.webrtc('paired');
    await tester.pumpWidget(
      goldenApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                builder: (_) => HostSheet(onManage: () {}),
              ),
              child: const Text('Hosts'),
            ),
          ),
        ),
        brightness: Brightness.light,
        overrides: [
          ...webCrossAppOverrides(),
          activeHostProvider.overrideWith(() => FixedActiveHost(host)),
          relayBackendProvider.overrideWithValue(FakeRelayBackend()),
        ],
      ),
    );
    final scope = ProviderScope.containerOf(tester.element(find.text('Hosts')), listen: false);
    scope.read(currentSessionProvider.notifier).select('desktop-chat');
    await scope.read(agentBackendChoiceProvider.notifier).select('codex');
    await tester.tap(find.text('Hosts'));
    await settle(tester);
    expect(find.text('返回 WebCross AI 助手'), findsOneWidget);
    await tester.tap(find.text('桌面端 AI 助手'));
    await settle(tester);
    expect(scope.read(agentBackendChoiceProvider), isNull);
    expect(scope.read(currentSessionProvider), 'desktop-chat');
    expect(scope.read(activeHostProvider), host);
    await tester.tap(find.text('Hosts'));
    await settle(tester);
    expect(find.text('当前使用'), findsOneWidget);
  });

  testWidgets('SessionsDrawer and HostSheet omit external agent entries', (tester) async {
    await tester.runAsync(loadGoldenFonts);
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        home: Scaffold(
          body: SessionsDrawer(onClose: () {}, onOpen: (_) {}),
        ),
        brightness: Brightness.light,
        overrides: webCrossAppOverrides(),
      ),
    );
    await settle(tester);
    expect(find.byType(AgentEngineBar), findsNothing);
    await tester.pumpWidget(const SizedBox());

    await tester.pumpWidget(
      goldenApp(
        home: Scaffold(body: HostSheet(onManage: () {})),
        brightness: Brightness.light,
        overrides: [...webCrossAppOverrides(), relayBackendProvider.overrideWithValue(FakeRelayBackend())],
      ),
    );
    await settle(tester);
    expect(find.text('外部 Agent'), findsNothing);
    expect(find.text('连接电脑'), findsOneWidget);
    expect(find.text('通过 WebCross 账号连接'), findsOneWidget);
    expect(find.text('连接电脑或服务器'), findsNothing);
    expect(find.text('通过 SSH 或 DSH Remote'), findsNothing);
  });
}
