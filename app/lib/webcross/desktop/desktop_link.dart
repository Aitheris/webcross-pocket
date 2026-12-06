import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dsh_remote/dsh_remote.dart' show RemoteTransportMode, selectedPeerPath;
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../account/account_models.dart';
import '../protocol/pocket_lan.dart';
import '../protocol/rpc_frames.dart';
import '../protocol/wire.dart';
import 'browser_models.dart';
import 'desktop_item_change.dart';
import 'task_models.dart';

enum DesktopLinkFailure implements Exception {
  signaling,
  offline,
  revoked,
  authentication,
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
    this.preferLan = true,
  });

  final Computer computer;
  final String? phoneKey;
  final bool preferLan;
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
    if (endpoint != null) unawaited(rememberLan?.call(endpoint).catchError((Object _) {}));
    unawaited(_readPath());
  }

  Future<void> _connect() async {
    if (preferLan) _lan = await openPocketLan(computer.endpoints, computer.key, verify);
    if (_closed) {
      _lan?.close();
      throw DesktopLinkFailure.signaling;
    }
    if (_lan == null) await _openPublicSignal();
    await _listenForSignal();
  }

  Future<void> _openPublicSignal() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    final uri = origin.replace(
      scheme: origin.scheme == 'https' ? 'wss' : 'ws',
      path: '/api/v1/pocket/signal',
      queryParameters: {'device': 'phone'},
    );
    try {
      final authorization = await authorize();
      _socket = await WebSocket.connect(
        uri.toString(),
        headers: {'Authorization': authorization},
        customClient: client,
      ).timeout(const Duration(seconds: 12));
    } on RemoteError catch (error) {
      if (error.status == 401) throw DesktopLinkFailure.authentication;
      rethrow;
    } on WebSocketException catch (error) {
      if (error.httpStatusCode == 401 || error.httpStatusCode == 403) {
        throw DesktopLinkFailure.authentication;
      }
      rethrow;
    } finally {
      client.close();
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
          _end(DesktopLinkFailure.verification);
          return;
        }
        final code = _socket?.closeCode;
        switch (code) {
          case 4003:
            _end(DesktopLinkFailure.revoked);
          case 4001:
            _end(DesktopLinkFailure.authentication);
          default:
            _signalUnavailable();
        }
      },
    );
    await _connected.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () => throw _verifiedPeer ? DesktopLinkFailure.direct : DesktopLinkFailure.signaling,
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
    if (frame['type'] == 'connect.accepted') {
      if (_connectionId != null) return;
      _connectionId = string(frame, 'connectionId');
      final peer = await createPeerConnection({'iceServers': _iceServers});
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
      _signal('connect');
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
      case 'close':
        _end(DesktopLinkFailure.offline);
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
      _signal('connect');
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
      (_lan != null || _path == RemoteTransportMode.lan) &&
      _rpc?.state == RTCDataChannelState.RTCDataChannelOpen &&
      _peer?.connectionState == RTCPeerConnectionState.RTCPeerConnectionStateConnected;

  void _signalUnavailable() {
    if (_closed) return;
    if (!_establishedLan) {
      _end(DesktopLinkFailure.signaling);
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
      path = selectedPeerPath([
        for (final report in reports) {...report.values.cast<String, Object?>(), 'id': report.id, 'type': report.type},
      ]);
    } catch (_) {
      // Diagnostics can fail while the data channel is still usable.
    }
    if (isOpen && revision == _pathRevision) {
      _path = path;
      _events.add(DesktopPathChanged(path));
      if (_socket?.readyState != WebSocket.open && !_establishedLan) _signalUnavailable();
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
      if (_closed) return;
      try {
        if (!message.isBinary) throw const FormatException('Pocket RPC requires binary frames');
        final packet = _incoming.receive(message.binary);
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

  Future<Json> call(String method, [Json input = const {}]) async {
    final packet = await callBinary(method, input);
    if (packet.bytes != null) throw const FormatException('Unexpected Pocket response bytes');
    return packet.value;
  }

  Future<PocketPacket> callBinary(String method, [Json input = const {}, Uint8List? bytes]) async {
    if (_closed || _rpc?.state != RTCDataChannelState.RTCDataChannelOpen) {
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
    _outbound = send.then<void>((_) {}, onError: (Object _, StackTrace _) => _end(DesktopLinkFailure.direct));
    try {
      final outcomes = await Future.wait<Object?>([result.future.timeout(timeout), send], eagerError: true);
      return outcomes.first as PocketPacket;
    } finally {
      _requests.remove(id);
    }
  }

  Future<void> _sendRequest(Json payload, Uint8List? bytes) async {
    if (_closed) throw const RemoteError('desktop-disconnected');
    final channel = _rpc!;
    for (final frame in _outgoing.encode(payload, bytes)) {
      await channel.send(RTCDataChannelMessage.fromBinary(frame));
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

  Future<void> close() async {
    if (_closed) return;
    _signal('close');
    _closed = true;
    _iceGrace?.cancel();
    _signalWatchdog?.cancel();
    if (!_connected.isCompleted) _connected.complete();
    for (final request in _requests.values) {
      request.completeError(const RemoteError('desktop-disconnected'));
    }
    _requests.clear();
    _incoming.reset();
    await _signalSubscription?.cancel();
    await _rpc?.close();
    await _previewChannel?.close();
    await _peer?.close();
    await _peer?.dispose();
    await _events.close();
    await _previewFrames.close();
    _lan?.close();
    await _socket?.close();
  }
}
