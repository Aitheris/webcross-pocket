import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/services.dart' show MethodChannel, MissingPluginException, PlatformException;

import 'wire.dart';

typedef PocketLanVerifier = Future<bool> Function(String, String, List<String>);
const _app = MethodChannel('dsh/app');

InternetAddress? _address(String raw) {
  final text = raw.trim();
  final host = text.startsWith('[') && text.endsWith(']') ? text.substring(1, text.length - 1) : text;
  final address = InternetAddress.tryParse(host.split('%').first);
  if (address == null) return null;
  final bytes = address.rawAddress;
  if (bytes.length == 16 && bytes.take(10).every((b) => b == 0) && bytes[10] == 255 && bytes[11] == 255) {
    return InternetAddress.fromRawAddress(bytes.sublist(12));
  }
  return InternetAddress.fromRawAddress(bytes);
}

bool _linkLocal(InternetAddress ip) {
  final b = ip.rawAddress;
  return b.length == 16 && b[0] == 0xfe && (b[1] & 0xc0) == 0x80;
}

bool samePocketAddress(String a, String b) {
  final ip = _address(a);
  if (ip == null || ip != _address(b)) return false;
  if (!_linkLocal(ip) || !a.contains('%') || !b.contains('%')) return true;
  return a.split('%').last.replaceAll(']', '') == b.split('%').last.replaceAll(']', '');
}

final class LanEndpoint {
  LanEndpoint.fromJson(Json value, {this.scope})
    : host = string(value, 'host'),
      port = field<int>(value, 'port'),
      pin = string(value, 'pin'),
      proof = value['proof'] as String? {
    final ip = _address(host);
    if (ip == null || host.contains('%') || port < 1 || port > 65535 || decodeKey(pin).length != 32) {
      throw const FormatException('Invalid LAN endpoint');
    }
    if (ip.type == InternetAddressType.IPv6) {
      final first = ip.rawAddress.first;
      final routable = (first & 0xfe) == 0xfc || (first & 0xe0) == 0x20;
      if (!routable && !(_linkLocal(ip) && scope != null && scope! > 0)) {
        throw const FormatException('Invalid IPv6 scope');
      }
    }
    address = _linkLocal(ip) ? InternetAddress('${ip.address}%$scope') : ip;
  }

  final String host;
  final int port;
  final String pin;
  final String? proof;
  final int? scope;
  late final InternetAddress address;

  bool get requiresScope => _linkLocal(address);

  Json get json => {'host': host, 'port': port, 'pin': pin, if (proof != null) 'proof': proof};
}

// Raw ownership lets cancellation interrupt TLS after TCP has already connected.
final class PocketLanSignal {
  PocketLanSignal._(this.endpoint, this._socket) : localAddress = _socket.address.address {
    _socket.writeEventsEnabled = false;
    _socket.listen(_event, onError: (Object _) => close(), onDone: close);
    _input.stream.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
      if (_closed) return;
      if (!_first.isCompleted) _first.complete(line);
      _lines.add(line);
    }, onError: (Object _) => close());
  }

  final LanEndpoint endpoint;
  final RawSecureSocket _socket;
  final String localAddress;
  final _input = StreamController<List<int>>(sync: true);
  final _lines = StreamController<String>();
  final _first = Completer<String?>();
  final _writes = Queue<Uint8List>();
  bool _closed = false;

  Stream<String> get messages => _lines.stream;

  void _event(RawSocketEvent event) {
    if (_closed) return;
    if (event == RawSocketEvent.read) {
      try {
        final data = _socket.read();
        if (data != null) _input.add(data);
      } on SocketException {
        close();
      }
    } else if (event == RawSocketEvent.write) {
      _flush();
    } else {
      close();
    }
  }

  void send(Json value) {
    if (_closed) return;
    _writes.add(utf8.encode('${jsonEncode(value)}\n'));
    _flush();
  }

  void _flush() {
    while (!_closed && _writes.isNotEmpty) {
      final bytes = _writes.removeFirst();
      final int n;
      try {
        n = _socket.write(bytes);
      } on SocketException {
        close();
        return;
      }
      if (n < bytes.length) {
        _writes.addFirst(Uint8List.sublistView(bytes, n));
        _socket.writeEventsEnabled = true;
        return;
      }
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    if (!_first.isCompleted) _first.complete(null);
    _writes.clear();
    unawaited(_socket.close());
    unawaited(_input.close());
    unawaited(_lines.close());
  }
}

