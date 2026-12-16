import 'dart:async';
import 'dart:typed_data';

import 'package:dsh_app/state/android_features.dart';
import 'package:dsh_app/state/artifact_files.dart';
import 'package:dsh_app/state/artifacts.dart';
import 'package:dsh_app/state/attachments.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/ui/chat/render/markdown_image.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/support/harness.dart' show testApp, tinyPng;
import '../support/test_fonts.dart';

class _PendingReader implements WorkspaceImageReader {
  final calls = <(String, String)>[];
  final requests = <Completer<LoadedImage>>[];

  @override
  Future<LoadedImage> read(String sessionId, String path) {
    calls.add((sessionId, path));
    final request = Completer<LoadedImage>();
    requests.add(request);
    return request.future;
  }
}

class _FakeClient extends DshClient {
  _FakeClient() : super(DshConnection(Uri.parse('http://127.0.0.1:9')));

  final events = StreamController<DshEvent>.broadcast();
  final prompts = <({int images, List<String> receipts, String? requestId})>[];

  @override
  final sessionUpload = _ImageReceiptCarrier();

  @override
  Stream<DshEvent> watch(String sessionId, {WatchOptions options = const WatchOptions()}) => events.stream;

  @override
  Future<String> prompt(
    String sessionId,
    String text, {
    List<PromptImage> images = const [],
    List<String> fileReceiptIds = const [],
    String? requestId,
    PromptMode mode = PromptMode.queue,
    String? timeZone,
  }) async {
    prompts.add((images: images.length, receipts: [...fileReceiptIds], requestId: requestId));
    if (fileReceiptIds.contains('staged-image')) {
      throw const DshRemoteException(
        'session/attachment-invalid',
        'Model "deepseek-v4-pro" does not support image input.',
        {'reason': 'MODEL_DOES_NOT_SUPPORT_IMAGES'},
      );
    }
    return requestId ?? 'r';
  }

  @override
  Future<FileReceipt> uploadFile(String sessionId, List<int> bytes, {String? name}) async {
    return FileReceipt('receipt-$name', FileAttachment(name: name, bytes: bytes.length));
  }
}

class _ImageReceiptCarrier implements SessionUploadCarrier {
  @override
  bool get supportsSessionUpload => true;

  @override
  Future<({String receiptId, FileAttachment? file})> stageAttachment(
    String sessionId,
    List<int> bytes, {
    String? name,
    String? mediaType,
  }) async {
    expect(sessionId, 's1');
    expect(bytes, tinyPng);
    expect(mediaType, 'image/png');
    return (receiptId: 'staged-image', file: null);
  }
}

void main() {
  setUpAll(loadTestFonts);

  testWidgets('回复写入历史后自动重新读取流式阶段未找到的图片', (tester) async {
    final reader = _PendingReader();
    final sequence = ValueNotifier<int?>(null);
    addTearDown(sequence.dispose);
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: ValueListenableBuilder(
            valueListenable: sequence,
            builder: (_, value, _) => MarkdownImageScope(
              sessionId: 'session',
              turn: 1,
              messageSeq: value,
              child: const MarkdownImage(url: '/desktop/login.png'),
            ),
          ),
        ),
        overrides: [
          artifactFilesProvider.overrideWithValue(ArtifactFiles(connection: null, channel: const FilesChannel())),
          turnWorkspaceImageReaderProvider(1).overrideWithValue(CachedImageReader(reader)),
        ],
      ),
    );

    reader.requests.single.completeError(const ArtifactError('missing'));
    await tester.pump();
    expect(find.textContaining('重试'), findsOneWidget);

    sequence.value = 12;
    await tester.pump();
    expect(reader.calls, [('session', '/desktop/login.png'), ('session', '/desktop/login.png')]);
    reader.requests.last.complete(RasterImage(MemoryImage(tinyPng)));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('重试'), findsNothing);
    expect(find.byType(Image), findsOneWidget);
  });

  test('a refused image receipt uses the same fallback and request ID', () async {
    SharedPreferences.setMockInitialValues({});
    final client = _FakeClient();
    final container = ProviderContainer(
      overrides: [
        operatingSystemProvider.overrideWithValue('ios'),
        activeConnectionProvider.overrideWithValue(
          AsyncData<HostConnection?>(HostConnection(client: client, label: 'Paired desktop', isLocal: false)),
        ),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await client.events.close();
      await client.close();
    });
    final provider = chatProvider('s1');
    container.listen(provider, (_, _) {});
    client.events.add(
      SessionSnapshotEvent.fromJson('s1', {
        'header': {'id': 's1'},
        'cursor': -1,
        'records': <Object?>[],
        'projections': {'asOfSeq': -1, 'values': <String, Object?>{}},
      }),
    );
    await container.pump();
    expect(container.read(provider).controlReady, isTrue);
    final image = DraftAttachment.sniff('cat.png', tinyPng);
    final file = DraftAttachment.sniff('notes.md', Uint8List.fromList('hi'.codeUnits));
    expect(await container.read(provider.notifier).send('看看', attachments: [file, image]), isTrue);
    expect(client.prompts[0].images, 0);
    expect(client.prompts[0].receipts, ['staged-image', 'receipt-notes.md']);
    expect(client.prompts[1].receipts, ['receipt-notes.md', 'receipt-cat.png']);
    expect(client.prompts[1].requestId, client.prompts[0].requestId);
    expect(container.read(provider).notice, contains('已按文件发送'));
  });
}
