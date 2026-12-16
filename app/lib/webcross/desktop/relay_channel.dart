import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dsh_remote/dsh_remote.dart'
    show NoiseIkSession, NoiseRole, NoiseSessionError, X25519KeyPair, createNoisePrologue;

import '../config/client_headers.dart';
import '../protocol/wire.dart';

/// Each socket carries one ordered Noise session for one authorized connection.
class RelayChannel {
  RelayChannel({
    required this.connectionId,
    required this.desktopId,
    required this.desktopKey,
    required this.phoneKey,
    required this.sign,
    required this.verify,
  });

  final String connectionId;
  final String desktopId;
  final String desktopKey;
  final String phoneKey;
  final Future<String> Function(List<String>) sign;
  final Future<bool> Function(String, String, List<String>) verify;
  WebSocket? _socket;
  NoiseIkSession? _noise;
  bool _closed = false;

  Future<void> run(
    Uri origin,
    String ticket, {
    required void Function() ready,
    required void Function(Uint8List) receive,
  }) async {
    final uri = origin.replace(scheme: origin.scheme == 'https' ? 'wss' : 'ws', path: '/api/v1/pocket/relay');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final socket = _socket = await WebSocket.connect(
        uri.toString(),
        headers: {...pocketClientHeaders, 'Authorization': 'Bearer $ticket'},
        compression: CompressionOptions.compressionOff,
        customClient: client,
      ).timeout(const Duration(seconds: 15));
      if (_closed) return;
      final incoming = StreamIterator<dynamic>(socket);
      if (!await incoming.moveNext() || incoming.current != 'ready') throw const FormatException('Relay not ready');
      final session = _noise = await _handshake(socket, incoming);
      if (_closed) return;
      ready();
      while (await incoming.moveNext()) {
        if (_closed) return;
        receive(session.decrypt(incoming.current as Uint8List));
      }
    } finally {
      client.close(force: true);
      await close();
    }
  }

  Future<NoiseIkSession> _handshake(WebSocket socket, StreamIterator<dynamic> incoming) async {
    final local = X25519KeyPair.generate();
    try {
      final signature = await sign(['pocket-relay-v1', desktopId, connectionId, 'phone', local.publicKeyBase64Url]);
      socket.add(Uint8List.fromList([...local.publicKey, ...decodeKey(signature)]));
      if (!await incoming.moveNext()) throw const FormatException('Missing relay identity');
      final message = incoming.current;
      if (message is! Uint8List || message.length != 96) throw const FormatException('Invalid relay identity');
      final remoteKey = encodeKey(message.sublist(0, 32));
      final proof = encodeKey(message.sublist(32));
      if (!await verify(desktopKey, proof, ['pocket-relay-v1', desktopId, connectionId, 'desktop', remoteKey])) {
        throw const NoiseSessionError('PEER_IDENTITY_MISMATCH', 'Unexpected desktop identity');
      }
      final noise = NoiseIkSession(
        role: NoiseRole.initiator,
        localPrivateKey: local.privateKeyBase64Url,
        localPublicKey: local.publicKeyBase64Url,
        remotePublicKey: remoteKey,
        prologue: createNoisePrologue(connectionId, desktopKey, phoneKey),
      );
      socket.add(noise.writeHandshake());
      if (!await incoming.moveNext() || noise.readHandshake(incoming.current as Uint8List).isNotEmpty) {
        throw const FormatException('Invalid relay handshake');
      }
      return noise;
    } finally {
      local.destroy();
    }
  }

  void send(Uint8List frame) {
    if (_closed) throw const RemoteError('desktop-disconnected');
    _socket!.add(_noise!.encrypt(frame));
  }

  Future<void> close() async {
    _closed = true;
    _noise?.destroy();
    _noise = null;
    final socket = _socket;
    _socket = null;
    await socket?.close();
  }
}
