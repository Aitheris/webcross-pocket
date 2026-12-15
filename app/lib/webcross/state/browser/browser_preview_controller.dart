import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../desktop/browser_models.dart';
import '../../desktop/desktop_repository.dart';
import '../../protocol/wire.dart';
import '../../usage/usage_controller.dart';
import '../desktop_controller.dart';
import 'preview_frames.dart';
import 'preview_media.dart';

// Keep the user's mode across document changes and reconnects on this tab.
final _tabPreviewProvider = Provider.autoDispose.family<LiveBrowserPreview, BrowserLocation>((ref, target) {
  final preview = LiveBrowserPreview(
    target.fleetId,
    target.pageId,
    record: (metric) => ref.read(pocketUsageProvider)?.record(metric),
  );
  ref.onDispose(preview.dispose);
  return preview;
});

final liveBrowserPreviewProvider = Provider.autoDispose.family<LiveBrowserPreview?, BrowserLocation>((ref, target) {
  final desktop = desktopControllerProvider(target.computer);
  final enabled = ref.watch(
    desktop.select((state) {
      final snapshot = state.snapshot;
      if (state.relayed || state.status != LinkStatus.online || snapshot == null || snapshot.locked) {
        return false;
      }
      return snapshot.browsers.any(
        (browser) =>
            browser.fleetId == target.fleetId &&
            browser.hasLivePages &&
            browser.pages.any((page) => page.pageId == target.pageId && page.lifecycle == BrowserPageLifecycle.ready),
      );
    }),
  );
  final preview = ref.watch(_tabPreviewProvider(target));
  preview.attach(enabled ? ref.read(desktop.notifier).repository : null);
  return enabled ? preview : null;
});

enum PreviewProfile { detail, fullscreen }

enum PreviewMode { live, lowFrequency }

enum PreviewKey {
  arrowLeft('ArrowLeft'),
  arrowUp('ArrowUp'),
  arrowDown('ArrowDown'),
  arrowRight('ArrowRight'),
  backspace('Backspace'),
  delete('Delete'),
  enter('Enter'),
  tab('Tab');

  const PreviewKey(this.wireName);

  final String wireName;
}

enum _ControlChange { acquiring, releasing }

class LiveBrowserPreview extends ChangeNotifier {
  static const textInputLimit = 2048;

  LiveBrowserPreview(this.fleetId, this.pageId, {this.record});

  final ValueChanged<PocketMetric>? record;
  bool _previewCounted = false;

  void _firstFrame() {
    if (_previewCounted || !visible || _disposed) return;
    _previewCounted = true;
    record?.call(PocketMetric.browserPreviews);
  }

  DesktopRepository? _repository;

  void attach(DesktopRepository? repository) {
    if (_repository == repository) return;
    final profile = _profile;
    if (profile != null) hide(profile);
    _repository = repository;
  }

  final String fleetId;
  final String pageId;
  PreviewProfile? _profile;
  ({Size size, double refreshRate})? _display;

  void updateDisplay(Size physicalSize, double refreshRate) {
    if (physicalSize.isEmpty || !physicalSize.isFinite || !refreshRate.isFinite || refreshRate <= 0) return;
    _display = (size: physicalSize, refreshRate: refreshRate);
  }

  PreviewMedia? _media;
  Future<void> _closing = Future.value();
  PreviewFrames? _frames;
  String? _controlId;
  int _snapshotRevision = 0;
  int _controlRequest = 0;
  String? _revokedControl;
  int _sequence = 0;
  ({int sequence, Completer<String?> result})? _pendingCopy;
  bool _disposed = false;
  bool _live = false;
  PreviewMode _mode = PreviewMode.live;
  bool _poorQuality = false;
  bool _liveUnavailable = false;
  _ControlChange? _controlChange;

  bool get visible => _profile != null;
  bool get live => _live;
  PreviewMode get mode => _mode;
  bool get poorQuality => _live && _poorQuality;
  bool get liveUnavailable => _liveUnavailable;
  bool get connectingLive => _mode == PreviewMode.live && _media != null && !_live;
  bool get loading => frame == null && (connectingLive || _frames != null);
  bool get lowFrequency => _mode == PreviewMode.lowFrequency && frame != null && _frames != null;
  bool get controlling => _controlId != null;
  bool get canControl =>
      _profile == PreviewProfile.fullscreen && _live && _media?.input?.state == RTCDataChannelState.RTCDataChannelOpen;
  bool get changingControl => _controlChange != null;
  RTCVideoRenderer? get renderer => _live ? _media?.renderer : null;
  PreviewVideoStatus? get videoStatus => _live ? _media?.videoStatus : null;
  PreviewFrame? _frame;
  PreviewFrame? get frame => _frame;

  void hide(PreviewProfile profile) {
    if (_disposed || _profile != profile) return;
    _profile = null;
    _previewCounted = false;
    final attempt = _media;
    if (attempt != null) _retire(attempt);
    _stopFrames();
    _clearFrame();
  }

  void show(PreviewProfile profile) {
    if (_disposed || _profile == profile) return;
    _profile = profile;
    _stopFrames();
    _clearFrame();
    final active = _media;
    final returnToFrames = active?.returnToFrames == true && !_live;
    if (active != null) _retire(active);
    if (_mode == PreviewMode.lowFrequency) {
      unawaited(_startFrames());
    } else {
      _liveUnavailable = false;
      unawaited(_open(returnToFrames: returnToFrames));
    }
    notifyListeners();
  }

