import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/ui/chat/new_chat_options.dart';
import 'package:dsh_app/ui/features/agent_presets_page.dart';
import 'package:dsh_app/ui/theme/app_icons.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/support/harness.dart' show pumpFrames, testApp, usePhoneView;
import '../plugins/support/fake_plugin_host.dart';
import '../support/test_fonts.dart';

class _PairedPresetCarrier extends FakePluginCarrier {
  @override
  bool allowsEndpoint(String endpoint) => endpoint == 'agentPresets/list';
}

Future<void> _openPresets(WidgetTester tester, DshClient client) async {
  usePhoneView(tester);
  await tester.pumpWidget(
    testApp(
      const AgentPresetsPage(),
      overrides: [activeConnectionProvider.overrideWithValue(AsyncData(fakeHost(client)))],
    ),
  );
  await pumpFrames(tester, 8);
}

void main() {
  setUpAll(loadTestFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('蜂巢接口可用时新对话仅展示可选预设，不提供智能体切换', (tester) async {
    final carrier = FakePluginCarrier(allowInstall: true);
    final client = DshClient.withCarrier(carrier);
    addTearDown(client.close);
    expect(client.canReachAgentBackends, isTrue);
    carrier.handlers['agentPresets/list'] = (_) => {
      'presets': [
        {'id': 'standard', 'order': 1, 'isDefault': true},
        {'id': 'ptc', 'order': 2},
      ],
    };
    await tester.pumpWidget(
      testApp(
        const Scaffold(body: NewChatOptions()),
        overrides: [activeConnectionProvider.overrideWithValue(AsyncData(fakeHost(client)))],
      ),
    );
    await pumpFrames(tester, 8);
    expect(find.byKey(const ValueKey('new-chat-engine')), findsNothing);
    expect(find.byKey(const ValueKey('new-chat-preset')), findsOneWidget);
  });

  testWidgets('Agent 预设: read and set the default without enabling the creator', (tester) async {
    final restricted = FakePluginCarrier(allowInstall: false);
    final paired = DshClient.withCarrier(restricted);
    addTearDown(paired.close);
    restricted.handlers['agentPresets/list'] = (_) => {
      'presets': [
        {'id': 'standard', 'order': 1, 'isDefault': true},
        {'id': 'ptc', 'order': 2, 'isDefault': false},
        {'id': 'cordis', 'order': 3},
      ],
    };
    restricted.handlers['agentPresets/read'] = (_) => {'agentPreset': 'ptc', 'content': '- id: fixture'};
    restricted.handlers['settings/describe'] = (_) => {
      'writable': true,
      'namespaces': [
        {'ns': 'agent-preset-registry', 'value': <String, Object?>{}, 'revision': 1},
      ],
    };
    restricted.handlers['settings/update'] = (args) => {
      'ns': 'agent-preset-registry',
      'value': args['patch'],
      'revision': 2,
    };
    await _openPresets(tester, paired);
    expect(find.text('标准模式'), findsOneWidget);
    expect(find.text('新对话默认'), findsOneWidget);
    await tester.tap(find.text('PTC 模式'));
    await tester.pumpAndSettle();
    expect(find.text('复制为新预设'), findsNothing);
    await tester.tap(find.text('查看配置'));
    await tester.pumpAndSettle();
    final document = find.text('- id: fixture');
    expect(document, findsOneWidget);
    expect(restricted.argsOf('agentPresets/read').single, {'agentPreset': 'ptc'});
    Navigator.of(tester.element(document)).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('PTC 模式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设为新对话默认'));
    await tester.pumpAndSettle();
    expect(restricted.argsOf('settings/update').single, {
      'ns': 'agent-preset-registry',
      'patch': {'selectedDefault': 'ptc'},
      'expectedRevision': 1,
    });
  });

  testWidgets('聊天模式显示中文名称、描述与专属图标且不按自定义预设处理', (tester) async {
    final carrier = FakePluginCarrier();
    final client = DshClient.withCarrier(carrier);
    addTearDown(client.close);
    carrier.handlers['agentPresets/list'] = (_) => {
      'presets': [
        {'id': 'standard', 'order': 1, 'isDefault': true},
        {'id': 'chat', 'order': 2},
      ],
    };
    const title = '聊天模式';
    const description = '日常问答与联网搜索，不读写文件或运行命令';
    await _openPresets(tester, client);
    expect(find.text(title), findsOneWidget);
    expect(find.text(description), findsOneWidget);
    expect(find.byIcon(AppIcons.presetChat), findsOneWidget);
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    expect(find.text(description), findsNWidgets(2));
    expect(carrier.argsOf('pluginManager/listBundles'), isEmpty);
  });

  testWidgets('工作流审阅的列表与无操作弹层使用中文说明', (tester) async {
    final carrier = _PairedPresetCarrier();
    final client = DshClient.withCarrier(carrier);
    addTearDown(client.close);
    carrier.handlers['agentPresets/list'] = (_) => {
      'presets': [
        {'id': 'webcross-workflow-review', 'name': 'WebCross workflow review'},
      ],
    };
    const title = '工作流审阅';
    const description = '以只读方式审阅已保存的 WebCross 工作流，检查步骤和潜在问题。';
    await _openPresets(tester, client);
    expect(find.text(description), findsOneWidget);
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    expect(find.text(description), findsNWidgets(2));
    expect(find.text('WebCross workflow review'), findsNothing);
    expect(find.text('设为新对话默认'), findsNothing);
  });
}
