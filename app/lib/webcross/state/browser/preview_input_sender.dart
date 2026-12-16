import 'dart:async';
import 'dart:convert';

import 'package:flutter/scheduler.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../protocol/wire.dart';

/// Owns pending motion for one control grant. Never replay it on a later grant.
class PreviewInputSender {
  PreviewInputSender(this.channel, this.controlId, this.onDisconnect) {
    channel.bufferedAmountLowThreshold = _bufferLimit;
    channel.onBufferedAmountLow = (_) {
      if (_motion != null) _schedule();
    };
  }

  static const _bufferLimit = 64 * 1024;
  final RTCDataChannel channel;
  final String controlId;
  final void Function() onDisconnect;
  int _sequence = 0;
  int? _frame;
  Json? _motion;
  bool _dragging = false;
  bool _disposed = false;

  bool get _open => !_disposed && channel.state == RTCDataChannelState.RTCDataChannelOpen;
  bool get _busy => (channel.bufferedAmount ?? 0) >= _bufferLimit;

  int? input(Json event) {
    if (!_open) return null;
    final type = event['type'];
    if (type == 'move' || type == 'scroll') {
      if (type == 'move' && !_dragging) return null;
      final previous = _motion;
      if (type == 'scroll' && previous?['type'] == 'scroll') {
        event = {
          ...event,
          for (final axis in ['dx', 'dy']) axis: (previous![axis] as num) + (event[axis] as num),
        };
      }
      _motion = event;
      if (!_busy) _schedule();
      return _sequence + 1;
    }

    // The final position travels with up. Never strand a pressed pointer behind buffered motion.
    if (type == 'up' || type == 'cancel') {
      if (!_dragging) return null;
      if (type == 'up' && !_busy) _flush();
      _motion = null;
      _dragging = false;
      return _send(event);
    }
    if (_busy) return null;
    _flush();
    if (type == 'down') _dragging = true;
    return _send(event);
  }

  void endScroll({required bool cancelled}) {
    if (_motion?['type'] != 'scroll') return;
    if (!cancelled) _flush();
    _motion = null;
  }

  void _schedule() {
    _frame ??= SchedulerBinding.instance.scheduleFrameCallback((_) {
      _frame = null;
      _flush();
    });
  }

  void _flush() {
    final event = _motion;
    if (event == null || !_open || _busy) return;
    _motion = null;
    if (event['type'] == 'scroll') {
      final dx = (event['dx'] as num).clamp(-1.0, 1.0);
      final dy = (event['dy'] as num).clamp(-1.0, 1.0);
      if (dx != 0 || dy != 0) _send({...event, 'dx': dx, 'dy': dy});
      return;
    }
    _send(event);
  }

  int? _send(Json event) {
    final sequence = _sequence + 1;
    final payload = jsonEncode({'controlId': controlId, 'sequence': sequence, 'input': event});
    if (payload.length > 8192) return null;
    _sequence = sequence;
    unawaited(
      channel.send(RTCDataChannelMessage(payload)).catchError((Object _) {
        if (_disposed) return;
        if (!_open || event['type'] == 'up' || event['type'] == 'cancel') onDisconnect();
      }),
    );
    return sequence;
  }

  void dispose() {
    _disposed = true;
    _motion = null;
    final frame = _frame;
    if (frame != null) SchedulerBinding.instance.cancelFrameCallbackWithId(frame);
    channel.onBufferedAmountLow = null;
    channel.bufferedAmountLowThreshold = null;
  }
}
