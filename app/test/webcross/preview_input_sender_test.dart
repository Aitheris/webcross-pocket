import 'dart:convert';

import 'package:dsh_app/webcross/protocol/wire.dart';
import 'package:dsh_app/webcross/state/browser/preview_input_sender.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

class _Channel extends RTCDataChannel {
  final sent = <Json>[];
  bool failNext = false;
  @override
  RTCDataChannelState state = RTCDataChannelState.RTCDataChannelOpen;
  @override
  int bufferedAmount = 0;
  @override
  int get id => 1;
  @override
  String get label => 'live-input';
  @override
  Future<void> send(RTCDataChannelMessage message) async {
    if (failNext) {
      failNext = false;
      throw StateError('Send failed');
    }
    sent.add(object(jsonDecode(message.text)));
  }

  @override
  Future<void> close() async {
    state = RTCDataChannelState.RTCDataChannelClosed;
  }

  void drain() {
    bufferedAmount = 0;
    onBufferedAmountLow?.call(0);
  }

  Iterable<Json> get inputs => sent.map((event) => object(event['input']));
  Iterable<Object?> get types => inputs.map((event) => event['type']);
}

void main() {
  late _Channel channel;
  late PreviewInputSender sender;
  const scroll = {'type': 'scroll', 'x': 0.5, 'y': 0.5, 'dx': 0.0, 'dy': 1 / 128};
  const down = {'type': 'down', 'x': 0.5, 'y': 0.5, 'intent': 'selection'};
  const move = {'type': 'move', 'x': 0.6, 'y': 0.5};

  setUp(() {
    channel = _Channel();
    sender = PreviewInputSender(channel, 'grant', () => fail('Unexpected control release'));
  });
  tearDown(() => sender.dispose());

  testWidgets('同帧滑动累计位移，按键和复制按实际发送顺序编号', (tester) async {
    channel.bufferedAmount = 32 * 1024;
    for (var i = 0; i < 96; i++) {
      sender.input({...scroll, 'y': 1 - i / 128});
    }
    expect(channel.sent, isEmpty);
    await tester.pump();
    expect(channel.inputs.single['dy'], 0.75);
    sender.input(scroll);
    expect(sender.input({'type': 'key', 'key': 'Enter'}), 3);
    expect(sender.input({'type': 'copy'}), 4);
    await tester.pump();
    expect(channel.types, ['scroll', 'scroll', 'key', 'copy']);
    expect(channel.sent.map((e) => e['sequence']), [1, 2, 3, 4]);
  });

  testWidgets('拥塞恢复后只发最新拖拽位置，保留选中文字意图', (tester) async {
    sender.input(down);
    channel.bufferedAmount = 64 * 1024;
    for (var i = 1; i <= 100; i++) {
      sender.input({...move, 'x': i / 100});
    }
    expect(sender.input({'type': 'text', 'text': 'x'}), isNull);
    await tester.pump();
    expect(channel.types, ['down']);
    channel.drain();
    await tester.pump();
    expect(channel.inputs.first['intent'], 'selection');
    expect(channel.inputs.last['x'], 1);
    expect(channel.types, ['down', 'move']);
  });

  for (final end in ['up', 'cancel']) {
    testWidgets('拥塞时优先发送 $end，恢复后不补发过期移动', (tester) async {
      sender.input(down);
      sender.input(move);
      channel.bufferedAmount = 70 * 1024;
      sender.input(end == 'up' ? {...move, 'type': end} : {'type': end});
      channel.drain();
      await tester.pump();
      expect(channel.types, ['down', end]);
      expect(sender.input({'type': 'copy'}), 3);
    });
  }

  testWidgets('发送前发生拥塞，恢复后只提交一次合并滚动', (tester) async {
    sender.input(scroll);
    channel.bufferedAmount = 64 * 1024;
    await tester.pump();
    expect(channel.sent, isEmpty);
    sender.input({...scroll, 'x': 0.2});
    channel.drain();
    await tester.pump();
    expect(channel.inputs.single, {...scroll, 'x': 0.2, 'dy': 2 / 128});
  });

  testWidgets('结束时发送正常位移，取消或拥塞时不跨手势重放滚动', (tester) async {
    sender.input(scroll);
    sender.endScroll(cancelled: false);
    expect(channel.types, ['scroll']);
    sender.input(scroll);
    sender.endScroll(cancelled: true);
    channel.bufferedAmount = 70 * 1024;
    sender.input(scroll);
    sender.endScroll(cancelled: false);
    channel.drain();
    sender.input({...scroll, 'x': 0.25});
    await tester.pump();
    expect(channel.types, ['scroll', 'scroll']);
    expect(channel.inputs.last, {...scroll, 'x': 0.25});
  });

  testWidgets('普通发送失败保留控制，拖拽结束发送失败才释放', (tester) async {
    sender.dispose();
    var releases = 0;
    sender = PreviewInputSender(channel, 'grant', () => releases++);
    channel.failNext = true;
    sender.input(scroll);
    await tester.pump();
    expect(releases, 0);
    sender.input(down);
    expect(channel.types, ['down']);
    channel.failNext = true;
    sender.input({'type': 'cancel'});
    await tester.pump();
    expect(releases, 1);
  });

  testWidgets('断开后不发送帧内排队的手势', (tester) async {
    sender.input(scroll);
    await channel.close();
    await tester.pump();
    expect(channel.sent, isEmpty);
    expect(sender.input(down), isNull);
  });

  testWidgets('撤销授权时清空调度和缓冲回调，新授权独立计数', (tester) async {
    sender.input(scroll);
    channel.bufferedAmount = 70 * 1024;
    sender.dispose();
    expect(channel.onBufferedAmountLow, isNull);
    channel.drain();
    sender = PreviewInputSender(channel, 'next', () => fail('Unexpected control release'));
    await tester.pump();
    expect(channel.sent, isEmpty);
    expect(sender.input({'type': 'copy'}), 1);
    expect(channel.sent.single['controlId'], 'next');
  });
}
