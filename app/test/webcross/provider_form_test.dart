import 'package:dsh_app/state/providers_state.dart';
import 'package:dsh_app/ui/providers/provider_form_page.dart';
import 'package:dsh_client/dsh_client.dart' show DshClient;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../plugins/support/fake_plugin_host.dart' show FakePluginCarrier;
import '../providers/support.dart';
import '../shell/golden_harness.dart' show goldenApp, loadGoldenFonts;

class _PairedCarrier extends FakePluginCarrier {
  @override
  String get kind => 'webrtc';
}

class _PairedBackend extends FakeProviderBackend implements ClientProviderBackend {
  _PairedBackend() : super(isLocal: false);

  @override
  final client = DshClient.withCarrier(_PairedCarrier());
}

Future<void> _open(
  WidgetTester tester,
  FakeProviderBackend? backend, {
  FakeProviderBackend? Function()? backendFor,
}) async {
  // Real glyph widths: the capsule's fit depends on them.
  await tester.runAsync(loadGoldenFonts);
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = const Size(780, 2800);
  tester.view.padding = const FakeViewPadding(top: 64, bottom: 48);
  tester.view.viewPadding = const FakeViewPadding(top: 64, bottom: 48);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    goldenApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProviderFormPage())),
            child: const Text('open'),
          ),
        ),
      ),
      brightness: Brightness.light,
      overrides: backendFor == null
          ? providerOverrides(backend)
          : [
              // The support helper's first override is the backend being switched.
              ...providerOverrides(backend).skip(1),
              providerBackendProvider.overrideWith((ref) => backendFor()),
            ],
    ),
  );
  await tester.tap(find.text('open'));
  await settle(tester);
}

Finder _field(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(Column)).first,
  matching: find.byType(TextField),
);

Future<void> _type(WidgetTester tester, String label, String text) async {
  await tester.enterText(_field(label), text);
  await tester.pump();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await settle(tester);
}

Future<void> _manualModel(WidgetTester tester) async {
  await _tapVisible(tester, find.text('手动添加'));
  await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'm1');
  await tester.tap(find.widgetWithText(FilledButton, '添加'));
  await settle(tester);
}

void main() {
  testWidgets('配对电脑密钥保存失败后在原有渠道重试', (tester) async {
    final backend = _PairedBackend()..storeKeyError = const ProviderFailure('密钥保存失败');
    addTearDown(backend.client.close);
    await _open(tester, backend);
    await _type(tester, 'Base URL', 'https://gw.example.com/v1');
    await _type(tester, 'API Key', 'sk-test');
    await _manualModel(tester);
    expect(find.text('请求头（可选）'), findsOneWidget);
    await tester.tap(find.text('保存'));
    await settle(tester);
    expect(find.textContaining('渠道已保存，Key 没有存上'), findsOneWidget);
    backend.storeKeyError = null;
    await tester.tap(find.text('保存'));
    await settle(tester);
    expect(backend.callNames.where((c) => c != 'read'), ['create', 'storeKey', 'update', 'storeKey']);
  });

  testWidgets('切换配对电脑后用当前连接获取模型和保存草稿', (tester) async {
    final original = _PairedBackend();
    final next = _PairedBackend();
    addTearDown(original.client.close);
    addTearDown(next.client.close);
    var active = original;
    await _open(tester, original, backendFor: () => active);
    await _type(tester, 'Base URL', 'https://gw.example.com/v1');
    await _type(tester, 'API Key', 'sk-draft');
    await _manualModel(tester);

    final container = ProviderScope.containerOf(tester.element(find.byType(ProviderFormPage)));
    active = next;
    container.invalidate(providerBackendProvider);
    await settle(tester);

    await tester.tap(find.text('获取模型'));
    await settle(tester);
    await tester.tap(find.text('保存'));
    await settle(tester);
    expect(original.callNames.where((call) => call != 'read'), isEmpty);
    expect(next.callNames.where((call) => call != 'read'), ['discover', 'create', 'storeKey']);
  });
}
