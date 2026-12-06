import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dsh_remote/dsh_remote.dart' show NoiseSessionError, RemoteTransportMode, selectedPeerPath;
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../account/account_models.dart';
import '../protocol/pocket_lan.dart';
import '../protocol/rpc_frames.dart';
import '../protocol/wire.dart';
import 'browser_models.dart';
import 'desktop_item_change.dart';
import 'relay_channel.dart';
import 'task_models.dart';

enum DesktopRoute { automatic, publicDirect, relay }

enum DesktopLinkFailure implements Exception {
  signaling,
  offline,
  revoked,
  authentication,
  disabled,
  relayDisabled,
  replaced,
  verification,
  direct,
  synchronization,
  userDisconnected,
}

sealed class DesktopLinkEvent {
  const DesktopLinkEvent();
}

final class DesktopStateChanged extends DesktopLinkEvent {
  const DesktopStateChanged({
    required this.locked,
    this.sections = const {},
    this.timelinePageId,
    this.tasks,
    this.browsers,
  });

  final bool locked;
  final Set<String> sections;
  final String? timelinePageId;
  final DesktopItemChange<TaskSummary>? tasks;
  final DesktopItemChange<BrowserInstance>? browsers;
}

final class DesktopDisconnected extends DesktopLinkEvent {
  const DesktopDisconnected(this.reason);

  final DesktopLinkFailure reason;
}

final class DesktopPathChanged extends DesktopLinkEvent {
  const DesktopPathChanged(this.path);

  final RemoteTransportMode? path;
}

final class DesktopDshFrame extends DesktopLinkEvent {
  const DesktopDshFrame(this.frame);

  final Json frame;
}

final class DesktopDshClosed extends DesktopLinkEvent {
  const DesktopDshClosed();
}

class DesktopLink {
  DesktopLink({
    required this.computer,
    required this.origin,
    required this.authorize,
    required this.sign,
    required this.verify,
    this.phoneKey,
    this.rememberLan,
    this.route = DesktopRoute.automatic,
    this.excludeFamily,
    this.lanDeadline,
  });

  final Computer computer;
  final String? phoneKey;
  final DesktopRoute route;
  bool get relay => route == DesktopRoute.relay;
  RelayChannel? _relay;
  final InternetAddressType? excludeFamily;
  DateTime? lanDeadline;
  final _search = PocketLanSearch();
  HttpClient? _opening;
  InternetAddressType? get localFamily => _lan?.endpoint.address.type;
  final Future<void> Function(LanEndpoint)? rememberLan;
  Timer? _iceGrace;
  Timer? _signalWatchdog;
  bool _verifiedPeer = false;
  RemoteTransportMode? _path;
  bool _ready = false;
  final Uri origin;
  final Future<String> Function() authorize;
  final Future<String> Function(List<String>) sign;
  final Future<bool> Function(String, String, List<String>) verify;
  final _events = StreamController<DesktopLinkEvent>.broadcast();
  final _previewFrames = StreamController<Uint8List>.broadcast();
  final _requests = <String, Completer<PocketPacket>>{};
  final _connected = Completer<void>();
  int _pathRevision = 0;
  String? _connectionId;
  final _earlyCandidates = <RTCIceCandidate>[];
  Future<void> _outbound = Future.value();
  final _incoming = PocketRpcFrames(pocketDownloadFrameBytes);
  final _outgoing = PocketRpcFrames(pocketUploadFrameBytes);
  WebSocket? _socket;
  PocketLanSignal? _lan;
  RTCPeerConnection? _peer;
  RTCDataChannel? _rpc;
  RTCDataChannel? _previewChannel;
  List<Json> _iceServers = const [];
  StreamSubscription<Object?>? _signalSubscription;
  bool _remoteDescription = false;
  bool _closed = false;

  Stream<DesktopLinkEvent> get events => _events.stream;
  Stream<Uint8List> get previewFrames => _previewFrames.stream;
  List<Json> get iceServers => _iceServers;
  bool get isOpen => _ready && !_closed;
  String? get localAddress => _lan?.localAddress;