final class _Probe {
  _Probe(this.endpoint);
  final LanEndpoint endpoint;
  void Function()? abort;
  final _cancelled = Completer<void>();
  bool get cancelled => _cancelled.isCompleted;

  void cancel() {
    if (cancelled) return;
    _cancelled.complete();
    abort?.call();
  }

  Future<PocketLanSignal?> run(Duration remaining, Future<bool> Function(Json)? authenticate) async {
    final timer = Timer(remaining, cancel);
    var pinMismatch = false;
    try {
      final task = await RawSocket.startConnect(endpoint.address, endpoint.port);
      abort = task.cancel;
      if (cancelled) task.cancel();
      final raw = await task.socket;
      abort = raw.close;
      if (cancelled) return null;
      final handshake = RawSecureSocket.secure(
        raw,
        context: SecurityContext(withTrustedRoots: false),
        onBadCertificate: (certificate) {
          pinMismatch = encodeKey(crypto.sha256.convert(certificate.der).bytes) != endpoint.pin;
          return !pinMismatch;
        },
      );
      // Closing the underlying socket doesn't necessarily complete the TLS future.
      final secured = await Future.any<RawSecureSocket?>([handshake, _cancelled.future.then((_) => null)]);
      if (secured == null) {
        unawaited(
          handshake.then<void>((s) async {
            await s.close();
          }, onError: (Object _) {}),
        );
        return null;
      }
      timer.cancel();
      final signal = PocketLanSignal._(endpoint, secured);
      abort = signal.close;
      if (cancelled) return null;
      final first = await signal._first.future.timeout(const Duration(seconds: 4));
      if (first == null || cancelled) return null;
      final hello = decode(first);
      if (hello['type'] != 'lan.challenge' || hello['challenge'] is! String) return null;
      if (authenticate != null && !await authenticate(hello)) throw const RemoteError('permission-denied');
      if (cancelled || signal._closed) return null;
      abort = null;
      return signal;
    } on HandshakeException {
      if (pinMismatch && !cancelled) throw const RemoteError('permission-denied');
      return null;
    } on SocketException {
      return null;
    } on TimeoutException {
      return null;
    } on FormatException {
      return null;
    } finally {
      timer.cancel();
      abort?.call();
      abort = null;
    }
  }
}

final class PocketLanSearch {
  final _done = Completer<PocketLanSignal?>();
  final _active = <InternetAddressType, _Probe>{};
  final _seen = <(String, int, String)>{};
  final _waiting = <LanEndpoint>[];
  final _clock = Stopwatch();
  final _discovery = <void Function()>[];
  Timer? _stagger;
  bool _discovering = true;
  Future<bool> Function(Json)? _authenticate;
  InternetAddressType? exclude;

  Future<PocketLanSignal?> start(
    List<LanEndpoint> endpoints,
    String key,
    PocketLanVerifier verify, {
    Future<bool> Function(Json)? authenticate,
  }) {
    _authenticate = authenticate;
    _clock.start();
    for (final endpoint in endpoints) {
      _add(endpoint);
    }
    unawaited(
      _discover(key, verify)
          .catchError((Object error) {
            stderr.writeln("Pocket discovery failed: ${error.runtimeType}");
          })
          .whenComplete(() {
            _discovering = false;
            _pump();
          }),
    );
    return _done.future;
  }

  void _add(LanEndpoint endpoint) {
    if (_done.isCompleted || endpoint.address.type == exclude) return;
    if (!_seen.add((endpoint.address.address, endpoint.port, endpoint.pin))) return;
    _waiting.add(endpoint);
    _pump();
  }

