import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;

import '../../protocol/wire.dart';

const _allowedValues = {
  'contentHint': {'motion', 'detail'},
  'limitation': {'none', 'cpu', 'bandwidth', 'other'},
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
      'targetWidth',
      'targetHeight',
      'sentBitrate',
      'loss',
      'delivery',
      'rttMs',
      'bufferDelayMs',
      'encodeMs',
      'decodeMs',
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