  Future<void> acknowledgePreview(String id, int sequence) async {
    final channel = _previewChannel;
    if (_closed || channel == null || channel.state != RTCDataChannelState.RTCDataChannelOpen) {
      return;
    }
    await channel.send(RTCDataChannelMessage(jsonEncode({'subscriptionId': id, 'sequence': sequence})));
  }

  Future<void> open() async {
    await _connect();
    if (_closed) throw DesktopLinkFailure.signaling;
    _ready = true;
    final endpoint = _lan?.endpoint;
    if (endpoint != null && !endpoint.requiresScope) unawaited(rememberLan?.call(endpoint).catchError((Object _) {}));
    if (relay) {
      _events.add(const DesktopPathChanged(RemoteTransportMode.relay));
    } else {
      unawaited(_readPath());
    }
  }

  Future<void> _connect() async {
    if (route == DesktopRoute.automatic) {
      _search.exclude = excludeFamily;
      try {
        _lan = await _search.start(computer.endpoints, computer.key, verify);
      } on RemoteError {
        throw DesktopLinkFailure.verification;
      }
    }
    if (_closed) {
      _lan?.close();
      throw DesktopLinkFailure.signaling;
    }
    if (_lan == null) await _openPublicSignal();
    await _listenForSignal();
  }

  Future<void> _openPublicSignal() async {
    final client = _opening = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    final uri = origin.replace(
      scheme: origin.scheme == 'https' ? 'wss' : 'ws',
      path: '/api/v1/pocket/signal',
      queryParameters: {'device': 'phone'},
    );
    try {
      final authorization = await authorize();
      if (_closed) throw DesktopLinkFailure.signaling;
      final upgrade = WebSocket.connect(
        uri.toString(),
        headers: {'Authorization': authorization},
        customClient: client,
      );
      _socket = await upgrade.timeout(
        const Duration(seconds: 12),
        onTimeout: () {
          client.close(force: true);
          unawaited(
            upgrade
                .then<void>((socket) async {
                  await socket.close();
                })
                .catchError((Object _) {}),
          );
          throw DesktopLinkFailure.signaling;
        },
      );
    } on RemoteError catch (error) {
      if (error.code == 'pocket-disabled') throw DesktopLinkFailure.disabled;
      if (error.status == 401) throw DesktopLinkFailure.authentication;
      rethrow;
    } on WebSocketException catch (error) {
      if (error.httpStatusCode == 403) throw DesktopLinkFailure.disabled;
      if (error.httpStatusCode == 401) {
        throw DesktopLinkFailure.authentication;
      }
      rethrow;
    } finally {
      _opening = null;
      client.close(force: _socket == null);
    }
    if (_closed) {
      await _socket?.close();
      throw DesktopLinkFailure.signaling;
    }
  }

  Future<void> _listenForSignal() async {
    final socket = _socket;
    final lan = _lan;
    final Stream<Object?> messages = lan != null ? lan.messages : socket!.cast<Object?>();
    _watchSignal();
    var queued = Future<void>.value();
    void fail(Object error) {
      final reason = error is DesktopLinkFailure ? error : DesktopLinkFailure.signaling;
      if (reason == DesktopLinkFailure.signaling) {
        _signalUnavailable();
      } else {
        _end(reason);
      }
    }

    _signalSubscription = messages.listen(
      (message) {
        try {
          final frame = decode(message as String);
          _watchSignal();
          if (frame['type'] == 'heartbeat.ping') {
            final sequence = field<int>(frame, 'sequence');
            socket?.add(jsonEncode({'type': 'heartbeat.pong', 'sequence': sequence}));
            return;
          }
          queued = queued.then((_) => _onSignal(frame)).catchError(fail);
        } catch (error) {
          fail(error);
        }
      },
      onError: fail,
      onDone: () {
        if (lan != null && !_ready) {
          _end(DesktopLinkFailure.direct);
          return;
        }
        final code = _socket?.closeCode;
        switch (code) {
          case 4004:
            _end(DesktopLinkFailure.disabled);
          case 4003:
            _end(
              _socket?.closeReason == 'session-replaced'
                  ? DesktopLinkFailure.replaced
                  : DesktopLinkFailure.authentication,
            );
          case 4001:
            _end(DesktopLinkFailure.authentication);
          default:
            _signalUnavailable();
        }
      },
    );
    var budget = const Duration(seconds: 20);
    if (lan != null) {
      final now = DateTime.now();
      lanDeadline ??= now.add(budget);
      budget = excludeFamily == null ? const Duration(seconds: 10) : lanDeadline!.difference(now);
    }
    await _connected.future.timeout(
      budget,
      onTimeout: () {
        if (!relay && (lan != null || _connectionId != null)) throw DesktopLinkFailure.direct;
        throw DesktopLinkFailure.signaling;
      },
    );
  }

