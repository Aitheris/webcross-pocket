import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kDebugMode, visibleForTesting;
import 'package:flutter/painting.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../desktop/desktop_repository.dart';
import '../../protocol/pocket_lan.dart';
import '../../protocol/wire.dart';
import 'preview_diagnostics.dart';
import 'preview_video_health.dart';

typedef PreviewVideoStatus = ({int? receivedFrameRate, int? targetFrameRate});

/// Owns exactly one media peer, its renderer and the feedback window.
class PreviewMedia {
  PreviewMedia(
    this.repository, {
    required this.returnToFrames,
    required this._recovering,
    required this.onLive,
    required this.onFailure,
    required this.onDisconnect,
    required this.onControl,
    required this.onQuality,
    required this.onVideoStatusChanged,
    required this.onInputReady,
    required this.display,
  });

  final DesktopRepository repository;
  final void Function() onLive;
  final void Function({bool stalled}) onFailure;
  final void Function() onDisconnect;
  final void Function(Json) onControl;
  final void Function(bool) onQuality;
  final void Function() onVideoStatusChanged;
  final void Function() onInputReady;
  final ({Size size, double refreshRate})? Function() display;
  bool _closed = false;
  Timer? _interruption;
  final bool returnToFrames;
  bool _recovering;
  final id = newWireId();
  String? _inputId;
  RTCPeerConnection? peer;
  RTCDataChannel? input;
  RTCVideoRenderer? renderer;
  final elapsed = Stopwatch()..start();
  final health = PreviewVideoHealthCheck();
  final _decodedRate = PreviewDecodedRate();
  final gathered = Completer<void>();
  Timer? firstFrame;
  bool firstFrameSeen = false;
  bool sampling = false;
  int feedbackSequence = 0;
  PreviewVideoStatus? _videoStatus;
  PreviewVideoStatus? get videoStatus => _videoStatus;

  static const _recoveryWindow = Duration(seconds: 15);

  bool canRetry({required bool stalled}) {
    if (!_recovering) return true;
    // A decode stall can take longer to confirm than the ordinary connection retry window.
    return !stalled && firstFrameSeen && elapsed.elapsed > _recoveryWindow;
  }

