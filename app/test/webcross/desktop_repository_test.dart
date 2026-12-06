import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dsh_app/webcross/account/account_models.dart';
import 'package:dsh_app/webcross/desktop/desktop_link.dart';
import 'package:dsh_app/webcross/desktop/desktop_repository.dart';
import 'package:dsh_app/webcross/desktop/task_models.dart';
import 'package:dsh_app/webcross/protocol/rpc_frames.dart';
import 'package:dsh_app/webcross/protocol/wire.dart';
import 'package:flutter_test/flutter_test.dart';

const _task = 'dsh-1';

class _RecordingLink extends DesktopLink {
  _RecordingLink(this.responses, {this.binaryResponses = const {}})
    : super(
        computer: const Computer(id: 'fixture', name: '测试电脑', platform: 'macos', key: ''),
        origin: Uri.parse('https://example.org'),
        authorize: () async => '',
        sign: (_) async => '',
        verify: (_, _, _) async => true,
      );

  final Map<String, Json Function(Json)> responses;
  final Map<String, PocketPacket Function(Json)> binaryResponses;
  final requests = <List<Object?>>[];

  @override
  Future<Json> call(String method, [Json input = const {}]) async {
    requests.add([method, input]);
    return responses[method]?.call(input) ?? const {};
  }

  @override
  Future<PocketPacket> callBinary(String method, [Json input = const {}, Uint8List? bytes]) async {
    requests.add([method, input]);
    return binaryResponses[method]!(input);
  }
}