  Future<void> _onSignal(Json frame) async {
    if (frame['type'] == 'lan.challenge' && _lan != null && _connectionId == null) {
      final challenge = string(frame, 'challenge');
      _signal('connect', {
        'proof': await sign(['pocket-lan-connect-v1', computer.id, computer.key, challenge]),
      });
      return;
    }
    if (_closed) return;
    if (frame['type'] == 'ready') {
      _iceServers = [
        for (final server in objects(frame, 'iceServers'))
          for (final url in field<List<Object?>>(server, 'urls'))
            if (url is String && RegExp(r'^stuns?:', caseSensitive: false).hasMatch(url))
              {
                'urls': [url],
              },
      ];
      _connectPublicBinding();
      return;
    }

    if (frame['bindingId'] != computer.id) return;
    if (frame['type'] == 'relay.disabled' && relay) {
      _end(DesktopLinkFailure.relayDisabled);
      return;
    }
    if (frame['type'] == 'relay' && relay && _connectionId == null) {
      final key = phoneKey;
      if (key == null) throw DesktopLinkFailure.verification;
      final id = _connectionId = string(frame, 'connectionId');
      final channel = _relay = RelayChannel(
        connectionId: id,
        bindingId: computer.id,
        phoneKey: key,
        desktopKey: computer.key,
        sign: sign,
        verify: verify,
      );
      unawaited(_runRelay(channel, string(frame, 'ticket')));
      return;
    }
    if (frame['type'] == 'connect.accepted' && !relay) {
      if (_connectionId != null) return;
      _connectionId = string(frame, 'connectionId');
      final peer = await createPeerConnection({'iceServers': _iceServers})
          .onError((Object _, StackTrace _) => throw DesktopLinkFailure.direct);
      if (_closed) {
        await peer.close();
        await peer.dispose();
        return;
      }
      _peer = peer;
      peer.onDataChannel = _setChannel;
      peer.onIceConnectionState = _onIceConnectionState;
      peer.onIceCandidate = (candidate) {
        final raw = candidate.candidate;
        final address = localAddress;
        final outbound = address == null || raw == null ? raw : pocketLanCandidate(raw, address);
        if (outbound != null && outbound.isNotEmpty) {
          _signal('ice', {'candidate': outbound, 'sdpMid': candidate.sdpMid, 'sdpMLineIndex': candidate.sdpMLineIndex});
        }
      };
      return;
    }

    if (frame['bindingId'] == computer.id && frame['type'] == 'lan.register.challenge') {
      final key = phoneKey;
      if (key == null || frame['phoneKey'] != key || frame['desktopKey'] != computer.key) {
        throw DesktopLinkFailure.verification;
      }
      final nonce = string(frame, 'nonce');
      _socket?.add(
        jsonEncode({
          'type': 'lan.register.proof',
          'nonce': nonce,
          'proof': await sign(['pocket-lan-register-v1', computer.id, nonce, 'phone', computer.key, key]),
        }),
      );
      return;
    }
    if (frame['bindingId'] == computer.id && frame['type'] == 'lan.registered') {
      _requestConnection();
      return;
    }
    if (frame['bindingId'] == computer.id && frame['type'] == 'lan.register.denied') {
      throw DesktopLinkFailure.verification;
    }
    final connectionId = _connectionId;
    final frameId = frame['connectionId'];
    if (frameId != null && frameId != connectionId) return;
    if (frame['type'] == 'offline' || frame['type'] == 'revoked') {
      if (frame['type'] == 'revoked') {
        _end(DesktopLinkFailure.revoked);
      } else if (!_establishedLan) {
        _end(DesktopLinkFailure.offline);
      }
      return;
    }
    if (connectionId == null || frameId != connectionId) return;
    if (frame['type'] == 'close') {
      _end(!relay && !_ready ? DesktopLinkFailure.direct : DesktopLinkFailure.offline);
      return;
    }
    final peer = _peer;
    if (peer == null) {
      throw const FormatException('Signaling peer is not ready');
    }
    switch (frame['type']) {
      case 'offer':
        final sdp = string(frame, 'sdp');
        if (!await verify(computer.key, string(frame, 'proof'), [
          'pocket-sdp-v1',
          computer.id,
          connectionId,
          'offer',
          sdp,
        ])) {
          throw DesktopLinkFailure.verification;
        }
        _verifiedPeer = true;
        await peer.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
        _remoteDescription = true;
        for (final candidate in _earlyCandidates) {
          await peer.addCandidate(candidate);
        }
        _earlyCandidates.clear();
        final answer = await peer.createAnswer();
        await peer.setLocalDescription(answer);
        final answerSdp = (await peer.getLocalDescription())!.sdp!;
        final address = localAddress;
        final local = address == null ? answerSdp : pocketLanDescription(answerSdp, address);
        _signal('answer', {
          'sdp': local,
          'proof': await sign(['pocket-sdp-v1', computer.id, connectionId, 'answer', local]),
        });
      case 'ice':
        final candidate = RTCIceCandidate(
          string(frame, 'candidate'),
          frame['sdpMid'] as String?,
          frame['sdpMLineIndex'] as int?,
        );
        if (_remoteDescription) {
          await peer.addCandidate(candidate);
        } else if (_earlyCandidates.length < 64) {
          _earlyCandidates.add(candidate);
        }
    }
  }

