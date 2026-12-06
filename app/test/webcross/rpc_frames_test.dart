import 'dart:typed_data';

import 'package:dsh_app/webcross/protocol/rpc_frames.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('matches the desktop wire bytes for Unicode metadata and a binary payload', () {
    final codec = PocketRpcFrames(8);
    final frames = codec.encode({'x': '中😀'}, Uint8List.fromList([0, 255])).toList();
    expect(frames.map(_hex), [
      '00000003000000110000000f7b2278223a22e4b8',
      '00010003000000110000000fadf09f9880227d00',
      '00020003000000110000000fff',
    ]);
    expect(codec.receive(frames[0]), isNull);
    expect(codec.receive(frames[1]), isNull);
    final packet = codec.receive(frames[2])!;
    expect(packet.value, {'x': '中😀'});
    expect(packet.bytes, [0, 255]);
    final next = codec.receive(codec.encode({}).single)!;
    expect(next.value, isEmpty);
    expect(next.bytes, isNull);
  });

  test('rejects reordered or inconsistent fragments and releases partial packets on reset', () {
    final codec = PocketRpcFrames(8);
    final frames = codec.encode({'x': '12345678'}).toList();
    expect(() => codec.receive(frames[1]), throwsFormatException);
    expect(codec.receive(frames[0]), isNull);
    final inconsistent = Uint8List.fromList(frames[1])..[11] = 1;
    expect(() => codec.receive(inconsistent), throwsFormatException);
    codec.reset();
    expect(codec.receive(codec.encode({}).single)?.value, isEmpty);
  });

  for (final payloadBytes in [pocketUploadFrameBytes, pocketDownloadFrameBytes]) {
    test('enforces the $payloadBytes byte channel size and 128-frame bound', () {
      final codec = PocketRpcFrames(payloadBytes);
      final bytes = Uint8List(payloadBytes * 128 - 2)..last = 255;
      var frameCount = 0;
      PocketPacket? packet;
      for (final frame in codec.encode({}, bytes)) {
        expect(frame.length, payloadBytes + 12);
        frameCount++;
        packet = codec.receive(frame);
      }
      expect(frameCount, 128);
      expect(packet!.bytes!.length, bytes.length);
      expect(packet.bytes!.last, 255);
      expect(() => codec.encode({}, Uint8List(bytes.length + 1)).first, throwsFormatException);
    });
  }
}

String _hex(Uint8List bytes) => bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
