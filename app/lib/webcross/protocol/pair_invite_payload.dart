import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'wire.dart';

final _compressedFragment = RegExp(r'^d\.[A-Za-z0-9_-]+$');

Json decodePairInvitePayload(String fragment) {
  if (!_compressedFragment.hasMatch(fragment)) {
    throw const FormatException('Expected a compressed Pocket pairing invitation');
  }
  final output = _BoundedPayloadSink();
  ZLibDecoder(raw: true).startChunkedConversion(output)
    ..add(decodeKey(fragment.substring(2)))
    ..close();
  return decode(utf8.decode(output.bytes.takeBytes()));
}

final class _BoundedPayloadSink implements Sink<List<int>> {
  static const _maxBytes = 4096;
  final bytes = BytesBuilder(copy: false);

  @override
  void add(List<int> chunk) {
    if (bytes.length + chunk.length > _maxBytes) {
      throw const FormatException('Pocket pairing invitation exceeds the decompression limit');
    }
    bytes.add(chunk);
  }

  @override
  void close() {}
}