  void _requestConnection() {
    _socket!.add(jsonEncode({'type': relay ? 'relay' : 'connect', 'bindingId': computer.id}));
  }

  Future<void> _runRelay(RelayChannel channel, String ticket) async {
    try {
      await channel.run(
        origin,
        ticket,
        ready: () {
          if (!_connected.isCompleted) _connected.complete();
        },
        receive: _receive,
      );
      _end(DesktopLinkFailure.signaling);
    } on NoiseSessionError {
      _end(DesktopLinkFailure.verification);
    } on FormatException {
      _end(DesktopLinkFailure.verification);
    } on Object {
      _end(DesktopLinkFailure.signaling);
    }
  }

  void _connectPublicBinding() {
    final desktopId = computer.desktopId;
    final desktopProof = computer.desktopProof;
    final key = phoneKey;
    if (desktopId != null && desktopProof != null && key != null) {
      _socket?.add(
        jsonEncode({
          'type': 'lan.register',
          'bindingId': computer.id,
          'desktopId': desktopId,
          'desktopKey': computer.key,
          'phoneKey': key,
          'desktopProof': desktopProof,
        }),
      );
    } else {
      _requestConnection();
    }
  }

  void _watchSignal() {
    if (_closed) return;
    _signalWatchdog?.cancel();
    // Allow the maximum idle interval, response deadline and network slack.
    _signalWatchdog = Timer(const Duration(seconds: 45), _signalUnavailable);
  }

  bool get _establishedLan =>
      _ready &&
      _verifiedPeer &&
      _path == RemoteTransportMode.lan &&
      _rpc?.state == RTCDataChannelState.RTCDataChannelOpen &&
      _peer?.connectionState == RTCPeerConnectionState.RTCPeerConnectionStateConnected;

  void _signalUnavailable() {
    if (_closed) return;
    if (!_establishedLan) {
      _end(_lan != null && !_ready ? DesktopLinkFailure.direct : DesktopLinkFailure.signaling);
      return;
    }
    _signalWatchdog?.cancel();
    _lan?.close();
  }

