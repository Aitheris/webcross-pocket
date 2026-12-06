import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../desktop/browser_models.dart';
import '../../desktop/desktop_repository.dart';
import '../../protocol/wire.dart';
import '../desktop_controller.dart';
import 'preview_video_health.dart';

final liveBrowserPreviewProvider = Provider.autoDispose.family<LiveBrowserPreview?, BrowserLocation>((ref, target) {
  final desktop = desktopControllerProvider(target.computer);
  final enabled = ref.watch(
    desktop.select((state) {
      final snapshot = state.snapshot;
      if (state.status != LinkStatus.online || snapshot == null || snapshot.locked) {
        return false;
      }
      return snapshot.browsers.any(
        (browser) =>
            browser.fleetId == target.fleetId &&
            browser.hasLivePages &&
            browser.pages.any((page) => page.pageId == target.pageId),
      );
    }),
  );
  if (!enabled) return null;
  final preview = LiveBrowserPreview(ref.read(desktop.notifier).repository, target.fleetId, target.pageId);
  ref.onDispose(preview.dispose);
  return preview;
});

enum PreviewProfile { detail, fullscreen }

enum PreviewMode { live, lowFrequency }

class _Media {
  _Media({required this.returnToFrames});

  final bool returnToFrames;
  final id = newWireId();
  RTCPeerConnection? peer;
  RTCDataChannel? input;
  RTCVideoRenderer? renderer;
  final elapsed = Stopwatch()..start();
  final health = PreviewVideoHealthCheck();
  final gathered = Completer<void>();
  Timer? firstFrame;
  bool firstFrameSeen = false;
  bool sampling = false;
}

class LiveBrowserPreview extends ChangeNotifier {
  static const textInputLimit = 2048;

  LiveBrowserPreview(this.repository, this.fleetId, this.pageId) {
    _frames = repository.link.previewFrames.listen(_receiveFrame);
  }

  final DesktopRepository repository;
  final String fleetId;
  final String pageId;
  late final StreamSubscription<Uint8List> _frames;
  PreviewProfile? _profile;
  _Media? _media;
  Future<void> _closing = Future.value();
  Timer? _frameExpiry;
  Timer? _interruption;
  String? _framesId;
  String? _controlId;
  BytesBuilder? _incoming;
  int _incomingIndex = 0;
  int _incomingCount = 0;
  int _incomingSequence = 0;
  int _lastFrameSequence = 0;
  int _controlRequest = 0;
  String? _revokedControl;
  int _sequence = 0;
  ({int sequence, Completer<String?> result})? _pendingCopy;
  int? _frameSequence;
  bool _disposed = false;
  bool _live = false;
  PreviewMode _mode = PreviewMode.live;
  bool _poorQuality = false;
  bool _liveUnavailable = false;
  bool _snapshotRequested = false;
  bool _changingControl = false;

  bool get live => _live;
  PreviewMode get mode => _mode;
  bool get poorQuality => _live && _poorQuality;
  bool get liveUnavailable => _liveUnavailable;
  bool get connectingLive => _mode == PreviewMode.live && _media != null && !_live;
  bool get loading => frame == null && (connectingLive || _framesId != null);
  bool get lowFrequency => _mode == PreviewMode.lowFrequency && frame != null && _framesId != null;
  bool get controlling => _controlId != null;
  bool get canControl =>
      _profile == PreviewProfile.fullscreen && _live && _media?.input?.state == RTCDataChannelState.RTCDataChannelOpen;
  bool get changingControl => _changingControl;
  RTCVideoRenderer? get renderer => _live ? _media?.renderer : null;
  PreviewFrame? _frame;
  PreviewFrame? get frame => _frame;

  Json get _target => {'fleetId': fleetId, 'pageId': pageId};

  void show(PreviewProfile profile) {
    if (_disposed || _profile == profile) return;
    _profile = profile;
    final active = _media;
    final returnToFrames = active?.returnToFrames == true && !_live;
    if (active != null) _retire(active);
    if (_mode == PreviewMode.lowFrequency) {
      unawaited(_startFrames());
    } else if (!_liveUnavailable) {
      unawaited(_open(returnToFrames: returnToFrames));
    }
    notifyListeners();
  }

  void selectMode(PreviewMode mode) {
    if (_disposed || _mode == mode) return;
    _mode = mode;
    _liveUnavailable = false;
    _snapshotRequested = false;
    if (mode == PreviewMode.lowFrequency) {
      final attempt = _media;
      if (attempt != null) _retire(attempt);
      unawaited(_startFrames());
    } else {
      _stopFrames();
      unawaited(_open(returnToFrames: true));
    }
    notifyListeners();
  }

