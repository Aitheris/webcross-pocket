import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dsh_app/webcross/account/account_models.dart';
import 'package:dsh_app/webcross/desktop/browser_models.dart';
import 'package:dsh_app/webcross/desktop/desktop_link.dart';
import 'package:dsh_app/webcross/desktop/desktop_repository.dart';
import 'package:dsh_app/webcross/desktop/task_models.dart';
import 'package:dsh_app/webcross/protocol/rpc_frames.dart';
import 'package:dsh_app/webcross/protocol/wire.dart';
import 'package:dsh_app/webcross/state/browser/preview_media.dart';
import 'package:flutter_test/flutter_test.dart';

const _task = 'dsh-1';

class _RecordingLink extends DesktopLink {
  _RecordingLink(this.responses, {this.binaryResponses = const {}})
    : super(
        computer: const Computer(id: 'fixture', name: '测试电脑', platform: 'macos'),
        origin: Uri.parse('https://example.org'),
        phoneKey: 'fixture-key',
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
  test('浏览器状态和页面生命周期按桌面格式读取', () {
    final source = <String, Object?>{
      'fleetId': 'fleet',
      'name': 'Browser',
      'state': 'online',
      'canOpen': false,
      'canClose': true,
      'pagesReady': false,
      'pages': [
        {'pageId': 'p', 'title': 'Page', 'url': 'https://example.org', 'active': true, 'lifecycle': 'loading'},
      ],
    };
    final browser = BrowserInstance.fromJson(source);
    expect(browser.hasLivePages, isFalse);
    expect(browser.pages.single.lifecycle, BrowserPageLifecycle.loading);
    for (final key in ['pagesReady', 'canOpen', 'canClose']) {
      expect(() => BrowserInstance.fromJson({...source}..remove(key)), throwsA(isA<TypeError>()));
    }
  });

  test('带宽不足仅提示，持续零解码请求恢复，关闭后忽略迟到的通知', () async {
    final events = <String>[];
    final media = PreviewMedia(
      DesktopRepository(_RecordingLink({})),
      returnToFrames: false,
      recovering: true,
      onLive: () {},
      onFailure: ({stalled = false}) => events.add(stalled ? 'stalled' : 'failed'),
      onDisconnect: () {},
      onControl: (_) => fail('Unexpected control message'),
      onQuality: (poor) => events.add('quality=$poor'),
      onVideoStatusChanged: () {},
      onInputReady: () {},
      display: () => null,
    );
    media.handleMessage('{"fallback":"bandwidth"}');
    expect(events, ['quality=true']);
    media.handleMessage('{"fallback":"stalled"}');
    expect(media.canRetry(stalled: true), isFalse);
    await media.close();
    media.handleMessage('{"fallback":"stalled"}');
    expect(events, ['quality=true', 'stalled']);
  });

  test('实时操控使用独立输入订阅，撤销输入后只读视频仍可使用', () async {
    final link = _RecordingLink({
      'preview.live.acquire': (_) => {'controlId': 'grant'},
    });
    final repository = DesktopRepository(link);
    final media = PreviewMedia(
      repository,
      returnToFrames: false,
      recovering: false,
      onLive: () {},
      onFailure: ({stalled = false}) => fail('Video closed unexpectedly'),
      onDisconnect: () {},
      onControl: (_) {},
      onQuality: (_) {},
      onVideoStatusChanged: () {},
      onInputReady: () {},
      display: () => null,
    );
    expect(media.canRetry(stalled: true), isTrue);
    final id = await media.openInput('fleet', 'page');
    expect(id, isNot(media.id));
    await repository.acquireControl(id, 'pause');
    await media.closeInput(release: true);
    final next = await media.openInput('fleet', 'page');
    expect(next, isNot(id));
    await media.closeInput();
    await media.close();
    expect(link.requests, [
      [
        'preview.live.openInput',
        {'fleetId': 'fleet', 'pageId': 'page', 'subscriptionId': id},
      ],
      [
        'preview.live.acquire',
        {'subscriptionId': id, 'pauseId': 'pause'},
      ],
      [
        'preview.live.release',
        {'subscriptionId': id},
      ],
      [
        'preview.live.close',
        {'subscriptionId': id},
      ],
      [
        'preview.live.openInput',
        {'fleetId': 'fleet', 'pageId': 'page', 'subscriptionId': next},
      ],
      [
        'preview.live.close',
        {'subscriptionId': next},
      ],
      [
        'preview.live.close',
        {'subscriptionId': media.id},
      ],
    ]);
  });

  test('申请与释放按订阅编号分别提交，重新申请不沿用前次控制编号', () async {
    var grant = 0;
    final link = _RecordingLink({
      'preview.live.acquire': (_) => {'controlId': 'grant-${++grant}'},
    });
    final repository = DesktopRepository(link);
    expect(await repository.acquireControl('view', 'pause'), 'grant-1');
    await repository.releaseControl('view');
    expect(await repository.acquireControl('view', null), 'grant-2');
    expect(link.requests, [
      [
        'preview.live.acquire',
        {'subscriptionId': 'view', 'pauseId': 'pause'},
      ],
      [
        'preview.live.release',
        {'subscriptionId': 'view'},
      ],
      [
        'preview.live.acquire',
        {'subscriptionId': 'view'},
      ],
    ]);
  });

  test('浏览历史时新增 31 条操作可分两页取全，同一任务只展示最新动作', () async {
    Json row(int id, {String? task, int? updated}) => {
      'executionId': '$id',
      'method': 'Page.observe',
      'taskId': task,
      'status': 'running',
      'createdAt': id,
      'updatedAt': updated ?? id,
    };
    final link = _RecordingLink({
      'browser.timeline': (query) {
        if (query['cursor'] == 'older') {
          return {
            'actions': [row(1)],
            'latestCursor': '2',
          };
        }
        if (query['afterCursor'] == '2') {
          return {
            'actions': [for (var i = 3; i <= 32; i++) row(i)],
            'latestCursor': '33',
            'nextNewerCursor': '32',
          };
        }
        if (query['afterCursor'] == '32') {
          return {
            'actions': [row(33)],
            'latestCursor': '33',
          };
        }
        return {
          'actions': [row(2)],
          'latestCursor': '2',
          'nextCursor': 'older',
        };
      },
    });
    final repo = DesktopRepository(link);
    var view = await repo.browserTimeline('fleet', 'page');
    view = view.append(await repo.browserTimeline('fleet', 'page', cursor: view.nextCursor), newer: false);
    final latest = BrowserTimeline.fromJson({
      'actions': [for (var i = 33; i > 3; i--) row(i)],
      'latestCursor': '33',
    });
    view = view.refresh(latest);
    expect(view.actions.length, 2);
    expect(view.hasNewer, isTrue);
    view = view.append(await repo.browserTimeline('fleet', 'page', afterCursor: view.latestCursor), newer: true);
    expect(view.nextNewerCursor, '32');
    expect(view.hasNewer, isTrue);
    view = view.append(await repo.browserTimeline('fleet', 'page', afterCursor: view.nextNewerCursor), newer: true);
    expect(view.hasNewer, isFalse);
    expect(view.actions.map((action) => action.createdAt), [for (var i = 33; i > 0; i--) i]);
    view = view.append(
      BrowserTimeline.fromJson({
        'actions': [row(34, task: 'task'), row(35, task: 'task')],
      }),
      newer: true,
    );
    view = view.refresh(
      BrowserTimeline.fromJson({
        'actions': [row(35, task: 'task', updated: 45)],
      }),
    );
    view = view.refresh(
      BrowserTimeline.fromJson({
        'actions': [row(35, task: 'task', updated: 41)],
      }),
    );
    expect(view.actions.singleWhere((action) => action.taskId == 'task').updatedAt, 45);
    expect(view.actions.first.executionId, '35');
    expect(view.actions.length, 34);
  });

  test('requests approval without a connection ID and responds to signaling heartbeats', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final socketFuture = server.first.then((request) {
      expect(request.uri.queryParameters['device'], 'phone');
      expect(request.headers.value(HttpHeaders.authorizationHeader), 'Bearer test-token');
      return WebSocketTransformer.upgrade(request);
    });
    final link = DesktopLink(
      computer: const Computer(id: 'fixture', name: 'Test desktop', platform: 'macos'),
      origin: Uri.parse('http://127.0.0.1:${server.port}'),
      phoneKey: 'fixture-key',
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
    expect(replies.current, {'type': 'connect', 'phoneKey': 'fixture-key', 'desktopId': 'fixture'});
    socket.add(jsonEncode({'type': 'heartbeat.ping', 'sequence': 4}));
    expect(await replies.moveNext(), isTrue);
    expect(replies.current, {'type': 'heartbeat.pong', 'sequence': 4});
    socket.add(jsonEncode({'type': 'offline', 'desktopId': 'fixture'}));

    await opened;
  });

  test('接管仅发送用户确认的连接标识，目标变化时停止本次连接', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final accepted = server.first.then(WebSocketTransformer.upgrade);
    final link = DesktopLink(
      computer: const Computer(id: 'desktop', name: 'Mac', platform: 'macos'),
      origin: Uri.http('127.0.0.1:${server.port}'),
      authorize: () async => 'Bearer test',
      phoneKey: 'phone',
      takeover: 'confirmed',
      sign: (_) async => '',
      verify: (_, _, _) async => false,
    );
    addTearDown(link.close);
    final opened = expectLater(link.open(), throwsA(DesktopLinkFailure.replaced));
    final socket = await accepted;
    final messages = StreamIterator(socket.cast<String>().map(decode));
    addTearDown(messages.cancel);
    socket.add(jsonEncode({'type': 'ready', 'iceServers': []}));
    expect(await messages.moveNext(), isTrue);
    expect(messages.current, {'type': 'connect', 'desktopId': 'desktop', 'phoneKey': 'phone', 'takeover': 'confirmed'});
    socket.add(jsonEncode({'type': 'busy', 'desktopId': 'desktop', 'connectionId': 'other'}));
    await opened;
    expect(link.isOpen, isFalse);
  });