  Future<void> _readPath() async {
    final peer = _peer;
    if (!isOpen || peer == null) return;
    final revision = ++_pathRevision;
    RemoteTransportMode? path;
    try {
      final reports = await peer.getStats();
      final stats = <Json>[
        for (final report in reports) {...report.values.cast<String, Object?>(), 'id': report.id, 'type': report.type},
      ];
      path = selectedPeerPath(stats);
      if (await isPocketLanPath(stats, signal: _lan)) {
        path = RemoteTransportMode.lan;
      } else if (path == RemoteTransportMode.lan) {
        path = RemoteTransportMode.p2p;
      }
    } catch (_) {
      // Diagnostics can fail while the data channel is still usable.
    }
    if (isOpen && revision == _pathRevision) {
      _path = path;
      _events.add(DesktopPathChanged(path));
      if (_lan == null && _socket?.readyState != WebSocket.open && !_establishedLan) _signalUnavailable();
    }
  }

  void _onIceConnectionState(RTCIceConnectionState state) {
    if (_closed) return;
    switch (state) {
      case RTCIceConnectionState.RTCIceConnectionStateDisconnected:
        if (!_ready) return;
        _iceGrace ??= Timer(const Duration(seconds: 3), () {
          _end(DesktopLinkFailure.direct);
        });
      case RTCIceConnectionState.RTCIceConnectionStateConnected:
      case RTCIceConnectionState.RTCIceConnectionStateCompleted:
        _iceGrace?.cancel();
        _iceGrace = null;
        unawaited(_readPath());
      case RTCIceConnectionState.RTCIceConnectionStateFailed:
        if (_verifiedPeer) _end(DesktopLinkFailure.direct);
      default:
        break;
    }
  }

  void _setChannel(RTCDataChannel channel) {
    if (_closed) return;
    if (channel.label == 'pocket-frames' && _previewChannel == null) {
      _previewChannel = channel;
      channel.onMessage = (message) {
        if (!_closed && message.isBinary) _previewFrames.add(message.binary);
      };
      return;
    }
    if (channel.label != 'pocket-rpc' || _rpc != null) return;
    _rpc = channel;
    channel.onMessage = (message) {
      if (message.isBinary) {
        _receive(message.binary);
      } else {
        _end(DesktopLinkFailure.synchronization);
      }
    };
    channel.onDataChannelState = (state) {
      if (state == RTCDataChannelState.RTCDataChannelOpen && !_connected.isCompleted) {
        _connected.complete();
      } else if (state == RTCDataChannelState.RTCDataChannelClosed) {
        _end(DesktopLinkFailure.direct);
      }
    };
    if (channel.state == RTCDataChannelState.RTCDataChannelOpen && !_connected.isCompleted) {
      _connected.complete();
    }
  }

  void _receive(Uint8List bytes) {
    if (_closed) return;
    try {
      final packet = _incoming.receive(bytes);
      if (packet == null) return;
      final frame = packet.value;
      if (frame['type'] == 'event') {
        if (packet.bytes != null) throw const FormatException('Unexpected Pocket event bytes');
        if (frame['method'] == 'connection.disconnected') {
          _end(DesktopLinkFailure.userDisconnected);
          return;
        }
        if (frame['method'] == 'dsh.frame') {
          final item = object(frame['value']);
          string(item, 'streamId');
          _events.add(DesktopDshFrame(item));
        } else if (frame['method'] == 'dsh.closed') {
          _events.add(const DesktopDshClosed());
        } else if (frame['method'] == 'state.changed') {
          final value = object(frame['value']);
          final changes = value['changes'] == null ? const <String, Object?>{} : object(value['changes']);
          _events.add(
            DesktopStateChanged(
              locked: field<bool>(value, 'locked'),
              sections: field<List<Object?>?>(value, 'sections')?.cast<String>().toSet() ?? const {},
              timelinePageId: field<String?>(value, 'timelinePageId'),
              tasks: changes['tasks'] == null
                  ? null
                  : DesktopItemChange.fromJson(object(changes['tasks']), TaskSummary.fromJson),
              browsers: changes['browsers'] == null
                  ? null
                  : DesktopItemChange.fromJson(object(changes['browsers']), BrowserInstance.fromJson),
            ),
          );
        }
        return;
      }
      final request = _requests.remove(frame['id']);
      if (request == null) return;
      if (frame['ok'] == true) {
        request.complete((value: object(frame['value']), bytes: packet.bytes));
      } else {
        request.completeError(RemoteError(string(frame, 'code')));
      }
    } catch (_) {
      _end(DesktopLinkFailure.synchronization);
    }
  }