  void selectMode(PreviewMode mode) {
    if (_disposed || _mode == mode) return;
    _mode = mode;
    _liveUnavailable = false;
    _clearFrame();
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

  Future<void> _open({bool returnToFrames = false, bool recovering = false}) async {
    final revision = _snapshotRevision;
    await _closing;
    final profile = _profile;
    final repository = _repository;
    if (_disposed || revision != _snapshotRevision || repository == null || profile == null) return;
    if (_media != null || _mode != PreviewMode.live) return;
    late final PreviewMedia attempt;
    attempt = PreviewMedia(
      repository,
      returnToFrames: returnToFrames,
      recovering: recovering,
      onLive: _becameLive,
      onFailure: () => _failed(attempt),
      onDisconnect: releaseControl,
      onControl: _handleControl,
      onQuality: _setPoorQuality,
      onVideoStatusChanged: notifyListeners,
      onInputReady: notifyListeners,
      display: () => _display,
    );
    _media = attempt;
    notifyListeners();
    await attempt.open(fleetId, pageId, profile.name);
  }

  void _handleControl(Json reply) {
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
  }

  void _setPoorQuality(bool value) {
    if (_poorQuality == value) return;
    _poorQuality = value;
    notifyListeners();
  }

  void _becameLive() {
    _firstFrame();
    _live = true;
    _liveUnavailable = false;
    _clearFrame();
    _stopFrames();

    notifyListeners();
  }

  Future<bool> requestControl({String? pauseId}) async {
    final attempt = _media;
    if (!canControl || attempt == null || changingControl) {
      return false;
    }
    if (controlling) return true;
    final request = ++_controlRequest;
    _controlChange = _ControlChange.acquiring;
    notifyListeners();
    try {
      final control = await attempt.repository.acquireControl(attempt.id, pauseId);
      if (_media != attempt || _controlRequest != request || _revokedControl == control) return false;
      _controlId = control;
      record?.call(PocketMetric.browserControls);
      _sequence = 0;
      return true;
    } catch (_) {
      if (_media == attempt && _controlRequest == request) releaseControl();
      return false;
    } finally {
      if (_media == attempt && _controlRequest == request) {
        _controlChange = null;
        notifyListeners();
      }
    }
  }

  void releaseControl() {
    final attempt = _media;
    if (_disposed || attempt == null || _controlChange == _ControlChange.releasing) return;
    if (!controlling && !changingControl) return;
    _controlRequest++;
    _controlId = null;
    _finishCopy(null);
    _controlChange = _ControlChange.releasing;
    unawaited(_release(attempt));
    notifyListeners();
  }

  Future<void> _release(PreviewMedia attempt) async {
    try {
      await attempt.repository.releaseControl(attempt.id);
    } catch (_) {
      _failed(attempt);
      return;
    }
    if (_media == attempt) {
      _controlChange = null;
      notifyListeners();
    }
  }

  bool pressKey(PreviewKey key) => input({'type': 'key', 'key': key.wireName}) != null;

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
    if (frame != displayed) return;
    _firstFrame();
    _frames?.displayed(displayed);
  }

  void refresh() {
    if (_disposed || !visible) return;
    _clearFrame();
    _stopFrames();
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

  void _failed(PreviewMedia attempt) {
    if (_disposed || _media != attempt) return;
    final returnToFrames = attempt.returnToFrames && !_live;
    _retire(attempt);
    final link = attempt.repository.link;
    if (visible &&
        link.isOpen &&
        (!attempt.recovering || (attempt.firstFrameSeen && attempt.elapsed.elapsed > const Duration(seconds: 15)))) {
      notifyListeners();
      unawaited(_open(returnToFrames: returnToFrames, recovering: true));
      return;
    }
    _liveUnavailable = true;
    if (returnToFrames) {
      _mode = PreviewMode.lowFrequency;
      unawaited(_startFrames());
    } else {
      _useSnapshot();
    }
    notifyListeners();
  }

  void _retire(PreviewMedia attempt) {
    _media = null;
    _live = false;
    _poorQuality = false;
    _controlRequest++;
    _controlId = null;
    _finishCopy(null);
    _revokedControl = null;
    _controlChange = null;
    _closing = attempt.close();
  }

  Future<void> _startFrames() async {
    final revision = _snapshotRevision;
    await _closing;
    final repository = _repository;
    if (_disposed || revision != _snapshotRevision || repository == null) return;
    if (!visible || _frames != null || _mode != PreviewMode.lowFrequency) return;
    final frames = PreviewFrames(repository, (frame) {
      _updateFrame(frame);
      notifyListeners();
    }, _useSnapshot);
    _frames = frames;
    notifyListeners();
    await frames.open(fleetId, pageId);
  }

  void _stopFrames() {
    _frames?.close();
    _frames = null;
  }

  void _clearFrame() {
    _snapshotRevision++;
    _updateFrame(null);
  }

  void _useSnapshot() {
    _stopFrames();
    _clearFrame();
    notifyListeners();
    unawaited(_fetchSnapshot(_snapshotRevision));
  }

  Future<void> _fetchSnapshot(int revision) async {
    try {
      final still = await _repository?.preview(fleetId, pageId);
      if (!_disposed && _snapshotRevision == revision && still != null) {
        _updateFrame(still);
        notifyListeners();
      }
    } on Exception {
      // Keep the unavailable state until the user retries.
    }
  }

  void _updateFrame(PreviewFrame? next) {
    final previous = _frame;
    _frame = next;
    if (previous != null) unawaited(MemoryImage(previous.jpeg).evict());
  }

  @override
  void dispose() {
    _disposed = true;
    _stopFrames();
    final attempt = _media;
    if (attempt != null) _retire(attempt);
    _updateFrame(null);
    super.dispose();
  }
}
