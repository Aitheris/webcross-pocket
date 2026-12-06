enum PreviewVideoHealth { waiting, stable, stalled }

class PreviewVideoHealthCheck {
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
  }) {
    final last = _lastSample;
    if (last != null && elapsed - last > const Duration(seconds: 4)) reset();

    final sent = _sent;
    final decoded = _decoded;
    final waitingForDecode =
        sent != null && framesSent > sent && decoded != null && framesDecoded != null && framesDecoded == decoded;
    _lastSample = elapsed;
    _sent = framesSent;
    _decoded = framesDecoded;
    _stalledSamples = waitingForDecode ? _stalledSamples + 1 : 0;
    if (_stalledSamples >= 2) return PreviewVideoHealth.stalled;

    if (waitingForDecode || resolutionRatio < 0.85) {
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
