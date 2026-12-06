import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/services.dart' show MethodChannel, MissingPluginException, PlatformException;

import 'wire.dart';

final class LanEndpoint {
  LanEndpoint.fromJson(Json value)
    : host = string(value, 'host'),
      port = field<int>(value, 'port'),
      pin = string(value, 'pin'),
      proof = value['proof'] as String? {
    if (InternetAddress.tryParse(host)?.type != InternetAddressType.IPv4 ||
        port < 1 ||
        port > 65535 ||
        decodeKey(pin).length != 32) {
      throw const FormatException('Invalid LAN endpoint');
    }
  }

  final String host;
  final int port;
  final String pin;
  final String? proof;

  Json get json => {'host': host, 'port': port, 'pin': pin, if (proof != null) 'proof': proof};
}

final class PocketLanSignal {
  PocketLanSignal._(this.endpoint, this._socket) : localAddress = _socket.address.address;

  final LanEndpoint endpoint;
  final SecureSocket _socket;

  final String localAddress;
  bool _closed = false;

  static Future<PocketLanSignal> connect(LanEndpoint endpoint) async {
    final socket = await SecureSocket.connect(
      endpoint.host,
      endpoint.port,
      context: SecurityContext(withTrustedRoots: false),
      onBadCertificate: (certificate) => encodeKey(crypto.sha256.convert(certificate.der).bytes) == endpoint.pin,
      timeout: const Duration(seconds: 2),
    );
    return PocketLanSignal._(endpoint, socket);
  }

  Stream<String> get messages => _socket.cast<List<int>>().transform(utf8.decoder).transform(const LineSplitter());

  void send(Json value) {
    if (!_closed) _socket.write('${jsonEncode(value)}\n');
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _socket.destroy();
  }
}

Future<List<LanEndpoint>> discoverPocketLan(
  String desktopKey,
  Future<bool> Function(String, String, List<String>) verify,
) async {
  final name = crypto.sha256.convert(utf8.encode(desktopKey)).toString().substring(0, 24);
  if (Platform.isIOS) {
    try {
      final values = await const MethodChannel('dsh/app')
          .invokeListMethod<String>('discoverPocketLan', '$name._wc-pocket._tcp.local');
      final endpoint = await _verifiedEndpoint(values ?? const [], desktopKey, verify);
      return endpoint == null ? const [] : [endpoint];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }
  final id = Random.secure().nextInt(65536);
  final query = <int>[id >> 8, id & 255, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0];
  for (final label in '$name._wc-pocket._tcp.local'.split('.')) {
    query.addAll([label.length, ...ascii.encode(label)]);
  }
  query.addAll([0, 0, 16, 0, 1]);
  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  final group = InternetAddress('224.0.0.251');
  final done = Completer<List<LanEndpoint>>();
  final timer = Timer(const Duration(milliseconds: 900), () => done.complete(const []));
  socket.listen(
    (event) async {
      if (event != RawSocketEvent.read || done.isCompleted) return;
      final packet = socket.receive();
      if (packet == null) return;
      try {
        final endpoint = await _discoveredEndpoint(packet, query, desktopKey, verify);
        if (endpoint != null && !done.isCompleted) done.complete([endpoint]);
      } on FormatException {
        // Discovery packets are unauthenticated until the desktop proof is verified.
      }
    },
    onError: (Object _) {
      if (!done.isCompleted) done.complete(const []);
    },
  );
  try {
    socket.send(query, group, 5353);
    return await done.future;
  } finally {
    timer.cancel();
    socket.close();
  }
}

Future<LanEndpoint?> _discoveredEndpoint(
  Datagram packet,
  List<int> query,
  String key,
  Future<bool> Function(String, String, List<String>) verify,
) async {
  final data = packet.data;
  if (packet.port != 5353 ||
      data.length <= query.length + 12 ||
      data[0] != query[0] ||
      data[1] != query[1] ||
      data[2] != 0x84 ||
      data[4] != 0 ||
      data[5] != 1 ||
      data[6] != 0 ||
      data[7] != 1) {
    return null;
  }
  for (var i = 12; i < query.length; i++) {
    if (query[i] != data[i]) return null;
  }
  if (data[query.length] != 0xc0 ||
      data[query.length + 1] != 12 ||
      data[query.length + 2] != 0 ||
      data[query.length + 3] != 16) {
    return null;
  }
  var offset = query.length + 12;
  final size = ByteData.sublistView(data).getUint16(offset - 2);
  if (offset + size != data.length) return null;
  final values = <String>[];
  while (offset < data.length && values.length < 4) {
    final length = data[offset++];
    if (offset + length > data.length) return null;
    values.add(ascii.decode(data.sublist(offset, offset + length)));
    offset += length;
  }
  if (values.length != 4 || offset != data.length || packet.address.address != values[3]) return null;
  return _verifiedEndpoint(values, key, verify);
}

Future<LanEndpoint?> _verifiedEndpoint(
  List<String> values,
  String key,
  Future<bool> Function(String, String, List<String>) verify,
) async {
  if (values.length != 4) return null;
  final port = int.tryParse(values[0]);
  if (port == null || !await verify(key, values[2], ['pocket-lan-endpoint-v1', values[0], values[1], values[3]])) {
    return null;
  }
  return LanEndpoint.fromJson({'host': values[3], 'port': port, 'pin': values[1], 'proof': values[2]});
}

Future<PocketLanSignal?> openPocketLan(
  List<LanEndpoint> endpoints,
  String key,
  Future<bool> Function(String, String, List<String>) verify,
) async {
  final result = Completer<PocketLanSignal?>();
  Future<void> tryEndpoints(List<LanEndpoint> targets) async {
    await Future.wait(
      targets.map((endpoint) async {
        try {
          final signal = await PocketLanSignal.connect(endpoint);
          if (result.isCompleted) {
            signal.close();
          } else {
            result.complete(signal);
          }
        } on SocketException {
          return;
        } on HandshakeException {
          return;
        } on TimeoutException {
          return;
        }
      }),
    );
  }

  unawaited(
    Future.wait([tryEndpoints(endpoints), discoverPocketLan(key, verify).then(tryEndpoints).catchError((Object _) {})])
        .then((_) {
          if (!result.isCompleted) result.complete(null);
        }),
  );
  return result.future.timeout(
    const Duration(seconds: 2),
    onTimeout: () {
      if (!result.isCompleted) result.complete(null);
      return null;
    },
  );
}

String? pocketLanCandidate(String candidate, String address) {
  final fields = candidate.split(' ');
  if (fields.length < 8 || fields[6] != 'typ' || fields[7] != 'host') return null;
  if (fields[4] == address) return candidate;
  if (!fields[4].endsWith('.local')) return null;
  fields[4] = address;
  return fields.join(' ');
}

String pocketLanDescription(String sdp, String address) {
  return sdp
      .split('\r\n')
      .expand((line) {
        if (!line.startsWith('a=candidate:')) return [line];
        final candidate = pocketLanCandidate(line.substring(2), address);
        return candidate == null ? const <String>[] : ['a=$candidate'];
      })
      .join('\r\n');
}
