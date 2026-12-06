import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'wire.dart';

typedef PocketPacket = ({Json value, Uint8List? bytes});

const pocketUploadFrameBytes = 12 * 1024;
const pocketDownloadFrameBytes = 32 * 1024;
const _headerBytes = 12;
const _maxFrames = 128;

/// One in-flight packet on an ordered channel. Both peers use a big-endian
/// header: index (2), count (2), total body length (4), JSON length (4).
class PocketRpcFrames {
  PocketRpcFrames(this.payloadBytes);

  final int payloadBytes;
  Uint8List? _body;
  int _jsonLength = 0;
  int _nextIndex = 0;

  Iterable<Uint8List> encode(Json value, [Uint8List? bytes]) sync* {
    final json = utf8.encode(jsonEncode(value));
    final total = json.length + (bytes?.length ?? 0);
    if (total > payloadBytes * _maxFrames) {
      throw const FormatException('Pocket packet is too large');
    }
    final count = (total + payloadBytes - 1) ~/ payloadBytes;
    for (var index = 0; index < count; index++) {
      final start = index * payloadBytes;
      final end = min(start + payloadBytes, total);
      final frame = Uint8List(_headerBytes + end - start);
      ByteData.sublistView(frame)
        ..setUint16(0, index)
        ..setUint16(2, count)
        ..setUint32(4, total)
        ..setUint32(8, json.length);
      final jsonEnd = min(end, json.length);
      if (start < jsonEnd) {
        frame.setRange(_headerBytes, _headerBytes + jsonEnd - start, json, start);
      }
      if (bytes != null && end > json.length) {
        final dataStart = max(start, json.length);
        frame.setRange(_headerBytes + dataStart - start, frame.length, bytes, dataStart - json.length);
      }
      yield frame;
    }
  }

  PocketPacket? receive(Uint8List frame) {
    if (frame.length <= _headerBytes || frame.length > _headerBytes + payloadBytes) {
      throw const FormatException('Invalid Pocket frame length');
    }
    final header = ByteData.sublistView(frame);
    final index = header.getUint16(0);
    final count = header.getUint16(2);
    final total = header.getUint32(4);
    final jsonLength = header.getUint32(8);
    final offset = index * payloadBytes;
    if (index != _nextIndex ||
        count > _maxFrames ||
        index >= count ||
        jsonLength == 0 ||
        jsonLength > total ||
        count != (total + payloadBytes - 1) ~/ payloadBytes ||
        frame.length - _headerBytes != min(payloadBytes, total - offset)) {
      throw const FormatException('Invalid Pocket frame sequence');
    }
    if (count == 1) return _packet(Uint8List.sublistView(frame, _headerBytes), jsonLength);
    final body = _body ??= Uint8List(total);
    if (body.length != total || (index != 0 && _jsonLength != jsonLength)) {
      throw const FormatException('Inconsistent Pocket frame header');
    }
    _jsonLength = jsonLength;
    body.setRange(offset, offset + frame.length - _headerBytes, frame, _headerBytes);
    _nextIndex++;
    if (_nextIndex < count) return null;
    reset();
    return _packet(body, jsonLength);
  }

  void reset() {
    _body = null;
    _nextIndex = 0;
    _jsonLength = 0;
  }

  PocketPacket _packet(Uint8List body, int jsonLength) => (
    value: decode(utf8.decode(Uint8List.sublistView(body, 0, jsonLength))),
    bytes: jsonLength == body.length ? null : Uint8List.sublistView(body, jsonLength),
  );
}
