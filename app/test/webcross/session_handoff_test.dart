import 'dart:convert';

import 'package:dsh_app/secrets/secure_storage.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/draft_store.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/state/workspaces_state.dart';
import 'package:dsh_app/webcross/account/account_models.dart';
import 'package:dsh_app/webcross/account/account_repository.dart';
import 'package:dsh_app/webcross/state/account_state.dart';
import 'package:dsh_app/webcross/state/session_handoff_state.dart';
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

const _computer = Computer(id: 'computer', name: '测试电脑', platform: 'macos');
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

class _BrowserSessionCarrier extends _SessionCarrier {
  _BrowserSessionCarrier(this.hasBlank) : super(true);

  final bool hasBlank;
  String? adopted;

  @override
  Future<RpcResult> call(String endpoint, Map<String, Object?> args, {Duration? timeout}) async {
    if (endpoint == 'session/list') {
      return RpcOk({
        'items': [
          {
            'sessionId': 'review',
            'blank': true,
            'projections': {
              'kind': 'cached',
              'values': {'agentPreset': 'webcross-workflow-review'},
            },
          },
          {'sessionId': 'draft', 'blank': true},
          {'sessionId': 'archived', 'blank': true},
          if (hasBlank) {'sessionId': _session, 'blank': true},
        ],
      });
    }
    expect(endpoint, 'session/create');
    expect(args['request'], {'workspaceId': 'workspace', 'sessionId': _session});
    adopted = _session;
    return const RpcOk({'sessionId': _session});
  }
}

class _BrowserWorkspace extends WorkspacesController {
  @override
  WorkspacesState build() => const WorkspacesState(
    status: WorkspacesStatus.ready,
    archivedSessionIds: ['archived'],
    workspaces: [
      Workspace(
        workspaceId: 'workspace',
        title: '',
        path: '/workspace',
        sessionIds: ['review', 'draft', 'archived', _session],
      ),
    ],
  );
}

class _BrowserDrafts extends DraftStore {
  @override
  DraftState build() => DraftState(
    loaded: true,
    drafts: {'draft': ChatDraft(text: '待发送', updatedAt: DateTime(2026))},
  );
}

class _BrowserConnection extends RemoteConnectionController {
  _BrowserConnection(this.connection) : super(_linked);

  final HostConnection connection;

  @override
  Future<HostConnection?> build() async => connection;
}

class _NewBrowserSession extends SessionsController {
  int creations = 0;

  @override
  Future<List<SessionSummary>> build() async => const [];

  @override
  Future<String> createForConnection(
    HostConnection conn, {
    required bool Function() isCurrent,
    bool autoApprove = true,
    String? agentPreset,
    PresetFallback? onPresetFallback,
  }) async {
    expect(isCurrent(), isTrue);
    creations++;
    return 'new-session';
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  for (final hasBlank in [true, false]) {
    test(hasBlank ? '浏览器入口接管工作区内无草稿的新会话' : '只有草稿或归档会话时创建新会话', () async {
      final carrier = _BrowserSessionCarrier(hasBlank);
      final client = DshClient.withCarrier(carrier);
      final connection = HostConnection(client: client, isLocal: false, kind: _linked.kind, hostId: _linked.id);
      final sessions = _NewBrowserSession();
      final container = ProviderContainer(
        overrides: [
          activeHostProvider.overrideWith(() => FixedActiveHost(_linked)),
          remoteConnectionProvider(_linked).overrideWith(() => _BrowserConnection(connection)),
          workspacesProvider.overrideWith(_BrowserWorkspace.new),
          draftStoreProvider.overrideWith(_BrowserDrafts.new),
          sessionsProvider.overrideWith(() => sessions),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(client.close);
      final selected = await container.read(webCrossBrowserSessionProvider)(_computer, () => true);
      expect(selected, hasBlank ? _session : 'new-session');
      expect(carrier.adopted, hasBlank ? _session : null);
      expect(sessions.creations, hasBlank ? 0 : 1);
    });
  }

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
