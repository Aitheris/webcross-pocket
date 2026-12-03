import 'dart:convert';

import 'package:dsh_app/webcross/account/account_models.dart';
import 'package:dsh_app/webcross/desktop/desktop_link.dart';
import 'package:dsh_app/webcross/desktop/desktop_repository.dart';
import 'package:dsh_app/webcross/desktop/task_models.dart';
import 'package:dsh_app/webcross/protocol/wire.dart';
import 'package:flutter_test/flutter_test.dart';

const _task = 'dsh-1';

class _RecordingLink extends DesktopLink {
  _RecordingLink(this.responses)
    : super(
        computer: const Computer(id: 'fixture', name: '测试电脑', platform: 'macos', key: ''),
        origin: Uri.parse('https://example.org'),
        authorize: () async => '',
        sign: (_) async => '',
        verify: (_, _, _) async => true,
      );

  final Map<String, Json Function(Json)> responses;
  final requests = <List<Object?>>[];

  @override
  Future<Json> call(String method, [Json input = const {}]) async {
    requests.add([method, input]);
    return responses[method]?.call(input) ?? const {};
  }
}

void main() {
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
    final link = _RecordingLink({
      'files.open': (_) => {'id': 'download', 'bytes': 3, 'chunkBytes': 2, 'name': 'report.txt'},
      'files.read': (request) => {
        'offset': request['offset'],
        'data': base64Encode(request['offset'] == 0 ? [1, 2] : [3]),
      },
    });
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
}
