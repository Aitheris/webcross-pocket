import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dsh_app/state/artifact_files.dart';
import 'package:dsh_app/state/artifacts.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hive_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/image_snapshots.dart';
import 'package:dsh_app/state/mention_state.dart';
import 'package:dsh_app/state/providers_state.dart';
import 'package:dsh_app/state/workspace_state.dart';
import 'package:dsh_app/ui/chat/mention/mention_controller.dart';
import 'package:dsh_app/ui/chat/mention/mention_syntax.dart';
import 'package:dsh_app/ui/chat/mention/mention_text_controller.dart';
import 'package:dsh_app/ui/chat/render/markdown_image.dart';
import 'package:dsh_app/webcross/account/account_models.dart';
import 'package:dsh_app/webcross/desktop/desktop_link.dart';
import 'package:dsh_app/webcross/desktop/desktop_repository.dart';
import 'package:dsh_app/webcross/desktop/desktop_snapshot.dart';
import 'package:dsh_app/webcross/integration/app_overrides.dart';
import 'package:dsh_app/webcross/protocol/rpc_frames.dart';
import 'package:dsh_app/webcross/protocol/wire.dart';
import 'package:dsh_app/webcross/session/dsh_carrier.dart';
import 'package:dsh_app/webcross/session/workflow_mentions.dart';
import 'package:dsh_app/webcross/state/account_state.dart';
import 'package:dsh_app/webcross/state/desktop_controller.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:dsh_app/webcross/ui/session/provider_key.dart';
import 'package:flutter/material.dart' show Brightness, Scaffold;
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show TextEditingValue, TextSelection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../chat/support/harness.dart' show tinyPng;
import '../chat/support/session_sync_host.dart' show syncSnapshot, waitSync;
import '../phone/support.dart' show FixedActiveHost;
import '../shell/golden_harness.dart' show goldenApp;

const _pairedComputer = Computer(id: 'paired', name: 'Test computer', platform: 'macos');

class _FileAccount extends WebCrossAccountController {
  @override
  WebCrossAccountState build() => const WebCrossAccountState(
    signedIn: true,
    computersLoaded: true,
    computers: [_pairedComputer],
    selected: _pairedComputer,
  );
}

class _FileDesktop extends DesktopController {
  _FileDesktop(this.repository) : super(_pairedComputer);

  @override
  final DesktopRepository repository;

  @override
  DesktopState build() => const DesktopState(
    status: LinkStatus.online,
    snapshot: DesktopSnapshot(
      locked: false,
      hasHarness: true,
      assistantReady: true,
      assistantEndpoints: {r'$events', 'session/follow', 'workspaceFiles/stat', 'workspaceFiles/readBytes'},
      tasks: [],
      browsers: [],
      attentions: [],
      sessionAttentions: [],
    ),
  );
}

class _AssistantLink extends DesktopLink {
  _AssistantLink({this.onDshCall, this.followSnapshot})
    : super(
        computer: _pairedComputer,
        origin: Uri.parse('https://example.org'),
        phoneKey: 'fixture-key',
        authorize: () async => '',
        sign: (_) async => '',
        verify: (_, _, _) async => true,
      );

  final frames = StreamController<DesktopLinkEvent>.broadcast();
  final requests = <(String, Json)>[];
  final uploadChunks = <Uint8List>[];
  final Json Function(Json request)? onDshCall;
  final Json? followSnapshot;

  @override
  bool get isOpen => true;

  @override
  Stream<DesktopLinkEvent> get events => frames.stream;

  @override
  Future<PocketPacket> callBinary(String method, [Json input = const {}, Uint8List? bytes]) async {
    if (method == 'dsh.upload.chunk') {
      requests.add((method, input));
      uploadChunks.add(bytes!);
      return (value: {'offset': (input['offset'] as int) + bytes.length}, bytes: null);
    }
    final response = await call(method, input);
    if (response['ok'] != true) return (value: response, bytes: null);
    final value = {...object(response['value'])};
    final data = value.remove('data') as Uint8List;
    return (value: {'ok': true, 'value': value}, bytes: data);
  }

