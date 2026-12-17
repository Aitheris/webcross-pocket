import 'package:dsh_app/state/hosts_state.dart' show relayBackendProvider;
import 'package:dsh_app/state/agent_backend_state.dart';
import 'package:dsh_app/ui/remote/agent_engine_bar.dart' show AgentEngineBar;
import 'package:dsh_app/ui/remote/host_switcher.dart' show HostSheet;
import 'package:dsh_app/ui/shell/sessions_drawer.dart' show SessionsDrawer;
import 'package:dsh_app/webcross/integration/app_overrides.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../providers/support.dart' show settle;
import '../remote/support/fake_relay.dart';
import '../shell/golden_harness.dart' show goldenApp, loadGoldenFonts, usePhoneSurface;

void main() {
  test('Pocket disables external agent backends', () async {
    final container = ProviderContainer(overrides: webCrossAppOverrides());
    addTearDown(container.dispose);
    expect(await container.read(agentBackendsProvider.future), isNull);
  });

  testWidgets('SessionsDrawer and HostSheet omit external agent entries', (tester) async {
    await tester.runAsync(loadGoldenFonts);
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        home: Scaffold(body: SessionsDrawer(onClose: () {}, onOpen: (_) {})),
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
        overrides: [
          ...webCrossAppOverrides(),
          relayBackendProvider.overrideWithValue(FakeRelayBackend()),
        ],
      ),
    );
    await settle(tester);
    expect(find.text('外部 Agent'), findsNothing);
  });
}