void main() {
  test('requests approval without a connection ID and responds to signaling heartbeats', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final socketFuture = server.first.then((request) {
      expect(request.uri.queryParameters['device'], 'phone');
      expect(request.headers.value(HttpHeaders.authorizationHeader), 'Bearer test-token');
      return WebSocketTransformer.upgrade(request);
    });
    final link = DesktopLink(
      computer: const Computer(id: 'fixture', name: 'Test desktop', platform: 'macos', key: ''),
      origin: Uri.parse('http://127.0.0.1:${server.port}'),
      authorize: () async => 'Bearer test-token',
      sign: (_) async => '',
      verify: (_, _, _) async => true,
    );
    addTearDown(link.close);
    final opened = expectLater(link.open(), throwsA(DesktopLinkFailure.offline));
    final socket = await socketFuture;
    final replies = StreamIterator(socket.cast<String>().map(decode));
    addTearDown(replies.cancel);

    socket.add(jsonEncode({'type': 'ready', 'iceServers': []}));
    expect(await replies.moveNext(), isTrue);
    expect(replies.current, {'type': 'connect', 'bindingId': 'fixture'});
    socket.add(jsonEncode({'type': 'heartbeat.ping', 'sequence': 4}));
    expect(await replies.moveNext(), isTrue);
    expect(replies.current, {'type': 'heartbeat.pong', 'sequence': 4});
    socket.add(jsonEncode({'type': 'offline', 'bindingId': 'fixture'}));

    await opened;
  });

  test('中转未授权时停止连接，不发起直连协商', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final accepted = server.first.then((request) => WebSocketTransformer.upgrade(request));
    final link = DesktopLink(
      computer: const Computer(id: 'fixture', name: 'Test desktop', platform: 'macos', key: ''),
      origin: Uri.parse('http://127.0.0.1:${server.port}'),
      authorize: () async => 'Bearer test-token',
      sign: (_) async => '',
      verify: (_, _, _) async => false,
      route: DesktopRoute.relay,
    );
    addTearDown(link.close);
    final opened = expectLater(link.open(), throwsA(DesktopLinkFailure.relayDisabled));
    final socket = await accepted;
    socket.add(jsonEncode({'type': 'ready', 'iceServers': []}));
    final messages = StreamIterator(socket.cast<String>().map(decode));
    addTearDown(messages.cancel);
    expect(await messages.moveNext(), isTrue);
    expect(messages.current, {'type': 'relay', 'bindingId': 'fixture'});
    socket.add(jsonEncode({'type': 'relay.disabled', 'bindingId': 'fixture'}));
    await opened;
    expect(link.isOpen, isFalse);
  });

  test('会话附件按标识打开，取消后不再请求下一个块', () async {
    final link = _RecordingLink(
      {
        'files.open': (_) => {'id': 'preview', 'bytes': 4, 'chunkBytes': 2, 'name': 'report.txt'},
      },
      binaryResponses: {
        'files.read': (_) => (value: {'offset': 0}, bytes: Uint8List.fromList([1, 2])),
      },
    );
    final file = await DesktopRepository(link).openAttachment('session', 'stored');
    await for (final chunk in file.read()) {
      expect(chunk, [1, 2]);
      await file.close();
    }
    expect(link.requests.first.last, {'sessionId': 'session', 'attachmentId': 'stored'});
    expect(link.requests.map((item) => item.first), ['files.open', 'files.read', 'files.close']);
  });

  test('任务局部刷新保留浏览器、暂停和会话状态', () async {
    final link = _RecordingLink({
      'state.open': (input) {
        if (input.containsKey('sections')) {
          return {
            'locked': false,
            'tasks': <Object>[],
            'revisions': {'tasks': 3},
          };
        }
        return {
          'locked': false,
          'hasHarness': true,
          'assistantReady': true,
          'assistantEndpoints': ['session/list'],
          'revisions': {'tasks': 2, 'browsers': 4},
          'tasks': <Object>[],
          'browsers': [
            {
              'fleetId': 'browser',
              'name': 'Browser',
              'state': 'online',
              'canOpen': false,
              'canClose': true,
              'pagesReady': true,
              'pages': <Object>[],
            },
          ],
          'attentions': <Object>[],
          'sessionAttentions': <Object>[],
        };
      },
    });
    final repository = DesktopRepository(link);
    final first = await repository.snapshot();
    final updated = await repository.snapshot(sections: {'tasks'}, previous: first);
    expect(updated.browsers, same(first.browsers));
    expect(updated.attentions, same(first.attentions));
    expect(updated.hasHarness, isTrue);
    expect(updated.assistantReady, isTrue);
    expect(updated.assistantEndpoints, same(first.assistantEndpoints));
    expect(updated.taskRevision, 3);
    expect(updated.browserRevision, 4);
    expect(link.requests.last, [
      'state.open',
      {
        'sections': ['tasks'],
      },
    ]);
  });

  test('任务和子步骤分页使用同一桌面快照', () async {
    final link = _RecordingLink({
      'tasks.detail': (input) => {
        'currentTask': {
          'taskId': _task,
          'title': '整理页面',
          'status': 'running',
          'updatedAt': 100,
          'progress': {'actionCount': 4},
        },
        'sessionId': 'original-session',
        'items': [
          {
            'kind': 'call',
            'timestamp': 100,
            'call': {'kind': 'action', 'status': 'running', 'action': 'Page.observe', 'id': 17, 'childCount': 1},
          },
        ],
        'execution': {'page': object(input['execution'])['page'], 'totalPages': 3, 'snapshot': 90},
        'result': {'summary': '结果', 'artifacts': <Object>[]},
      },
    });
    final repository = DesktopRepository(link);
    final first = await repository.taskExecutionPage(_task, locale: 'zh');
    final step = first.items.single as TimelineCall;
    final older = await repository.taskExecutionPage(_task, locale: 'zh', page: 2, snapshot: first.execution!.snapshot);
    await repository.taskExecutionPage(_task, locale: 'zh', parentId: step.id, snapshot: first.execution!.snapshot);
    expect(first.sessionId, 'original-session');
    expect(first.currentTask.status, TaskStatus.running);
    expect(first.append(older).execution?.page, 2);
    expect(link.requests, [
      [
        'tasks.detail',
        {
          'taskId': _task,
          'locale': 'zh',
          'execution': {'order': 'desc', 'page': 1},
        },
      ],
      [
        'tasks.detail',
        {
          'taskId': _task,
          'locale': 'zh',
          'execution': {'order': 'desc', 'page': 2, 'snapshot': 90},
        },
      ],
      [
        'tasks.detail',
        {
          'taskId': _task,
          'locale': 'zh',
          'execution': {'order': 'desc', 'page': 1, 'parentId': 17, 'snapshot': 90},
        },
      ],
    ]);
  });

  test('产物按服务端规定的偏移分块读取并释放句柄', () async {
    final link = _RecordingLink(
      {
        'files.open': (_) => {'id': 'download', 'bytes': 3, 'chunkBytes': 2, 'name': 'report.txt'},
      },
      binaryResponses: {
        'files.read': (request) =>
            (value: {'offset': request['offset']}, bytes: Uint8List.fromList(request['offset'] == 0 ? [1, 2] : [3])),
      },
    );
    final repository = DesktopRepository(link);
    final file = await repository.openFile(_task, 7);
    expect(await file.read().expand((chunk) => chunk).toList(), [1, 2, 3]);
    await file.close();
    await file.close();
    expect(link.requests, [
      [
        'files.open',
        {'taskId': _task, 'fileId': 7},
      ],
      [
        'files.read',
        {'id': 'download', 'offset': 0},
      ],
      [
        'files.read',
        {'id': 'download', 'offset': 2},
      ],
      [
        'files.close',
        {'id': 'download'},
      ],
    ]);
  });

  test('静态快照从二进制负载读取', () async {
    final repository = DesktopRepository(
      _RecordingLink(
        {},
        binaryResponses: {
          'preview.snapshot': (_) =>
              (value: {'state': 'available', 'capturedAt': 123}, bytes: Uint8List.fromList([255, 216, 255, 217])),
        },
      ),
    );
    final frame = await repository.preview('browser', 'page');
    expect(frame?.capturedAt.millisecondsSinceEpoch, 123);
    expect(frame?.jpeg, [255, 216, 255, 217]);
  });
}
