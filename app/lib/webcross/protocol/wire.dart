import 'dart:convert';
import 'dart:math';

typedef Json = Map<String, Object?>;

Json object(Object? value) => switch (value) {
  Map<String, Object?> map => map,
  _ => throw const FormatException('Expected an object'),
};

String string(Json value, String key) => switch (value[key]) {
  String text => text,
  _ => throw FormatException('Expected text for $key'),
};

List<Json> objects(Json value, String key) => switch (value[key]) {
  List<Object?> rows => rows.map(object).toList(growable: false),
  _ => throw FormatException('Expected a list for $key'),
};

Json decode(String raw) => object(jsonDecode(raw));

String encodeKey(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

List<int> decodeKey(String key) => base64Url.decode(base64Url.normalize(key));

final _random = Random.secure();

List<int> randomBytes(int length) => List.generate(length, (_) => _random.nextInt(256));

String newWireId() {
  final bytes = randomBytes(16);
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}

T field<T>(Json json, String key) => json[key] as T;

List<T> rows<T>(Json json, String key, T Function(Json) parse) => List.unmodifiable(objects(json, key).map(parse));

class RemoteError implements Exception {
  const RemoteError(this.code, [this.status]) : message = code, details = const {};

  const RemoteError.disconnected()
    : code = 'desktop-disconnected',
      status = null,
      message = 'The computer is disconnected',
      details = const {'retryable': true};

  RemoteError.fromFrame(Json frame)
    : code = string(frame, 'code'),
      status = null,
      message = frame['message'] == null ? string(frame, 'code') : string(frame, 'message'),
      details = frame['details'] == null ? const {} : object(frame['details']);

  final String message;
  final Json details;

  final String code;
  final int? status;
}
