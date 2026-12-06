import 'package:flutter_test/flutter_test.dart';
import 'package:dsh_app/webcross/state/browser/preview_video_health.dart';

void main() {
  test('decoded frame rate reports measured cadence and resets if the counter restarts', () {
    final rate = PreviewDecodedRate();
    expect(rate.sample(Duration.zero, 10), isNull);
    expect(rate.sample(const Duration(seconds: 2), 58), 24);
    expect(rate.sample(const Duration(seconds: 4), 58), 0);
    expect(rate.sample(const Duration(seconds: 6), 2), isNull);
    expect(rate.sample(const Duration(seconds: 8), 32), 15);
    rate.reset();
    expect(rate.sample(const Duration(seconds: 9), 62), isNull);
  });

  late PreviewVideoHealthCheck health;

  setUp(() => health = PreviewVideoHealthCheck());

  PreviewVideoHealth sample(int second, int sent, int decoded, {double ratio = 1}) => health.sample(
    elapsed: Duration(seconds: second),
    resolutionRatio: ratio,
    framesSent: sent,
    framesDecoded: decoded,
  );

  test('a single decoded frame cannot hide a continuing stall', () {
    expect(sample(0, 1, 1), PreviewVideoHealth.waiting);
    expect(sample(2, 18, 1), PreviewVideoHealth.waiting);
    expect(sample(4, 42, 1), PreviewVideoHealth.stalled);
  });

  test('a static page can recover only after five seconds of good quality', () {
    expect(sample(0, 1, 1), PreviewVideoHealth.waiting);
    expect(sample(2, 1, 1), PreviewVideoHealth.waiting);
    expect(sample(4, 1, 1), PreviewVideoHealth.waiting);
    expect(sample(5, 1, 1), PreviewVideoHealth.stable);
  });

  test('reduced resolution and a gap both restart the recovery window', () {
    expect(sample(0, 1, 1), PreviewVideoHealth.waiting);
    expect(sample(2, 10, 10, ratio: 0.80), PreviewVideoHealth.waiting);
    expect(sample(4, 16, 16), PreviewVideoHealth.waiting);
    expect(sample(7, 35, 35), PreviewVideoHealth.waiting);
    expect(sample(12, 56, 56), PreviewVideoHealth.waiting);
    expect(sample(15, 69, 69), PreviewVideoHealth.waiting);
    expect(sample(17, 82, 82), PreviewVideoHealth.stable);
    health.reset();
    expect(sample(18, 93, 93), PreviewVideoHealth.waiting);
  });

  test('LAN reports detect sustained partial delivery and keep the idle baseline', () {
    PreviewVideoHealth lanSample(int seconds, int sent, int decoded) => health.sample(
      elapsed: Duration(seconds: seconds),
      resolutionRatio: 1,
      framesSent: sent,
      framesDecoded: decoded,
      maxGap: const Duration(seconds: 24),
      detectPartialStall: true,
    );

    expect(lanSample(0, 0, 0), PreviewVideoHealth.waiting);
    expect(lanSample(3, 90, 3), PreviewVideoHealth.waiting);
    expect(lanSample(6, 180, 6), PreviewVideoHealth.stalled);
    expect(lanSample(18, 180, 6), PreviewVideoHealth.waiting);
    expect(lanSample(30, 180, 6), PreviewVideoHealth.stable);
  });
}