  Future<Json> call(String method, [Json input = const {}]) async {
    final packet = await callBinary(method, input);
    if (packet.bytes != null) throw const FormatException('Unexpected Pocket response bytes');
    return packet.value;
  }

  Future<PocketPacket> callBinary(String method, [Json input = const {}, Uint8List? bytes]) async {
    if (!isOpen || (!relay && _rpc?.state != RTCDataChannelState.RTCDataChannelOpen)) {
      throw const RemoteError('desktop-disconnected');
    }
    final id = newWireId();
    final args = input['args'];
    final compaction =
        method == 'dsh.call' &&
        input['endpoint'] == 'commands/execute' &&
        args is Json &&
        args['line'] is String &&
        RegExp(r'^/compact(?:\s|$)').hasMatch((args['line']! as String).trim());
    final timeout = compaction ? const Duration(minutes: 30) : const Duration(seconds: 30);
    final result = Completer<PocketPacket>();
    _requests[id] = result;
    final send = _outbound.then((_) => _sendRequest({'id': id, 'method': method, 'input': input}, bytes));
    _outbound = send.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) => _end(relay ? DesktopLinkFailure.signaling : DesktopLinkFailure.direct),
    );
    try {
      final outcomes = await Future.wait<Object?>([result.future.timeout(timeout), send], eagerError: true);
      return outcomes.first as PocketPacket;
    } finally {
      _requests.remove(id);
    }
  }

  Future<void> _sendRequest(Json payload, Uint8List? bytes) async {
    if (_closed) throw const RemoteError('desktop-disconnected');
    for (final frame in _outgoing.encode(payload, bytes)) {
      if (relay) {
        _relay!.send(frame);
      } else {
        await _rpc!.send(RTCDataChannelMessage.fromBinary(frame));
      }
    }
  }

  void _signal(String type, [Json body = const {}]) {
    final socket = _socket;
    final lan = _lan;
    if (_closed || (lan == null && socket?.readyState != WebSocket.open)) return;
    final connectionId = _connectionId;
    if (type != 'connect' && connectionId == null) return;
    final message = <String, Object?>{
      'type': type,
      'bindingId': computer.id,
      if (type != 'connect') 'connectionId': connectionId,
      ...body,
    };
    if (lan != null) {
      lan.send(message);
    } else {
      socket!.add(jsonEncode(message));
    }
  }

  void _end(DesktopLinkFailure reason) {
    if (_closed) return;
    if (!_connected.isCompleted) _connected.completeError(reason);
    _events.add(DesktopDisconnected(reason));
    unawaited(close());
  }

  Future<void>? _closing;
  Future<void> close() => _closing ??= _dispose();

  Future<void> _dispose() async {
    try {
      _signal('close');
    } on Exception {
      // Signaling may already be gone.
    }
    _search.cancel();
    _opening?.close(force: true);
    _closed = true;
    _iceGrace?.cancel();
    _signalWatchdog?.cancel();
    if (!_connected.isCompleted) _connected.complete();
    for (final request in _requests.values) {
      request.completeError(const RemoteError('desktop-disconnected'));
    }
    _requests.clear();
    _incoming.reset();
    _lan?.close();
    Future<void> release(Future<dynamic>? Function() action) async {
      try {
        await action();
      } catch (error) {
        stderr.writeln('Pocket cleanup failed: ${error.runtimeType}');
      }
    }

    await Future.wait([
      release(() => _signalSubscription?.cancel()),
      release(() => _socket?.close()),
      release(() => _relay?.close()),
      release(() => _rpc?.close()),
      release(() => _previewChannel?.close()),
    ]);
    await release(() => _peer?.close());
    await release(() => _peer?.dispose());
    await Future.wait([release(_events.close), release(_previewFrames.close)]);
  }
}
