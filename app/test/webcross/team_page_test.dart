import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/models_state.dart';
import 'package:dsh_app/state/plugins_state.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/ui/agents/team_page.dart';
import 'package:dsh_app/ui/common/list_page_row.dart' show ListPageCard;
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../agents/support.dart';
import '../chat/support/harness.dart' show FixedSession, fakeConnection, testCatalog;
import '../providers/support.dart' show settle;
import '../shell/golden_harness.dart' show goldenApp, usePhoneSurface;

void main() {
  testWidgets('空团队显示提示，不渲染列表卡片', (tester) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        home: const TeamPage(),
        brightness: Brightness.light,
        overrides: [
          activeConnectionProvider.overrideWithValue(AsyncData<HostConnection?>(fakeConnection)),
          currentSessionProvider.overrideWith(() => FixedSession(parentId)),
          modelCatalogProvider.overrideWith((ref) async => testCatalog),
          localSafeModeProvider.overrideWithValue(false),
          ...agentsOverrides(sampleAgentSessions(withTeam: true), team: TeamSnapshot.empty, messages: sampleMessages()),
        ],
      ),
    );
    await settle(tester);
    expect(find.text('在对话里请 AI 组建团队'), findsOneWidget);
    expect(find.byType(ListPageCard), findsNothing);
  });
}