  test('中转未授权时停止连接，不发起直连协商', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final accepted = server.first.then((request) => WebSocketTransformer.upgrade(request));
    final link = DesktopLink(
      computer: const Computer(id: 'fixture', name: 'Test desktop', platform: 'macos'),
      origin: Uri.parse('http://127.0.0.1:${server.port}'),
      phoneKey: 'fixture-key',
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
    expect(messages.current, {'type': 'relay', 'phoneKey': 'fixture-key', 'desktopId': 'fixture'});
    socket.add(jsonEncode({'type': 'relay.disabled', 'desktopId': 'fixture'}));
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
    final first = await repository.taskExecutionPage(_task);
    final step = first.items.single as TimelineCall;
    final older = await repository.taskExecutionPage(_task, page: 2, snapshot: first.execution!.snapshot);
    await repository.taskExecutionPage(_task, parentId: step.id, snapshot: first.execution!.snapshot);
    expect(first.sessionId, 'original-session');
    expect(step.action, 'Page.observe');
    expect(first.currentTask.status, TaskStatus.running);
    expect(first.append(older).execution?.page, 2);
    expect(link.requests, [
      [
        'tasks.detail',
        {
          'taskId': _task,
          'execution': {'order': 'desc', 'page': 1},
        },
      ],
      [
        'tasks.detail',
        {
          'taskId': _task,
          'execution': {'order': 'desc', 'page': 2, 'snapshot': 90},
        },
      ],
      [
        'tasks.detail',
        {
          'taskId': _task,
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