  @override
  Future<Json> call(String method, [Json input = const {}]) async {
    requests.add((method, input));
    if (method == 'dsh.upload.finish') {
      return {
        'ok': true,
        'value': {
          'receiptId': 'staged',
          'file': {'name': 'picked.bin', 'bytes': 262145},
        },
      };
    }
    if (method == 'dsh.stream.open') {
      frames.add(
        DesktopDshFrame({
          'type': 'item',
          'streamId': input['streamId'],
          'value': switch (input['endpoint']) {
            r'$events' => {
              'type': 'ready',
              'clientId': 'verified-phone',
              'host': {'home': '/test'},
            },
            'session/follow' when followSnapshot != null => followSnapshot!,
            _ => {'type': 'projection'},
          },
        }),
      );
    }
    if (method == 'dsh.call') {
      if (onDshCall case final respond?) return respond(input);
      return {
        'ok': true,
        'value': {'items': <Object?>[]},
      };
    }
    return {};
  }
}

class _InterruptedLink extends _AssistantLink {
  _InterruptedLink(this.failure, {this.failAt = 1, this.rpc = false, this.details})
    : super(followSnapshot: syncSnapshot(2));

  final String failure;
  final int failAt;
  final bool rpc;
  final Json? details;
  int attempts = 0;

  @override
  Future<Json> call(String method, [Json input = const {}]) async {
    if (method == 'dsh.stream.open' && input['endpoint'] == 'session/follow') {
      attempts++;
      if (failure == 'always-silent' || failure == 'silent' && attempts == failAt) {
        requests.add((method, input));
        return {};
      }
      if (attempts != failAt) return super.call(method, input);
      if (failure == 'timeout') throw TimeoutException('opening follow');
      final error = {'code': failure, 'message': 'stream interrupted', if (details != null) 'details': details};
      if (rpc) throw RemoteError.fromFrame(error);
      frames.add(DesktopDshFrame({'type': 'error', 'streamId': input['streamId'], 'error': error}));
      return {};
    }
    return super.call(method, input);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Hive times out without a snapshot and retries on the same desktop', (tester) async {
    final link = _AssistantLink();
    final client = DshClient.withCarrier(
      WebCrossDshCarrier(link, {r'$events', 'agentBackends/call', 'agentBackends/watch'}),
    );
    final scope = ProviderContainer(
      overrides: [
        ...webCrossAppOverrides(),
        activeConnectionProvider.overrideWithValue(AsyncData(HostConnection(client: client, isLocal: false))),
        hiveViewProvider(client).overrideWith((ref) {
          ref.watch(hiveWatchProvider(client));
          return Stream.value(HiveHostView.empty);
        }),
      ],
    );
    final notice = scope.listen(hiveNoticeProvider, (_, _) {});
    await tester.pump();
    final first = scope.read(hiveWatchProvider(client));
    expect(notice.read()?.message, appL10n.webCrossHiveLoading);
    await tester.pump(const Duration(seconds: 21));
    expect(notice.read()?.message, appL10n.webCrossHiveFailed);
    notice.read()!.retry!();
    await tester.pump();
    expect(scope.read(hiveWatchProvider(client)), isNot(same(first)));
    expect(notice.read()?.message, appL10n.webCrossHiveLoading);
    scope.dispose();
    await client.close();
    await link.frames.close();
  });

  test('删除桌面渠道时由电脑清理密钥，手机不重复请求删除', () async {
    final link = _AssistantLink(
      onDshCall: (_) => {
        'ok': true,
        'value': {'ns': 'llm-pi-ai', 'revision': 2, 'value': <String, Object?>{}},
      },
    );
    final client = DshClient.withCarrier(WebCrossDshCarrier(link, {'settings/mutate', 'credentials/unset'}));
    addTearDown(link.frames.close);
    addTearDown(client.close);
    const route = CustomProvider(id: 'custom-one', displayName: 'One', apiKeyEnv: 'ONE_KEY');
    final container = ProviderContainer(
      overrides: [
        providerBackendProvider.overrideWithValue(ClientProviderBackend(client, isLocal: false, hostLabel: 'Desktop')),
        customProvidersProvider.overrideWith(
          (ref) async => const ProvidersSnapshot(supported: true, revision: 1, providers: [route]),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(customProvidersProvider.future);
    await container.read(providerActionsProvider).delete(route);
    expect(link.requests.single.$2['endpoint'], 'settings/mutate');
  });

  testWidgets('渠道仅允许确认后单独删除可写的独占密钥，兼容旧桌面端', (tester) async {
    final link = _AssistantLink();
    addTearDown(link.frames.close);
    const provider = CustomProvider(id: 'custom-one', displayName: 'One', apiKeyEnv: 'ONE_KEY');
    const other = CustomProvider(id: 'custom-two', displayName: 'Two', apiKeyEnv: 'ONE_KEY');
    var deleted = false;
    Future<void> show({bool shared = false, bool supported = true, bool writable = true}) async {
      final carrier = WebCrossDshCarrier(link, {if (supported) 'credentials/unset'});
      final client = DshClient.withCarrier(carrier);
      addTearDown(client.close);
      final backend = ClientProviderBackend(client, isLocal: false, hostLabel: 'Desktop');
      await tester.pumpWidget(
        goldenApp(
          home: Scaffold(
            body: WebCrossDeleteKey(
              provider: provider,
              snapshot: ProvidersSnapshot(
                supported: true,
                providers: [provider, if (shared) other],
                credentials: {'ONE_KEY': CredentialStatus(configured: true, writable: writable)},
              ),
              onDeleted: () => deleted = true,
            ),
          ),
          brightness: Brightness.light,
          overrides: [providerBackendProvider.overrideWithValue(backend)],
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(supported: false);
    expect(find.text('删除密钥'), findsNothing);
    await show(shared: true);
    expect(find.text('删除密钥'), findsNothing);
    await show(writable: false);
    expect(find.text('删除密钥'), findsNothing);
    await show();
    await tester.tap(find.text('删除密钥'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(link.requests, isEmpty);
    await tester.tap(find.text('删除密钥'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(deleted, isTrue);
    expect(link.requests.single.$2, {
      'endpoint': 'credentials/unset',
      'args': {'ref': 'ONE_KEY'},
    });
  });

  test('桌面权限选择和普通命令使用同一接口，只在确认后发送确认参数', () async {
    final link = _AssistantLink(
      onDshCall: (_) => {
        'ok': true,
        'value': {
          'result': {'kind': 'success'},
        },
      },
    );
    final client = DshClient.withCarrier(WebCrossDshCarrier(link, {'commands/execute'}));
    addTearDown(link.frames.close);
    addTearDown(client.close);

    await client.executeCommand('s1', '/compact');
    await client.executeCommand('s1', '/permission read-only');
    await client.setPermissionPreset('s1', 'danger-full-access', confirmed: true);

    expect(link.requests.map((request) => request.$1), everyElement('dsh.call'));
    expect(link.requests.map((request) => request.$2['endpoint']), everyElement('commands/execute'));
    expect(link.requests.map((request) => request.$2['args']), [
      {'agentId': 's1', 'line': '/compact', 'submittedAttachments': []},
      {'agentId': 's1', 'line': '/permission read-only', 'submittedAttachments': []},
      {'agentId': 's1', 'line': '/permission danger-full-access', 'submittedAttachments': [], 'confirmed': true},
    ]);
  });

  test('模型发现直接调用桌面模型目录', () async {
    final link = _AssistantLink(
      onDshCall: (input) => {
        'ok': true,
        'value': {
          'routableProviders': ['fixture'],
        },
      },
    );
    final client = DshClient.withCarrier(WebCrossDshCarrier(link, {'models/catalog'}));
    addTearDown(link.frames.close);
    addTearDown(client.close);
    expect((await client.listModels()).routableProviders, contains('fixture'));
    expect(link.requests.single.$2['endpoint'], 'models/catalog');
  });

  test('桌面只声明旧模型目录时沿用上游兼容路径', () async {
    final link = _AssistantLink(
      onDshCall: (_) => {
        'ok': true,
        'value': {
          'routableProviders': ['legacy'],
        },
      },
    );
    final client = DshClient.withCarrier(WebCrossDshCarrier(link, {'session/modelCatalog'}));
    addTearDown(link.frames.close);
    addTearDown(client.close);

    expect((await client.listModels()).routableProviders, contains('legacy'));
    expect(link.requests.single.$2['endpoint'], 'session/modelCatalog');
  });

  test('工作流可在未建会话时按描述选择并按桌面格式恢复', () async {
    const workflowId = '82724df8-104c-4f98-8ac6-23c3356c7648';
    const label = '汇总 "@页" {结果}';
    final link = _AssistantLink(
      onDshCall: (input) {
        expect(input['endpoint'], 'workshop.getMentionItems');
        return {
          'ok': true,
          'value': {
            'items': [
              {'workshopId': workflowId, 'name': label, 'description': '汇总日报'},
            ],
          },
        };
      },
    );
    final client = DshClient.withCarrier(WebCrossDshCarrier(link, {'workshop.getMentionItems'}));
    final input = MentionTextController();
    final picker = MentionPickerController(
      input: input,
      source: () => null,
      sessionId: () => null,
      localSessions: () async => [],
      recents: MentionRecents(persist: false),
      workflowLookup: () => listWebCrossWorkflowMentions(client),
    );
    addTearDown(link.frames.close);
    addTearDown(client.close);
    addTearDown(input.dispose);
    addTearDown(picker.dispose);
    final loaded = Completer<void>();
    picker.addListener(() {
      if (!picker.loading && picker.items.isNotEmpty && !loaded.isCompleted) loaded.complete();
    });
    input.value = const TextEditingValue(text: '@日报', selection: TextSelection.collapsed(offset: 3));
    await loaded.future.timeout(const Duration(seconds: 1));
    expect(picker.items.single.kind, MentionKind.workflow);
    picker.pick(picker.items.single);
    expect(input.text.trim(), 'WebCross workflow: ${jsonEncode({'workshopId': workflowId, 'name': label})}');
    final restored = MentionTextController(text: '${input.text} @README.md');
    addTearDown(restored.dispose);
    expect(restored.tokens.map((token) => token.kind), [MentionKind.workflow, MentionKind.file]);
    expect(restored.tokens.first.label, label);
  });

  test('终端输入和上行关闭使用当前挂接的流标识', () async {
    final link = _AssistantLink();
    final client = DshClient.withCarrier(WebCrossDshCarrier(link, {r'$events', 'terminal/attach', 'dsh.stream.send'}));
    addTearDown(link.frames.close);
    addTearDown(client.close);
    expect(client.supportsTerminals, isTrue);
    await client.mux.ready(timeout: const Duration(seconds: 1));
    final stream = client.mux.open('terminal/attach', {'agentId': 'session', 'id': 'terminal'});
    final subscription = stream.items.listen((_) {});
    addTearDown(subscription.cancel);
    final frame = {'type': 'write', 'sequence': 1, 'data': 'echo fixture'};
    stream.send(frame);
    stream.endUplink();
    await Future<void>.delayed(Duration.zero);
    expect(link.requests.where((request) => request.$1 == 'dsh.stream.send').map((request) => request.$2), [
      {'streamId': stream.streamId, 'done': false, 'value': frame},
      {'streamId': stream.streamId, 'done': true},
    ]);
  });

  test('真实会话和桌面连接共同提供消息图片及产物预览', () async {
    const path = '/desktop/outputs/login code.png';
    final event = {
      'seq': 14,
      'time': 1,
      'type': 'assistant/message',
      'data': {
        'turn': 1,
        'step': 1,
        'message': {
          'role': 'assistant',
          'content': [
            {'type': 'text', 'text': '![二维码](<$path>)'},
          ],
        },
      },
    };
    final link = _AssistantLink(
      followSnapshot: {
        'type': 'snapshot',
        'header': {'version': 4, 'id': 'target', 'createdAt': 1, 'cwd': '/workspace', 'isSeeded': false},
        'cursor': 14,
        'records': [
          {'type': 'event', 'event': event},
        ],
        'hasMore': false,
        'assistantStream': {'revision': 0},
      },
      onDshCall: (input) {
        final args = object(input['args']);
        expect(args['workspaceFileScopeId'], 'target');
        if (args['path'] != path) {
          return {
            'ok': false,
            'error': {'code': 'workspace-file/outside-workspace', 'message': 'Outside the workspace'},
          };
        }
        final stat = {'bytes': tinyPng.length, 'version': 'v1'};
        if (input['endpoint'] == 'workspaceFiles/stat') return {'ok': true, 'value': stat};
        expect(input['endpoint'], 'workspaceFiles/readBytes');
        final range = object(object(args['options'])['range']);
        final offset = range['offset'] as int;
        final end = (offset + (range['length'] as int)).clamp(offset, tinyPng.length);
        return {
          'ok': true,
          'value': {
            ...stat,
            'offset': offset,
            'data': Uint8List.sublistView(tinyPng, offset, end),
            'eof': end == tinyPng.length,
          },
        };
      },
    );
    final root = Directory.systemTemp.createTempSync('pocket-session-file-');
    addTearDown(() => root.deleteSync(recursive: true));
    addTearDown(link.frames.close);
    const host = HostRef.webrtc('paired');
    final container = ProviderContainer.test(
      overrides: [
        ...webCrossAppOverrides(),
        activeHostProvider.overrideWith(() => FixedActiveHost(host)),
        webCrossAccountProvider.overrideWith(_FileAccount.new),
        desktopControllerProvider(_pairedComputer).overrideWith(() => _FileDesktop(DesktopRepository(link))),
        imageSnapshotsProvider.overrideWithValue(ImageSnapshots(root: () async => root)),
      ],
    );
    final chat = chatProvider('target');
    container.listen(chat, (_, _) {});
    await waitSync(() => container.read(chat.notifier).events.any((event) => event.seq == 14), '记录的二维码引用');
    final files = container.read(artifactFilesProvider);

    final inline = await ArtifactImageReader(files, turn: 1).read('target', path) as RasterImage;
    const artifact = Artifact(path: path, origin: ArtifactOrigin.linked, turn: 1, snapshotImage: true);
    final file = await files.materialize('target', artifact);
    expect((inline.provider as FileImage).file.path, file.path);
    expect(await file.readAsBytes(), tinyPng);
    expect(
      link.requests.where(
        (request) => request.$1 == 'dsh.call' && request.$2['endpoint'] == 'workspaceFiles/readBytes',
      ),
      hasLength(1),
    );

    final workspace = container.read(workspaceSourceProvider('target'))!;
    final stat = await workspace.stat(path);
    expect(stat.version, 'v1');
    expect(stat.bytes, tinyPng.length);
    final window = await workspace.readWindow(path, offset: 3, length: 4);
    expect(window.data, tinyPng.sublist(3, 7));
    expect(window.eof, isFalse);

    await expectLater(workspace.stat('/desktop/unlisted.png'), throwsA(isA<DshRemoteException>()));
  });

  test('原生文件上传逐块发送并返回目标会话的回执', () async {
    final link = _AssistantLink();
    final client = DshClient.withCarrier(WebCrossDshCarrier(link, {'dsh.upload.open'}));
    addTearDown(link.frames.close);
    addTearDown(client.close);
    final bytes = Uint8List(256 * 1024 + 1)..last = 247;
    expect(client.supportsFileUpload, isTrue);
    expect(client.supportsEndpoint('fileUploads/upload'), isFalse);
    final receipt = await client.tryStagePromptFile('target', bytes, name: 'picked.bin');
    expect(receipt?.receiptId, 'staged');
    expect(link.requests.map((r) => r.$1), [
      'dsh.upload.open',
      'dsh.upload.chunk',
      'dsh.upload.chunk',
      'dsh.upload.finish',
    ]);
    expect(link.requests.first.$2['sessionId'], 'target');
    expect(link.requests.first.$2['size'], bytes.length);
    expect(link.requests[2].$2['offset'], 256 * 1024);
    expect(link.requests[2].$2.containsKey('data'), isFalse);
    expect(link.uploadChunks.last, [247]);
  });

  test('原生发送接口将 WebRTC 图片转成回执后提交正文', () async {
    final link = _AssistantLink();
    final client = DshClient.withCarrier(WebCrossDshCarrier(link, {'dsh.upload.open', 'session/prompt'}));
    addTearDown(link.frames.close);
    addTearDown(client.close);
    final bytes = Uint8List.fromList([1, 2, 3]);
    final image = PromptImage.fromBytes(bytes, mediaType: 'image/png', name: 'photo.png');
    bytes[0] = 9;
    expect(await client.prompt('target', '查看图片', images: [image], requestId: 'request'), 'request');
    expect(link.requests.map((r) => r.$1), ['dsh.upload.open', 'dsh.upload.chunk', 'dsh.upload.finish', 'dsh.call']);
    expect(link.requests.first.$2['mediaType'], 'image/png');
    expect(link.uploadChunks.single, [1, 2, 3]);
    final request = object(object(link.requests.last.$2['args'])['request']);
    expect(request['content'], [
      {'type': 'text', 'text': '查看图片'},
      {'type': 'file', 'receiptId': 'staged'},
    ]);
  });

  test('客户端在上传或提交前拒绝子助手的附件回执', () async {
    final link = _AssistantLink();
    final client = DshClient.withCarrier(WebCrossDshCarrier(link, {'dsh.upload.open', 'session/prompt'}));
    addTearDown(link.frames.close);
    addTearDown(client.close);
    client.routeSubagent(const SubagentAddress(parentSessionId: 'parent', childSessionId: 'child'));
    await expectLater(client.uploadFile('child', [1]), throwsA(isA<DshProtocolException>()));
    await expectLater(
      client.prompt(
        'child',
        '',
        images: [
          PromptImage.fromBytes([1], mediaType: 'image/png'),
        ],
      ),
      throwsA(isA<DshProtocolException>()),
    );
    await expectLater(client.prompt('child', '', fileReceiptIds: ['staged']), throwsA(isA<DshProtocolException>()));
    expect(link.requests, isEmpty);
  });

  test('桌面重连后首次订阅暂不可用，当前会话自动恢复并重新允许发送', () async {
    final link = _InterruptedLink('assistant-unavailable', failAt: 2, details: {'retryable': true});
    addTearDown(link.frames.close);
    final container = ProviderContainer.test(
      overrides: [
        ...webCrossAppOverrides(),
        activeHostProvider.overrideWith(() => FixedActiveHost(const HostRef.webrtc('paired'))),
        webCrossAccountProvider.overrideWith(_FileAccount.new),
        desktopControllerProvider(_pairedComputer).overrideWith(() => _FileDesktop(DesktopRepository(link))),
      ],
    );
    final chat = chatProvider('S');
    container.listen(chat, (_, _) {});
    await waitSync(() => link.attempts == 1 && container.read(chat).controlReady, '首次同步');
    link.frames.add(const DesktopDshClosed());
    await waitSync(() => link.attempts == 3 && container.read(chat).controlReady, '重连同步');
    expect(container.read(chat).streamLost, isFalse);
    expect(link.requests.any((request) => request.$2['endpoint'] == 'session/prompt'), isFalse);
  });

  testWidgets('重连后会话首帧超时只重订当前流，忽略迟到快照且空闲时不重试', (tester) async {
    final link = _InterruptedLink('silent', failAt: 2);
    final client = DshClient.withCarrier(WebCrossDshCarrier(link, {r'$events', 'session/follow'}));
    final snapshots = <SessionSnapshotEvent>[];
    final watch = client.watch('S').listen((event) {
      if (event is SessionSnapshotEvent) snapshots.add(event);
    });
    await tester.pump();
    expect(snapshots, hasLength(1));
    link.frames.add(const DesktopDshClosed());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(link.attempts, 2);
    final generation = client.mux.generation;
    final id = link.requests.lastWhere((r) => r.$2['endpoint'] == 'session/follow').$2['streamId'];
    final cancels = link.requests.where((r) => r.$1 == 'dsh.stream.cancel' && r.$2['streamId'] == id);
    await tester.pump(const Duration(seconds: 8));
    expect(cancels, isEmpty);
    await tester.pump(const Duration(seconds: 2));
    expect(cancels, hasLength(1));
    await tester.pump(const Duration(seconds: 1));
    expect(link.attempts, 3);
    expect(snapshots, hasLength(2));
    link.frames.add(DesktopDshFrame({'type': 'item', 'streamId': id, 'value': syncSnapshot(1)}));
    await tester.pump(const Duration(minutes: 11));
    expect(snapshots, hasLength(2));
    expect(link.attempts, 3);
    expect(client.mux.generation, same(generation));
    expect(link.requests.any((r) => r.$2['endpoint'] == 'session/prompt'), isFalse);
    await tester.runAsync(watch.cancel);
    await tester.runAsync(client.close);
    await tester.runAsync(link.frames.close);
  });

  testWidgets('连续缺少会话首帧时沿用上游重试上限', (tester) async {
    final link = _InterruptedLink('always-silent');
    final client = DshClient.withCarrier(WebCrossDshCarrier(link, {r'$events', 'session/follow'}));
    final errors = <Object>[];
    client.watch('S').listen((_) {}, onError: errors.add);
    await tester.pump();
    await tester.pump(const Duration(minutes: 2));
    expect(link.attempts, 6);
    expect(errors.single, isA<DshRemoteException>().having((e) => e.code, 'code', 'pocket/session-snapshot-timeout'));
    expect(link.requests.where((r) => r.$1 == 'dsh.stream.cancel'), hasLength(6));
    expect(client.mux.state, DshConnectionState.connected);
    await tester.runAsync(client.close);
    await tester.runAsync(link.frames.close);
  });

  testWidgets('主动取消或关闭连接后不再触发会话首帧超时', (tester) async {
    final link = _InterruptedLink('always-silent');
    final carrier = WebCrossDshCarrier(link, {'session/follow'});
    final mux = await carrier.openLink(const MuxOptions());
    mux.start(onFrame: (_) => fail('收到已取消的会话帧'), onLost: (_, _) => fail('连接意外中断'));
    for (final id in ['a', 'b']) {
      mux.open(id, 'session/follow', {'args': <String, Object?>{}});
    }
    mux.cancel('a');
    await tester.runAsync(() => mux.close(1000, 'done'));
    await tester.pump(const Duration(seconds: 15));
    expect(link.requests.where((r) => r.$1 == 'dsh.stream.cancel').map((r) => r.$2['streamId']), ['a', 'b']);
    await tester.runAsync(link.frames.close);
  });

  for (final rpc in [true, false]) {
    final channel = rpc ? '请求拒绝' : '流错误';
    for (final (code, details) in <(String, Json?)>[
      ('desktop-busy', {'retryable': true}),
      ('assistant-unavailable', null),
      ('assistant-unavailable', {'retryable': false, 'reason': 'stopped'}),
      ('session/format-unsupported', null),
      ('request-failed', null),
      ('pocket/packet-too-large', null),
    ]) {
      test('会话订阅保留$channel 的错误信息并遵循重试标记 $code $details', () async {
        final link = _InterruptedLink(code, rpc: rpc, details: details);
        final client = DshClient.withCarrier(WebCrossDshCarrier(link, {r'$events', 'session/follow'}));
        addTearDown(link.frames.close);
        addTearDown(client.close);
        final snapshot = client.watch('S').firstWhere((event) => event is SessionSnapshotEvent);
        if (details?['retryable'] == true) {
          expect(await snapshot.timeout(const Duration(seconds: 4)), isA<SessionSnapshotEvent>());
          expect(link.attempts, 2);
        } else {
          await expectLater(
            snapshot,
            throwsA(
              isA<DshRemoteException>()
                  .having((e) => e.code, 'code', code)
                  .having((e) => e.message, 'message', 'stream interrupted')
                  .having((e) => e.details, 'details', details ?? const {}),
            ),
          );
          expect(link.attempts, 1);
        }
        expect(link.requests.any((request) => request.$2['endpoint'] == 'session/prompt'), isFalse);
      });
    }
  }

  test('会话订阅打开超时后自动恢复', () async {
    final link = _InterruptedLink('timeout');
    final client = DshClient.withCarrier(WebCrossDshCarrier(link, {r'$events', 'session/follow'}));
    addTearDown(link.frames.close);
    addTearDown(client.close);
    final snapshot = client.watch('S').firstWhere((event) => event is SessionSnapshotEvent);
    expect(await snapshot.timeout(const Duration(seconds: 4)), isA<SessionSnapshotEvent>());
    expect(link.attempts, 2);
  });

  test('普通请求保留桌面拒绝原因', () async {
    const details = {'retryable': true, 'limit': 8};
    final link = _AssistantLink(
      onDshCall: (_) => throw RemoteError.fromFrame({'code': 'desktop-busy', 'message': 'busy', 'details': details}),
    );
    addTearDown(link.frames.close);
    final carrier = WebCrossDshCarrier(link, {'session/list'});
    final result = await carrier.call('session/list', {}) as RpcError;
    expect(result.error.code, 'desktop-busy');
    expect(result.error.message, 'busy');
    expect(result.error.details, details);
  });

  test('原生客户端通过已验证的桌面连接读取会话并收取、关闭事件流', () async {
    final link = _AssistantLink();
    final client = DshClient.withCarrier(WebCrossDshCarrier(link, {r'$events', 'session/control', 'session/list'}));
    addTearDown(link.frames.close);
    addTearDown(client.close);

    final generation = await client.mux.ready(timeout: const Duration(seconds: 1));
    expect(generation.clientId, 'verified-phone');
    expect(await client.listSessions(), isEmpty);
    expect(client.supportsEndpoint('fileUploads/upload'), isFalse);

    final stream = client.mux.open('session/control', const {});
    expect(await stream.items.first, {'type': 'projection'});
    await stream.cancel();
    await Future<void>.delayed(Duration.zero);
    expect(link.requests.any((request) => request.$1 == 'dsh.stream.cancel'), isTrue);
  });
}
