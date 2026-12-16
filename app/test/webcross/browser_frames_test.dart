import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dsh_app/webcross/account/account_models.dart';
import 'package:dsh_app/webcross/desktop/browser_models.dart';
import 'package:dsh_app/webcross/desktop/desktop_link.dart';
import 'package:dsh_app/webcross/desktop/desktop_repository.dart';
import 'package:dsh_app/webcross/protocol/wire.dart';
import 'package:dsh_app/webcross/state/browser/browser_preview_controller.dart';
import 'package:dsh_app/webcross/state/browser/preview_frames.dart';
import 'package:dsh_app/webcross/usage/usage_controller.dart';
import 'package:flutter_test/flutter_test.dart';

class _FrameLink extends DesktopLink {
  _FrameLink()
    : super(
        computer: const Computer(id: 'fixture', name: 'Test', platform: 'macos'),
        origin: Uri.parse('https://example.org'),
        phoneKey: 'fixture-key',
        authorize: () async => '',
        sign: (_) async => '',
        verify: (_, _, _) async => true,
      );
  final requests = <List<Object?>>[];

  final packets = StreamController<Uint8List>.broadcast(sync: true);
  final accepted = Completer<Json>();
  final receipts = <(String, int)>[];

  @override
  Stream<Uint8List> get previewFrames => packets.stream;

  @override
  Future<Json> call(String method, [Json input = const {}]) {
    requests.add([method, input]);
    if (method == 'preview.frames.close') return Future.value({});
    if (method != 'preview.frames.open') throw StateError('Unexpected request: $method');
    return accepted.future;
  }

  @override
  Future<void> acknowledgePreview(String id, int sequence) async => receipts.add((id, sequence));

  void send(String id, int index) {
    final bytes = Uint8List(53)..setRange(0, 36, ascii.encode(id));
    ByteData.sublistView(bytes)
      ..setUint32(36, 1)
      ..setFloat64(40, 1200)
      ..setUint16(48, index)
      ..setUint16(50, 2);
    bytes[52] = 10 + index;
    packets.add(bytes);
  }
}

void main() {
  testWidgets('首次显示才计预览，刷新不重复计数，重新打开另计一次', (tester) async {
    final link = _FrameLink();
    link.accepted.complete({'accepted': true});
    final events = <PocketMetric>[];
    final preview = LiveBrowserPreview('fleet', 'page', record: events.add)
      ..attach(DesktopRepository(link))
      ..selectMode(PreviewMode.lowFrequency);
    Future<void> displayFrame() async {
      await tester.pump();
      final id = string(object(link.requests.last.last), 'subscriptionId');
      link.send(id, 0);
      link.send(id, 1);
      final frame = preview.frame!;
      preview.frameDisplayed(frame);
      preview.frameDisplayed(frame);
    }

    preview.show(PreviewProfile.detail);
    expect(events, isEmpty);
    await displayFrame();
    preview.refresh();
    await displayFrame();
    expect(events, [PocketMetric.browserPreviews]);
    preview.hide(PreviewProfile.detail);
    preview.show(PreviewProfile.detail);
    await displayFrame();
    expect(events, [PocketMetric.browserPreviews, PocketMetric.browserPreviews]);
    preview.dispose();
    await link.packets.close();
  });

  testWidgets('获准后按有效分片续期，显示完成仅确认一次，重复分片不能续期', (tester) async {
    final link = _FrameLink();
    final displayed = <PreviewFrame>[];
    var failures = 0;
    final frames = PreviewFrames(DesktopRepository(link), displayed.add, () => failures++);
    final opened = frames.open('fleet', 'page');
    await tester.pump(const Duration(seconds: 10));
    expect(failures, 0);
    link.accepted.complete({'accepted': true});
    await opened;
    await tester.pump(const Duration(seconds: 7));
    link.send(frames.id, 0);
    await tester.pump(const Duration(seconds: 7));
    expect(failures, 0);
    link.send(frames.id, 1);
    expect(displayed.single.jpeg, [10, 11]);
    expect(link.receipts, isEmpty);
    frames.displayed(displayed.single);
    frames.displayed(displayed.single);
    expect(link.receipts, [(frames.id, 1)]);
    await tester.pump(const Duration(seconds: 7));
    link.send(newWireId(), 0);
    link.send(frames.id, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(failures, 1);
    frames.close();
    expect(link.packets.hasListener, isFalse);
    await link.packets.close();
  });

  testWidgets('隐藏期间取消等待的截图订阅，切换文档后保留模式并忽略旧帧', (tester) async {
    final link = _FrameLink();
    final repo = DesktopRepository(link);
    final preview = LiveBrowserPreview('fleet', 'page')..attach(repo);
    preview.show(PreviewProfile.detail);
    preview.selectMode(PreviewMode.lowFrequency);
    preview.hide(PreviewProfile.detail);
    preview.refresh();
    await tester.pump();
    expect(link.requests, isEmpty);
    preview.show(PreviewProfile.detail);
    await tester.pump();
    final id = string(object(link.requests.single.last), 'subscriptionId');
    link.send(id, 0);
    preview.attach(null);
    expect(link.packets.hasListener, isFalse);
    link.accepted.complete({'accepted': true});
    preview.attach(repo);
    preview.show(PreviewProfile.fullscreen);
    await tester.pump();
    final current = string(object(link.requests.last.last), 'subscriptionId');
    expect(current, isNot(id));
    expect(preview.mode, PreviewMode.lowFrequency);
    link.send(id, 1);
    expect(preview.frame, isNull);
    link.send(current, 0);
    link.send(current, 1);
    expect(preview.frame!.jpeg, [10, 11]);
    preview.dispose();
    expect(link.packets.hasListener, isFalse);
    await tester.pump(const Duration(seconds: 9));
    expect(link.receipts, isEmpty);
    await link.packets.close();
  });
}