  void _pump() {
    if (_done.isCompleted) return;
    final remaining = const Duration(seconds: 2) - _clock.elapsed;
    if (remaining <= Duration.zero) _waiting.clear();
    while (_active.length < 2 && _waiting.isNotEmpty) {
      final index = _waiting.indexWhere((e) => !_active.containsKey(e.address.type));
      if (index < 0) break;
      if (_active.isNotEmpty && _stagger != null) return;
      final probe = _Probe(_waiting.removeAt(index));
      _active[probe.endpoint.address.type] = probe;
      _stagger ??= Timer(const Duration(milliseconds: 200), () {
        _stagger = null;
        _pump();
      });
      unawaited(_attempt(probe, remaining));
    }
    if (!_discovering && _active.isEmpty) cancel();
  }

  Future<void> _attempt(_Probe probe, Duration remaining) async {
    try {
      final signal = await probe.run(remaining, _authenticate);
      if (signal != null) {
        if (_done.isCompleted) {
          signal.close();
          return;
        }
        _done.complete(signal);
      }
    } catch (error, stack) {
      if (!_done.isCompleted) _done.completeError(error, stack);
    } finally {
      _active.remove(probe.endpoint.address.type);
      if (_done.isCompleted) {
        cancel();
      } else {
        _stagger?.cancel();
        _stagger = null;
        _pump();
      }
    }
  }

  void cancel() {
    if (!_done.isCompleted) _done.complete(null);
    _stagger?.cancel();
    for (final probe in _active.values) {
      probe.cancel();
    }
    for (final stop in _discovery) {
      stop();
    }
    _discovery.clear();
  }

  Future<void> _discover(String key, PocketLanVerifier verify) async {
    final name = crypto.sha256.convert(utf8.encode(key)).toString().substring(0, 24);
    final query = '$name._wc-pocket._tcp.local';
    try {
      if (Platform.isIOS) {
        final id = newWireId();
        _discovery.add(() => unawaited(_app.invokeMethod<void>('cancelPocketLan', id).catchError((Object _) {})));
        final answers = await _app.invokeListMethod<Object?>('discoverPocketLan', {'name': query, 'id': id});
        for (final answer in answers ?? const []) {
          final row = answer as Map;
          try {
            final endpoint = await _verifiedEndpoint(
              (row['fields'] as List).cast<String>(),
              key,
              verify,
              row['scope'] as int,
            );
            if (endpoint != null) _add(endpoint);
          } on FormatException {
            continue;
          }
        }
        return;
      }
      final interfaces = await NetworkInterface.list(includeLinkLocal: true);
      final links = interfaces.where(
        (nic) => !Platform.isAndroid || nic.name.startsWith('wlan') || nic.name.startsWith('eth'),
      );
      await Future.wait([
        for (final nic in links)
          for (final type in nic.addresses.map((a) => a.type).toSet()) _query(nic, type, query, key, verify),
      ]);
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    } on SocketException {
      return;
    }
  }

  Future<void> _query(
    NetworkInterface nic,
    InternetAddressType type,
    String name,
    String key,
    PocketLanVerifier verify,
  ) async {
    if (_done.isCompleted) return;
    final id = Random.secure().nextInt(65536);
    final query = <int>[id >> 8, id & 255, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0];
    for (final label in name.split('.')) {
      query.addAll([label.length, ...ascii.encode(label)]);
    }
    query.addAll([0, 0, 16, 0, 1]);
    final v6 = type == InternetAddressType.IPv6;
    final finished = Completer<void>();
    void stop() {
      if (!finished.isCompleted) finished.complete();
    }

    RawDatagramSocket? socket;
    final timer = Timer(const Duration(milliseconds: 900), stop);
    _discovery.add(stop);
    try {
      final udp = socket = await RawDatagramSocket.bind(v6 ? InternetAddress.anyIPv6 : InternetAddress.anyIPv4, 0);
      if (finished.isCompleted || _done.isCompleted) return;
      if (v6) {
        udp.setRawOption(
          RawSocketOption.fromInt(RawSocketOption.levelIPv6, RawSocketOption.IPv6MulticastInterface, nic.index),
        );
      } else {
        final ip = nic.addresses.firstWhere((ip) => ip.type == type);
        udp.setRawOption(
          RawSocketOption(RawSocketOption.levelIPv4, RawSocketOption.IPv4MulticastInterface, ip.rawAddress),
        );
      }
      udp.listen((event) async {
        if (event != RawSocketEvent.read || finished.isCompleted) return;
        final packet = udp.receive();
        if (packet == null) return;
        try {
          final endpoint = await _discoveredEndpoint(packet, query, key, verify, nic.index);
          if (endpoint != null && !finished.isCompleted) _add(endpoint);
        } on FormatException {
          return;
        }
      }, onError: (Object _) => stop());
      udp.send(query, InternetAddress(v6 ? 'ff02::fb' : '224.0.0.251'), 5353);
      await finished.future;
    } on SocketException {
      return;
    } on UnsupportedError {
      return;
    } finally {
      timer.cancel();
      socket?.close();
      _discovery.remove(stop);
    }
  }
}

