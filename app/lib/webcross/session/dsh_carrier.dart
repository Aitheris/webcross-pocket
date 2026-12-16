import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:dsh_client/dsh_client.dart';

import '../desktop/desktop_link.dart';
import '../protocol/wire.dart';

/// Adapts one verified Pocket connection to the native DSH client.
class WebCrossDshCarrier extends DshCarrier implements SessionUploadCarrier {
  WebCrossDshCarrier(this._link, this._endpoints);

  final DesktopLink _link;
  final Set<String> _endpoints;

  @override
  String get kind => _link.relay ? 'remote-relay' : 'webrtc';

  @override
  bool get supportsSessionUpload => _endpoints.contains('dsh.upload.open');

  @override
  Future<({String receiptId, FileAttachment? file})> stageAttachment(
    String sessionId,
    List<int> bytes, {
    String? name,
    String? mediaType,
  }) async {
    final id = newWireId();
    const chunkBytes = 256 * 1024;
    try {
      await _link.call('dsh.upload.open', {
        'id': id,
        'sessionId': sessionId,
        'name': name ?? 'attachment',
        'size': bytes.length,
        'mediaType': ?mediaType,
      });
      for (var offset = 0; offset < bytes.length; offset += chunkBytes) {
        final end = min(offset + chunkBytes, bytes.length);
        final chunk = bytes is Uint8List
            ? Uint8List.sublistView(bytes, offset, end)
            : Uint8List.fromList(bytes.sublist(offset, end));
        final reply = await _link.callBinary('dsh.upload.chunk', {'id': id, 'offset': offset}, chunk);
        if (reply.bytes != null || reply.value['offset'] != end) {
          throw const DshProtocolException('Unexpected upload offset');
        }
      }
      final result = await _link.call('dsh.upload.finish', {'id': id});
      if (result['ok'] != true) throw DshRemoteException.fromJson(result['error']);
      final value = object(result['value']);
      final receiptId = string(value, 'receiptId');
      if (receiptId.isEmpty) throw const DshProtocolException('Missing upload receipt');
      return (receiptId: receiptId, file: mediaType == null ? FileAttachment.fromJson(object(value['file'])) : null);
    } catch (_) {
      if (_link.isOpen) _link.call('dsh.upload.cancel', {'id': id}).ignore();
      rethrow;
    }
  }

  @override
  DshTracer? get tracer => null;

  @override
  bool get supportsUplink => _endpoints.contains('dsh.stream.send');

  @override
  bool get supportsCommandConfirmation => true;

  @override
  bool allowsEndpoint(String endpoint) => _endpoints.contains(endpoint);

  @override
  Future<RpcResult> call(String endpoint, Json args, {Duration? timeout}) async {
    if (!allowsEndpoint(endpoint)) {
      final code = switch (endpoint) {
        'settings/describe' || 'agentPresets/list' => 'pocket/endpoint-unavailable',
        _ => 'METHOD_NOT_ALLOWED',
      };
      return RpcError(DshRemoteException(code, 'This assistant endpoint is unavailable'));
    }
    final Json result;
    try {
      final input = {'endpoint': endpoint, 'args': args};
      final request = endpoint == 'workspaceFiles/readBytes'
          ? _readWorkspaceBytes(input)
          : _link.call('dsh.call', input);
      result = await (timeout == null ? request : request.timeout(timeout));
    } on Object catch (error) {
      throw DshTransportException('WebCross assistant request failed', error);
    }
    if (result['ok'] == true) return RpcOk(result['value']);
    return RpcError(DshRemoteException.fromJson(result['error']));
  }

  Future<Json> _readWorkspaceBytes(Json input) async {
    final result = await _link.callBinary('dsh.call', input);
    if (result.value['ok'] != true) return result.value;
    return {
      'ok': true,
      'value': {...object(result.value['value']), 'data': result.bytes ?? Uint8List(0)},
    };
  }

  @override
  Future<DshMuxLink> openLink(MuxOptions options) async {
    if (!_link.isOpen) throw const DshTransportException('The paired computer is disconnected');
    return _WebCrossMuxLink(_link, _endpoints);
  }

  @override
  Future<void> close() async {
    // The workspace controller owns the shared desktop connection.
  }
}

class _WebCrossMuxLink implements DshMuxLink {
  _WebCrossMuxLink(this._link, this._endpoints);

  final DesktopLink _link;
  final Set<String> _endpoints;
  final _streams = <String>{};
  StreamSubscription<DesktopLinkEvent>? _events;
  DshMuxFrameHandler? _onFrame;
  bool _closed = false;

  @override
  void start({required DshMuxFrameHandler onFrame, required DshMuxLossHandler onLost}) {
    _onFrame = onFrame;
    _events = _link.events.listen(
      (event) {
        if (_closed) return;
        switch (event) {
          case DesktopDshFrame(:final frame):
            final id = frame['streamId'] as String;
            if (!_streams.contains(id)) return;
            if (frame['type'] != 'item') _streams.remove(id);
            onFrame(frame);
          case DesktopDshClosed() || DesktopDisconnected():
            unawaited(close(1000, 'Assistant connection closed'));
            onLost(const DshCarrierLostException('WebCross assistant connection closed'), null);
          case DesktopStateChanged() || DesktopPathChanged():
            break;
        }
      },
      onDone: () {
        if (_closed) return;
        unawaited(close(1000, 'Computer disconnected'));
        onLost(const DshCarrierLostException('The paired computer disconnected'), null);
      },
    );
  }

  @override
  void open(String streamId, String endpoint, Json payload) {
    if (_closed) return;
    _streams.add(streamId);
    unawaited(_open(streamId, endpoint, object(payload['args'])));
  }

  Future<void> _open(String streamId, String endpoint, Json args) async {
    if (!_endpoints.contains(endpoint)) {
      _failStream(streamId, 'METHOD_NOT_ALLOWED', 'This assistant stream is unavailable');
      return;
    }
    try {
      await _link.call('dsh.stream.open', {'streamId': streamId, 'endpoint': endpoint, 'args': args});
    } on Object {
      _failStream(streamId, 'assistant-unavailable', 'The assistant stream could not open');
    }
  }

  void _failStream(String streamId, String code, String message) {
    if (!_streams.remove(streamId)) return;
    _onFrame?.call({
      'streamId': streamId,
      'type': 'error',
      'error': {'code': code, 'message': message},
    });
  }

  @override
  void cancel(String streamId) {
    if (_streams.remove(streamId)) unawaited(_cancel(streamId));
  }

  Future<void> _cancel(String streamId) async {
    if (!_link.isOpen) return;
    try {
      await _link.call('dsh.stream.cancel', {'streamId': streamId});
    } on Object {
      // The desktop also aborts all streams when the link closes.
    }
  }

  @override
  void sendItem(String streamId, Object? value) => unawaited(_send(streamId, done: false, value: value));

  @override
  void endUplink(String streamId) => unawaited(_send(streamId, done: true));

  Future<void> _send(String streamId, {required bool done, Object? value}) async {
    if (!_streams.contains(streamId)) return;
    try {
      await _link.call('dsh.stream.send', {'streamId': streamId, 'done': done, if (!done) 'value': value});
    } on Object {
      if (!_streams.contains(streamId)) return;
      unawaited(_cancel(streamId));
      _failStream(streamId, 'terminal/unavailable', 'The terminal attachment closed');
    }
  }

  @override
  Future<void> close(int code, String reason) async {
    if (_closed) return;
    _closed = true;
    await _events?.cancel();
    final ids = _streams.toList(growable: false);
    _streams.clear();
    await Future.wait(ids.map(_cancel));
  }
}
