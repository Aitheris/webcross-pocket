import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;

import '../../protocol/wire.dart';

const _allowedValues = {
  'decision': {'hold', 'upgrade', 'downgrade', 'rollback'},
  'decisionReason': {
    'warming-up',
    'idle',
    'healthy',
    'neutral',
    'missing',
    'network',
    'codec',
    'delivery',
    'cooldown',
    'observing',
    'no-gain',
    'limit',
    'apply-failed',
  },
  'transport': {'lan', 'direct', 'relay', 'unknown'},
};

void logPreviewQuality(Json sample, {required double? refreshRate, required int? receivedFps}) {
  final metrics = <String, Object?>{
    for (final key in const [
      'targetFrameRate',
      'captureLimit',
      'captureFps',
      'encodedFps',
      'sentFps',
      'decodedFps',
      'width',
      'height',
      'healthyDuration',
      'rttGrowth',
      'spacing',
      'estimatedBitrate',
      'maxBitrate',
    ])
      if (sample[key] is num) key: sample[key],
    'refreshRate': refreshRate,
    'receivedFps': receivedFps,
  };
  if (sample['limitedByNetwork'] case final bool limited) metrics['limitedByNetwork'] = limited;
  for (final entry in _allowedValues.entries) {
    final value = sample[entry.key];
    if (entry.value.contains(value)) metrics[entry.key] = value;
  }
  debugPrint('Pocket preview ${jsonEncode(metrics)}');
}