  Future<void> _open({bool returnToFrames = false}) async {
    await _closing;
    final profile = _profile;
    if (_disposed || _media != null || profile == null || _mode != PreviewMode.live) return;
    final attempt = _Media(returnToFrames: returnToFrames);
    _media = attempt;
    notifyListeners();
    attempt.firstFrame = Timer(const Duration(seconds: 12), () => _failed(attempt));
    try {
      final renderer = RTCVideoRenderer();
      await renderer.initialize();
      if (_media != attempt) {
        await renderer.dispose();
        return;
      }
      attempt.renderer = renderer;
      renderer.onFirstFrameRendered = () {
        if (_media != attempt || attempt.firstFrameSeen) return;
        attempt.firstFrameSeen = true;
        attempt.firstFrame?.cancel();
        _becameLive();
      };
      final peer = await createPeerConnection({'iceServers': repository.link.iceServers});
      if (_media != attempt) {
        await peer.close();
        await peer.dispose();
        return;
      }
      attempt.peer = peer;
      peer.onTrack = (event) {
        if (_media == attempt && event.streams.isNotEmpty) {
          renderer.srcObject = event.streams.first;
        }
      };
      peer.onConnectionState = (state) {
        if (_media != attempt) return;
        _interruption?.cancel();
        if (state != RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
          attempt.health.reset();
        }
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
            state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
          _failed(attempt);
        } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
          releaseControl();
          _interruption = Timer(const Duration(seconds: 3), () => _failed(attempt));
        }
      };
      final input = await peer.createDataChannel('pocket-input', RTCDataChannelInit()..ordered = true);
      if (_media != attempt) {
        await input.close();
        return;
      }
      attempt.input = input;
      input.onMessage = (event) {
        if (_media != attempt || event.isBinary) return;
        try {
          final reply = object(jsonDecode(event.text));
          if (reply['fallback'] == 'bandwidth') {
            _setPoorQuality(true);
            return;
          }
          if (reply['quality'] case final quality?) {
            final sample = object(quality);
            final ratio = sample['resolutionRatio'];
            final sent = sample['framesSent'];
            if (ratio is num && ratio > 0 && ratio <= 1 && sent is int && sent >= 0) {
              unawaited(_observeQuality(attempt, ratio.toDouble(), sent));
            }
            return;
          }
          if (reply['clipboard'] case final data?) {
            final clipboard = object(data);
            final pending = _pendingCopy;
            if (pending != null && clipboard['controlId'] == _controlId && clipboard['sequence'] == pending.sequence) {
              final text = clipboard['text'];
              _finishCopy(text is String ? text : null);
            }
            return;
          }
          final revoked = string(reply, 'revoked');
          _revokedControl = revoked;
          if (_controlId == revoked) {
            _controlId = null;
            _finishCopy(null);

            notifyListeners();
          }
        } on FormatException {
          return;
        }
      };
      input.onDataChannelState = (state) {
        if (_media != attempt) return;
        if (state == RTCDataChannelState.RTCDataChannelClosed) {
          _failed(attempt);
        } else if (state == RTCDataChannelState.RTCDataChannelOpen && _live) {
          notifyListeners();
        }
      };
      await peer.addTransceiver(
        kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
        init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
      );
      peer.onIceGatheringState = (state) {
        if (state == RTCIceGatheringState.RTCIceGatheringStateComplete && !attempt.gathered.isCompleted) {
          attempt.gathered.complete();
        }
      };
      await peer.setLocalDescription(await peer.createOffer());
      await attempt.gathered.future.timeout(const Duration(seconds: 4), onTimeout: () {});
      if (_media != attempt) return;
      final offer = await peer.getLocalDescription();
      if (_media != attempt) return;
      final sdp = offer?.sdp;
      if (sdp == null) throw const FormatException('Missing media offer');
      final response = await repository.link.call('preview.live.open', {
        ..._target,
        'subscriptionId': attempt.id,
        'offer': sdp,
        'profile': profile.name,
      });
      if (_media != attempt) {
        await _forget('preview.live.close', attempt.id);
        return;
      }
      await peer.setRemoteDescription(RTCSessionDescription(string(response, 'answer'), 'answer'));
    } catch (_) {
      _failed(attempt);
    }
  }

  Future<void> _observeQuality(_Media attempt, double ratio, int sent) async {
    final peer = attempt.peer;
    if (!attempt.firstFrameSeen ||
        attempt.sampling ||
        peer?.connectionState != RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
      return;
    }
    attempt.sampling = true;
    final reports = await peer!.getStats().catchError((Object _) => <StatsReport>[]);
    attempt.sampling = false;
    if (_media != attempt || peer.connectionState != RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
      return;
    }
    int? decoded;
    for (final report in reports) {
      if (report.type != 'inbound-rtp') continue;
      final value = report.values['framesDecoded'];
      if (value is num) decoded = value.toInt();
      if (value is String) decoded = int.tryParse(value);
      if (decoded != null) break;
    }
    final health = attempt.health.sample(
      elapsed: attempt.elapsed.elapsed,
      resolutionRatio: ratio,
      framesSent: sent,
      framesDecoded: decoded,
    );
    if (health == PreviewVideoHealth.stalled) {
      _setPoorQuality(true);
    } else if (health == PreviewVideoHealth.stable) {
      _setPoorQuality(false);
    }
  }

  void _setPoorQuality(bool value) {
    if (_poorQuality == value) return;
    _poorQuality = value;
    notifyListeners();
  }

  void _becameLive() {
    _live = true;
    _liveUnavailable = false;
    _snapshotRequested = false;
    _stopFrames();

    notifyListeners();
  }

  Future<bool> requestControl({String? pauseId}) async {
    final attempt = _media;
    if (!canControl || attempt == null || _changingControl) {
      return false;
    }
    if (controlling) return true;
    final request = ++_controlRequest;
    _changingControl = true;
    notifyListeners();
    try {
      final result = await repository.link.call('preview.live.control', {
        'subscriptionId': attempt.id,
        'enable': true,
        'pauseId': ?pauseId,
      });
      if (_media != attempt || _controlRequest != request) return false;
      final control = string(result, 'controlId');
      if (_revokedControl == control) return false;
      _controlId = control;
      _sequence = 0;

      return true;
    } catch (_) {
      return false;
    } finally {
      if (_media == attempt && _controlRequest == request) {
        _changingControl = false;
        notifyListeners();
      }
    }
  }

  void releaseControl() {
    if (_disposed) return;
    final attempt = _media;
    if (attempt == null || (!controlling && !_changingControl)) return;
    _controlRequest++;
    _controlId = null;
    _finishCopy(null);
    _changingControl = false;

    unawaited(_forget('preview.live.control', attempt.id, disable: true));
    notifyListeners();
  }

  int? input(Json event) {
    final channel = _media?.input;
    final id = _controlId;
    if (id == null || channel == null || channel.state != RTCDataChannelState.RTCDataChannelOpen) {
      return null;
    }
    if ((channel.bufferedAmount ?? 0) > 16 * 1024) {
      if (event['type'] == 'move' || event['type'] == 'scroll') return null;
      releaseControl();
      return null;
    }
    final sequence = _sequence + 1;
    final payload = jsonEncode({'controlId': id, 'sequence': sequence, 'input': event});
    if (payload.length > 8192) return null;
    _sequence = sequence;
    unawaited(
      channel.send(RTCDataChannelMessage(payload)).catchError((Object _) {
        if (_controlId == id) releaseControl();
      }),
    );
    return sequence;
  }

  Future<String?> copySelection() async {
    if (_pendingCopy != null) return null;
    final sequence = input(const {'type': 'copy'});
    if (sequence == null) return null;
    final result = Completer<String?>();
    _pendingCopy = (sequence: sequence, result: result);
    try {
      return await result.future.timeout(const Duration(seconds: 3), onTimeout: () => null);
    } finally {
      if (_pendingCopy?.result == result) _pendingCopy = null;
    }
  }

  void _finishCopy(String? text) {
    final pending = _pendingCopy;
    _pendingCopy = null;
    pending?.result.complete(text);
  }

  void frameDisplayed(PreviewFrame displayed) {
    final id = _framesId;
    final sequence = _frameSequence;
    if (_disposed || frame != displayed || id == null || sequence == null) {
      return;
    }
    _frameSequence = null;
    unawaited(repository.link.acknowledgePreview(id, sequence).catchError((Object _) {}));
  }

  void refresh() {
    if (_disposed) return;
    _snapshotRequested = false;
    if (_mode == PreviewMode.lowFrequency) {
      unawaited(_startFrames());
      return;
    }
    _liveUnavailable = false;
    final attempt = _media;
    final returnToFrames = attempt?.returnToFrames == true && !_live;
    if (attempt != null) _retire(attempt);
    unawaited(_open(returnToFrames: returnToFrames));
    notifyListeners();
  }

  void _failed(_Media attempt) {
    if (_disposed || _media != attempt) return;
    final returnToFrames = attempt.returnToFrames && !_live;
    _retire(attempt);
    _liveUnavailable = true;
    if (returnToFrames) {
      _mode = PreviewMode.lowFrequency;
      unawaited(_startFrames());
    } else {
      _useSnapshot();
    }
    notifyListeners();
  }

  void _retire(_Media attempt) {
    _media = null;
    _live = false;
    _poorQuality = false;
    _controlRequest++;
    _controlId = null;
    _finishCopy(null);
    _revokedControl = null;
    _changingControl = false;
    _interruption?.cancel();
    _closing = _closeMedia(attempt);
  }

  Future<void> _startFrames() async {
    if (_framesId != null || _mode != PreviewMode.lowFrequency || _disposed) return;
    final id = newWireId();
    _framesId = id;
    _lastFrameSequence = 0;
    _expireFrames(id);
    notifyListeners();
    try {
      final result = await repository.link.call('preview.frames.open', {..._target, 'subscriptionId': id});
      if (_framesId != id) {
        await _forget('preview.frames.close', id);
        return;
      }
      if (result['accepted'] == true) return;
    } catch (_) {}
    if (_framesId == id) _useSnapshot();
  }

  void _expireFrames(String id) {
    _frameExpiry?.cancel();
    _frameExpiry = Timer(const Duration(seconds: 8), () {
      if (_framesId == id) _useSnapshot();
    });
  }

  void _useSnapshot() {
    _stopFrames();
    notifyListeners();
    if (frame == null && !_snapshotRequested) {
      _snapshotRequested = true;
      unawaited(_fetchSnapshot());
    }
  }

  Future<void> _fetchSnapshot() async {
    try {
      final still = await repository.preview(fleetId, pageId);
      if (!_disposed && !_live && _framesId == null && frame == null && still != null) {
        _updateFrame(still);
        notifyListeners();
      }
    } catch (_) {
      // The existing unavailable state stays visible when both transports fail.
    }
  }

  void _updateFrame(PreviewFrame? next) {
    final previous = _frame;
    _frame = next;
    if (previous != null) unawaited(MemoryImage(previous.jpeg).evict());
  }

  void _receiveFrame(Uint8List bytes) {
    final id = _framesId;
    if (_disposed || id == null || bytes.length <= 52 || bytes.length > 16 * 1024 + 52) {
      return;
    }
    if (ascii.decode(bytes.sublist(0, 36), allowInvalid: true) != id) return;
    final header = ByteData.sublistView(bytes);
    final sequence = header.getUint32(36);
    final time = header.getFloat64(40);
    final index = header.getUint16(48);
    final count = header.getUint16(50);
    if (count < 1 ||
        count > 16 ||
        index >= count ||
        !time.isFinite ||
        time < 0 ||
        time > 8640000000000000 ||
        sequence <= _lastFrameSequence) {
      return;
    }
    if (index == 0) {
      _incoming = BytesBuilder(copy: false);
      _incomingIndex = 0;
      _incomingCount = count;
      _incomingSequence = sequence;
    }
    final incoming = _incoming;
    if (incoming == null || count != _incomingCount || sequence != _incomingSequence || index != _incomingIndex) {
      return;
    }
    _incomingIndex++;
    incoming.add(Uint8List.sublistView(bytes, 52));
    if (index + 1 != count) return;
    _incoming = null;
    _frameSequence = sequence;
    _lastFrameSequence = sequence;
    _updateFrame(PreviewFrame(incoming.takeBytes(), DateTime.fromMillisecondsSinceEpoch(time.toInt())));
    _expireFrames(id);
    notifyListeners();
  }

  void _stopFrames() {
    final id = _framesId;
    _framesId = null;
    _incoming = null;
    _frameSequence = null;
    _frameExpiry?.cancel();
    if (id != null) unawaited(_forget('preview.frames.close', id));
  }

  Future<void> _forget(String method, String id, {bool disable = false}) async {
    try {
      await repository.link.call(method, {'subscriptionId': id, if (disable) 'enable': false});
    } catch (_) {}
  }

  Future<void> _closeMedia(_Media attempt) async {
    attempt.firstFrame?.cancel();
    if (!attempt.gathered.isCompleted) attempt.gathered.complete();
    unawaited(_forget('preview.live.close', attempt.id));
    final renderer = attempt.renderer;
    if (renderer != null) renderer.srcObject = null;
    unawaited(renderer?.dispose().catchError((Object _) {}));
    await attempt.peer?.close().catchError((Object _) {});
    // The native peer is closed before a retry. Disposing its event streams can finish later.
    unawaited(attempt.peer?.dispose().catchError((Object _) {}));
  }

  @override
  void dispose() {
    _disposed = true;
    _interruption?.cancel();
    _stopFrames();
    final attempt = _media;
    if (attempt != null) _retire(attempt);
    _updateFrame(null);
    unawaited(_frames.cancel());
    super.dispose();
  }
}
