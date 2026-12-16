enum PreviewVideoHealth { waiting, stable, stalled }

class PreviewDecodedRate {
  ({Duration time, int frames})? _previous;

  int? sample(Duration time, int? frames) {
    final previous = _previous;
    _previous = frames == null ? null : (time: time, frames: frames);
    if (frames == null || previous == null || frames < previous.frames || time <= previous.time) return null;
    final seconds = (time - previous.time).inMicroseconds / Duration.microsecondsPerSecond;
    return ((frames - previous.frames) / seconds).round();
  }

  void reset() => _previous = null;
}

class PreviewVideoHealthCheck {
  static const _partialStallFpsThreshold = 12.0;
  static const _minRecoveryResolutionRatio = 0.5;

  int? _sent;
  int? _decoded;
  int _stalledSamples = 0;
  Duration? _lastSample;
  Duration? _stableSince;

  PreviewVideoHealth sample({
    required Duration elapsed,
    required double resolutionRatio,
    required int framesSent,
    required int? framesDecoded,
    Duration maxGap = const Duration(seconds: 4),
    bool detectPartialStall = false,
  }) {
    final last = _lastSample;
    if (last != null && elapsed - last > maxGap) reset();

    final sent = _sent;
    final decoded = _decoded;
    final previousSample = _lastSample;
    final window = previousSample == null ? null : elapsed - previousSample;
    final windowSeconds = window != null && window > Duration.zero
        ? window.inMicroseconds / Duration.microsecondsPerSecond
        : null;
    final waitingForDecode =
        sent != null && framesSent > sent && decoded != null && framesDecoded != null && framesDecoded == decoded;
    _lastSample = elapsed;
    final decodedDelta = decoded != null && framesDecoded != null ? framesDecoded - decoded : null;
    final decodedFps = decodedDelta != null && windowSeconds != null ? decodedDelta / windowSeconds : null;
    final partialStall =
        detectPartialStall &&
        sent != null &&
        decodedDelta != null &&
        framesSent - sent >= 6 &&
        decodedDelta < (framesSent - sent) * 0.85 &&
        (decodedFps == null || decodedFps < _partialStallFpsThreshold);
    _sent = framesSent;
    _decoded = framesDecoded;
    _stalledSamples = waitingForDecode || partialStall ? _stalledSamples + 1 : 0;
    if (_stalledSamples >= 2) return PreviewVideoHealth.stalled;

    if (waitingForDecode || partialStall || resolutionRatio < _minRecoveryResolutionRatio) {
      _stableSince = null;
      return PreviewVideoHealth.waiting;
    }
    final since = _stableSince ??= elapsed;
    if (elapsed - since >= const Duration(seconds: 5)) {
      return PreviewVideoHealth.stable;
    }
    return PreviewVideoHealth.waiting;
  }

  void reset() {
    _sent = null;
    _decoded = null;
    _stalledSamples = 0;
    _lastSample = null;
    _stableSince = null;
  }
}