Future<PocketLanSignal?> openPocketLan(
  List<LanEndpoint> endpoints,
  String key,
  PocketLanVerifier verify, {
  Future<bool> Function(Json)? authenticate,
}) => PocketLanSearch().start(endpoints, key, verify, authenticate: authenticate);

Future<LanEndpoint?> _discoveredEndpoint(
  Datagram packet,
  List<int> query,
  String key,
  PocketLanVerifier verify,
  int scope,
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
  if (values.length != 4 || offset != data.length || !samePocketAddress(packet.address.address, values[3])) return null;
  return _verifiedEndpoint(values, key, verify, scope);
}

Future<LanEndpoint?> _verifiedEndpoint(List<String> values, String key, PocketLanVerifier verify, int scope) async {
  if (values.length != 4) return null;
  final port = int.tryParse(values[0]);
  if (port == null || !await verify(key, values[2], ['pocket-lan-endpoint-v1', values[0], values[1], values[3]])) {
    return null;
  }
  return LanEndpoint.fromJson({'host': values[3], 'port': port, 'pin': values[1], 'proof': values[2]}, scope: scope);
}

Future<bool> isPocketLanPath(List<Json> stats, {PocketLanSignal? signal}) async {
  final selected = stats
      .where((r) => r['type'] == 'transport')
      .map((r) => r['selectedCandidatePairId'])
      .nonNulls
      .firstOrNull;
  if (selected == null) return false;
  Json? row(Object? id) => stats.where((r) => r['id'] == id).firstOrNull;
  final pair = row(selected);
  if (pair == null || pair['state'] != 'succeeded') return false;
  final local = row(pair['localCandidateId']);
  final remote = row(pair['remoteCandidateId']);
  if (local?['candidateType'] != 'host' || remote?['candidateType'] != 'host') return false;
  final a = _address((local?['address'] ?? local?['ip'] ?? '').toString());
  final b = _address((remote?['address'] ?? remote?['ip'] ?? '').toString());
  if (a == null || b == null || a.type != b.type) return false;
  if (signal != null) {
    return samePocketAddress(a.address, signal.localAddress) &&
        samePocketAddress(b.address, signal.endpoint.address.address);
  }
  if (_linkLocal(a)) return false;
  final bits = await _app.invokeMethod<int>('pocketPrefix', a.rawAddress);
  if (bits == null || bits <= 0 || bits > a.rawAddress.length * 8) return false;
  final left = a.rawAddress;
  final right = b.rawAddress;
  for (var i = 0; i * 8 < bits; i++) {
    final shift = max(0, 8 * (i + 1) - bits);
    if ((left[i] >> shift) != (right[i] >> shift)) return false;
  }
  return true;
}

String? pocketLanCandidate(String candidate, String address) {
  final fields = candidate.split(' ');
  if (fields.length < 8 || fields[6] != 'typ' || fields[7] != 'host') return null;
  if (!samePocketAddress(fields[4], address)) return null;
  return candidate;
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
