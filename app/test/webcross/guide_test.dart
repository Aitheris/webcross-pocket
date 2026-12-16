import 'dart:convert';
import 'dart:io';

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/ask_ai.dart';
import 'package:dsh_app/state/compose_inbox.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/remote/remote_screen.dart';
import 'package:dsh_app/ui/settings/settings_screen.dart';
import 'package:dsh_app/webcross/integration/app_overrides.dart';
import 'package:dsh_app/webcross/integration/guide.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../phone/support.dart' show FixedActiveHost;
import '../plugins/support/fake_plugin_host.dart';
import '../shell/golden_harness.dart';

class _UploadFakeCarrier extends FakePluginCarrier {
  @override
  bool allowsEndpoint(String endpoint) => endpoint == 'fileUploads/upload' || super.allowsEndpoint(endpoint);
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('WebCross 专属说明文档文件与 pubspec 声明齐全', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('- assets/webcross/guide/'));

    for (final slug in ['overview', 'remote', 'settings']) {
      for (final english in [false, true]) {
        final topic = switch (slug) {
          'overview' => AskAiTopic.overview,
          'remote' => AskAiTopic.remote,
          'settings' => AskAiTopic.fullAccess,
          _ => null,
        };
        final target = resolveWebCrossGuideTarget(topic?.guidePage ?? freeQuestionGuidePage, english: english, topic: topic);
        expect(target.filename, 'webcross-guide-$slug.md');
        final file = File(target.asset);
        expect(file.existsSync(), isTrue, reason: target.asset);
        final content = file.readAsStringSync();
        expect(content, contains(english ? 'Allow mobile access' : '允许移动设备访问'), reason: target.asset);
        expect(content, contains(english ? 'Take over' : '接管连接'), reason: target.asset);
        expect(content, contains('dshgo://open/remote'), reason: target.asset);
        final obsolete = RegExp(
          r'扫码配对|解除配对|配对二维码|已隐藏|本机引擎|DSH Remote|WebRTC|scan to pair|unpair|hidden|upstream',
          caseSensitive: false,
        );
        expect(content, isNot(matches(obsolete)), reason: target.asset);
      }
    }
  });

  test('未专门重写的主题回退到原使用说明', () {
    for (final topic in [AskAiTopic.plugins, AskAiTopic.allowForChat, AskAiTopic.phoneControl]) {
      final target = resolveWebCrossGuideTarget(topic.guidePage, english: false, topic: topic);
      expect(target.asset, startsWith('assets/skills/dsh-go-guide/'));
      expect(target.filename, startsWith('dsh-go-guide-'));
    }
  });

  test('自由提问在 Pocket 覆盖下映射到 WebCross 设置文档', () async {
    final container = ProviderContainer(overrides: webCrossAppOverrides());
    addTearDown(container.dispose);

    final resolver = container.read(guideTargetResolverProvider);
    final request = await askAiQuestionRequest(
      '怎么连接桌面端',
      freeQuestionGuidePage,
      route: GuideRoute.attachment,
      read: (asset) => rootBundle.loadString(asset, cache: false),
      english: false,
      resolveTarget: resolver,
    );

    expect(request.attachments.single.name, 'webcross-guide-settings.md');
    expect(utf8.decode(request.attachments.single.bytes), contains('WebCross 设置与权限说明'));
  });

  testWidgets('设置 › 使用帮助 在已连接 WebRTC 电脑时附带 webcross-guide-overview.md', (tester) async {
    usePhoneSurface(tester);
    final client = DshClient.withCarrier(_UploadFakeCarrier());
    addTearDown(client.close);
    const host = HostRef.webrtc('pc-1', name: 'Office Mac');

    await tester.pumpWidget(
      goldenApp(
        home: const SettingsScreen(),
        brightness: Brightness.light,
        overrides: [
          ...webCrossAppOverrides(),
          activeHostProvider.overrideWith(() => FixedActiveHost(host)),
          activeConnectionProvider.overrideWithValue(
            AsyncData(HostConnection(client: client, isLocal: false, kind: HostKind.webrtc, hostId: 'pc-1', name: 'Office Mac')),
          ),
          settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('使用帮助'), 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('settings-ask-ai'));
    await Scrollable.ensureVisible(tester.element(row), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();

    final request = _container(tester).read(composeInboxProvider).single;
    expect(request.attachments.single.name, 'webcross-guide-overview.md');
    final content = utf8.decode(request.attachments.single.bytes);
    expect(content, contains('WebCross App 使用说明'));
    expect(content, contains('允许移动设备访问'));
    expect(content, contains('网页操控'));
    expect(request.note, isNull);
  });

  testWidgets('本机引擎不可用且未选择电脑时，使用帮助不会生成 /dsh-go-guide', (tester) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        home: const SettingsScreen(),
        brightness: Brightness.light,
        overrides: [
          ...webCrossAppOverrides(),
          activeHostProvider.overrideWith(() => FixedActiveHost(HostRef.local)),
          activeConnectionProvider.overrideWithValue(const AsyncData(null)),
          settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('使用帮助'), 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('settings-ask-ai'));
    await Scrollable.ensureVisible(tester.element(row), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();

    final request = _container(tester).read(composeInboxProvider).single;
    expect(request.text, isNot(startsWith('/dsh-go-guide')));
    expect(request.attachments, isEmpty);
    expect(request.note, appL10n.askAiNoGuide);
  });

  testWidgets('远程主机页问 AI 附带 webcross-guide-remote.md', (tester) async {
    usePhoneSurface(tester);
    final client = DshClient.withCarrier(_UploadFakeCarrier());
    addTearDown(client.close);
    const host = HostRef.webrtc('pc-1', name: 'Office Mac');

    await tester.pumpWidget(
      goldenApp(
        home: const RemoteScreen(),
        brightness: Brightness.light,
        overrides: [
          ...webCrossAppOverrides(),
          activeHostProvider.overrideWith(() => FixedActiveHost(host)),
          activeConnectionProvider.overrideWithValue(
            AsyncData(HostConnection(client: client, isLocal: false, kind: HostKind.webrtc, hostId: 'pc-1', name: 'Office Mac')),
          ),
          settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('问 AI'));
    await tester.pumpAndSettle();

    final request = _container(tester).read(composeInboxProvider).single;
    expect(request.attachments.single.name, 'webcross-guide-remote.md');
    expect(utf8.decode(request.attachments.single.bytes), contains('连接电脑与远程主机'));
  });
}