  Future<void> open(String fleetId, String pageId, String profile) async {
    firstFrame = Timer(const Duration(seconds: 12), () => onFailure());
    try {
      final renderer = RTCVideoRenderer();
      await renderer.initialize();
      if (_closed) {
        await renderer.dispose();
        return;
      }
      this.renderer = renderer;
      renderer.onFirstFrameRendered = () {
        if (_closed || firstFrameSeen) return;
        firstFrameSeen = true;
        firstFrame?.cancel();
        onLive();
      };
      final peer = await createPeerConnection({'iceServers': repository.link.iceServers});
      if (_closed) {
        await peer.close();
        await peer.dispose();
        return;
      }
      this.peer = peer;
      peer.onTrack = (event) {
        if (!_closed && event.streams.isNotEmpty) {
          renderer.srcObject = event.streams.first;
        }
      };
      peer.onConnectionState = (state) {
        if (_closed) return;
        _interruption?.cancel();
        if (state != RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
          health.reset();
          _decodedRate.reset();
          _setVideoStatus(null);
        }
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
            state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
          onFailure();
        } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
          onDisconnect();
          _interruption = Timer(const Duration(seconds: 3), () => onFailure());
        }
      };
      final input = await peer.createDataChannel('live-input', RTCDataChannelInit()..ordered = true);
      if (_closed) {
        await input.close();
        return;
      }
      this.input = input;
      input.onMessage = (event) {
        if (!event.isBinary) handleMessage(event.text);
      };
      input.onDataChannelState = (state) {
        if (_closed) return;
        if (state == RTCDataChannelState.RTCDataChannelClosed) {
          onFailure();
        } else if (state == RTCDataChannelState.RTCDataChannelOpen && firstFrameSeen) {
          onInputReady();
        }
      };
      await peer.addTransceiver(
        kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
        init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
      );
      peer.onIceGatheringState = (state) {
        if (state == RTCIceGatheringState.RTCIceGatheringStateComplete && !gathered.isCompleted) {
          gathered.complete();
        }
      };
      await peer.setLocalDescription(await peer.createOffer());
      await gathered.future.timeout(const Duration(seconds: 4), onTimeout: () {});
      if (_closed) return;
      final offer = await peer.getLocalDescription();
      if (_closed) return;
      final sdp = offer?.sdp;
      if (sdp == null) throw const FormatException('Missing media offer');
      final address = repository.link.localAddress;
      final answer = await repository.openVideo(
        fleetId,
        pageId,
        id,
        profile,
        address == null ? sdp : pocketLanDescription(sdp, address),
      );
      if (_closed) return;
      await peer.setRemoteDescription(RTCSessionDescription(answer, 'answer'));
    } catch (_) {
      if (!_closed) onFailure();
    }
  }

  void _setVideoStatus(PreviewVideoStatus? status) {
    if (_videoStatus == status) return;
    _videoStatus = status;
    onVideoStatusChanged();
  }

  @visibleForTesting
  void handleMessage(String text) {
    if (_closed) return;
    try {
      final reply = object(jsonDecode(text));
      if (reply['fallback'] == 'stalled') {
        onFailure(stalled: true);
        return;
      }
      if (reply['fallback'] == 'bandwidth') {
        onQuality(true);
        return;
      }
      if (reply['quality'] case final quality?) {
        final sample = object(quality);
        if (kDebugMode) {
          logPreviewQuality(sample, refreshRate: display()?.refreshRate, receivedFps: _videoStatus?.receivedFrameRate);
        }
        final ratio = sample['resolutionRatio'];
        final sent = sample['framesSent'];
        final interval = _positiveInt(sample['interval']);
        if (interval == null) return;
        unawaited(
          _observeQuality(
            ratio: ratio is num && ratio > 0 && ratio <= 1 ? ratio.toDouble() : null,
            sent: sent is int && sent >= 0 ? sent : null,
            sequence: sample['feedback'] == true ? _positiveInt(sample['sequence']) : null,
            interval: Duration(milliseconds: interval),
            targetFrameRate: _positiveInt(sample['targetFrameRate']),
          ),
        );
        return;
      }
      onControl(reply);
    } on FormatException {
      return;
    }
  }

  static int? _positiveInt(Object? value) => value is int && value > 0 ? value : null;

  Future<void> _observeQuality({
    required double? ratio,
    required int? sent,
    required int? sequence,
    required Duration interval,
    required int? targetFrameRate,
  }) async {
    final peer = this.peer;
    if (!firstFrameSeen ||
        sampling ||
        peer?.connectionState != RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
      return;
    }
    sampling = true;
    final reports = await peer!.getStats().catchError((Object _) => <StatsReport>[]);
    sampling = false;
    if (_closed || peer.connectionState != RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
      return;
    }
    final video = reports.where((report) {
      final kind = report.values['kind'] ?? report.values['mediaType'];
      return report.type == 'inbound-rtp' && (kind == 'video' || report.values.containsKey('framesDecoded'));
    }).firstOrNull;
    final values = video?.values;
    final decoded = _previewCounter(values?['framesDecoded'])?.toInt();
    final now = elapsed.elapsed;
    final measuredRate = _decodedRate.sample(now, decoded);
    final reportedRate = _previewCounter(values?['framesPerSecond']);
    _setVideoStatus((
      receivedFrameRate: measuredRate ?? (reportedRate != null && reportedRate >= 0 ? reportedRate.round() : null),
      targetFrameRate: targetFrameRate ?? _videoStatus?.targetFrameRate,
    ));
    final display = this.display();
    final input = this.input;
    if (sequence != null &&
        sequence > feedbackSequence &&
        display != null &&
        input?.state == RTCDataChannelState.RTCDataChannelOpen) {
      feedbackSequence = sequence;
      final packet = <String, Object?>{
        'sequence': sequence,
        'width': display.size.width.round(),
        'height': display.size.height.round(),
        'refreshRate': display.refreshRate,
      };
      const fields = {
        'packetsReceived': 'received',
        'packetsLost': 'lost',
        'framesDecoded': 'decoded',
        'framesRendered': 'rendered',
        'totalDecodeTime': 'decodeTime',
        'jitterBufferDelay': 'bufferTime',
        'jitterBufferEmittedCount': 'emitted',
        'totalInterFrameDelay': 'frameTime',
        'totalSquaredInterFrameDelay': 'squaredFrameTime',
      };
      for (final field in fields.entries) {
        final value = _previewCounter(values?[field.key]);
        if (value != null) packet[field.value] = value;
      }
      await input!.send(RTCDataChannelMessage(jsonEncode({'previewFeedback': packet}))).catchError((Object _) {});
      if (_closed) return;
    }
    if (ratio == null || sent == null) return;
    final health = this.health.sample(
      elapsed: now,
      resolutionRatio: ratio,
      framesSent: sent,
      framesDecoded: decoded,
      maxGap: interval * 2,
      detectPartialStall: sequence != null,
    );
    if (health == PreviewVideoHealth.stalled) {
      onQuality(true);
    } else if (health == PreviewVideoHealth.stable) {
      if (now > _recoveryWindow) _recovering = false;
      onQuality(false);
    }
  }

  static num? _previewCounter(Object? value) {
    final parsed = value is num ? value : num.tryParse(value.toString());
    if (parsed != null && parsed.isFinite) return parsed;
    return null;
  }

  Future<String> openInput(String fleetId, String pageId) async {
    final subscription = newWireId();
    _inputId = subscription;
    await repository.openInput(fleetId, pageId, subscription);
    return subscription;
  }

  Future<void> closeInput({bool release = false}) async {
    final subscription = _inputId;
    if (subscription == null) return;
    if (release) await repository.releaseControl(subscription);
    _inputId = null;
    await repository.closeLive(subscription);
  }

  Future<void> close() async {
    _closed = true;
    _interruption?.cancel();
    firstFrame?.cancel();
    if (!gathered.isCompleted) gathered.complete();
    final closed = Future.wait([closeInput(), repository.closeLive(id)]);
    final video = renderer;
    if (video != null) video.srcObject = null;
    await peer?.close().catchError((Object _) {});
    await Future.wait([
      closed,
      if (video != null) video.dispose().catchError((Object _) {}),
      if (peer != null) peer!.dispose().catchError((Object _) {}),
    ]);
  }
}
