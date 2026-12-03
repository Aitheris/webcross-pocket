import 'dart:convert';

import 'package:dsh_app/secrets/secure_storage.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/webcross/account/account_models.dart';
import 'package:dsh_app/webcross/account/account_repository.dart';
import 'package:dsh_app/webcross/state/account_state.dart';
import 'package:dsh_app/webcross/ui/session/session_handoff.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../phone/support.dart' show FixedActiveHost;
import '../shell/golden_harness.dart';

const _computer = Computer(id: 'computer', name: '测试电脑', platform: 'macos', key: '');
const _linked = HostRef.webrtc('computer');
const _session = 'original-session';

class _SessionCarrier extends DshCarrier {
  _SessionCarrier(this.exists);

  final bool exists;
  final calls = <String>[];

  @override
  String get kind => 'test';

  @override
  DshTracer? get tracer => null;

  @override
  Future<RpcResult> call(String endpoint, Map<String, Object?> args, {Duration? timeout}) async {
    calls.add(endpoint);
    expect(endpoint, 'session/projections');
    expect(args, {
      'request': {'sessionId': _session},
    });
    return RpcOk(
      exists
          ? {
              'asOfSeq': 12,
              'values': {'title': '原对话'},
            }
          : null,
    );
  }

  @override
  Future<DshMuxLink> openLink(MuxOptions options) => throw UnimplementedError();

  @override
  Future<void> close() async {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  for (final (caseName, active, connected, exists, canOpen) in [
    ('同一主机有原对话', _linked, _linked, true, true),
    ('当前选中另一台主机', const HostRef.ssh('other'), const HostRef.ssh('other'), true, false),
    ('连接回退到了本机', _linked, HostRef.local, true, false),
    ('同一主机没有原对话', _linked, _linked, false, false),
  ]) {
    testWidgets(caseName, (tester) async {
      final transport = _SessionCarrier(exists);
      final client = DshClient.withCarrier(transport);
      addTearDown(client.close);
      final accountHttp = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'accessToken': 'test-access',
            'refreshToken': 'test-refresh',
            'expiresIn': 3600,
            'account': {'id': 'test'},
          }),
          200,
        ),
      );
      addTearDown(accountHttp.close);
      final repository = WebCrossAccountRepository(
        origin: Uri.parse('https://account.webcross.ai'),
        os: 'android',
        language: () => 'zh',
        storage: const AppSecureStorage(FlutterSecureStorage()),
        client: accountHttp,
      );
      await tester.runAsync(() async {
        await repository.initialize();
        await repository.login('fixture@example.org', 'test-password');
      });

      final home = Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => const Scaffold(
                  body: WebCrossChatLink(computer: _computer, sessionId: _session),
                ),
              ),
            ),
            child: const Text('原生首页'),
          ),
        ),
      );
      await tester.pumpWidget(
        goldenApp(
          home: home,
          brightness: Brightness.light,
          overrides: [
            activeHostProvider.overrideWith(() => FixedActiveHost(active)),
            activeConnectionProvider.overrideWithValue(
              AsyncData(
                HostConnection(client: client, isLocal: connected.isLocal, kind: connected.kind, hostId: connected.id),
              ),
            ),
            webCrossAccountRepositoryProvider.overrideWithValue(repository),
          ],
        ),
      );
      await tester.tap(find.text('原生首页'));
      await tester.pumpAndSettle();
      final link = find.text('打开对话');
      expect(link, canOpen ? findsOneWidget : findsNothing);
      expect(transport.calls.length, active == _linked && connected == _linked ? 1 : 0);
      if (canOpen) {
        await tester.tap(link);
        await tester.pumpAndSettle();
        expect(find.text('原生首页'), findsOneWidget);
        final container = ProviderScope.containerOf(tester.element(find.text('原生首页')), listen: false);
        expect(container.read(currentSessionProvider), _session);
      }
    });
  }
}
