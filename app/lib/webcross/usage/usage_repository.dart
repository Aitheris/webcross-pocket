import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../config/client_headers.dart';
import '../../state/android_features.dart';
import '../../usage/usage_stats.dart';
import '../config/app_config.dart';
import 'usage_ledger.dart';

final pocketOsVersionProvider = Provider<Future<int?> Function()>((ref) {
  if (ref.watch(operatingSystemProvider) == 'ios') {
    return () async => (await ref.read(usageDeviceProvider)()).sdk;
  }
  return () async {
    final version = await const MethodChannel('dsh/app').invokeMethod<String>('getPocketOsVersion');
    return int.tryParse(version?.split('.').first ?? '');
  };
});

final pocketUsageRepositoryProvider = Provider<PocketUsageRepository?>((ref) {
  final config = ref.watch(webCrossAppConfigProvider);
  if (config == null) return null;
  return PocketUsageRepository(config.accountOrigin.resolve('/api/v1/reports/pocket-usage'));
});

class PocketUsageRepository {
  PocketUsageRepository(this.endpoint);
  final Uri endpoint;

  // No account session, cookies, redirects or fallback endpoint.
  Future<bool> submit(PocketDay day) async {
    final client = http.Client();
    try {
      final request = http.Request('POST', endpoint)
        ..followRedirects = false
        ..headers.addAll(pocketClientHeaders)
        ..headers['content-type'] = 'application/json'
        ..bodyBytes = utf8.encode(jsonEncode(day));
      final response = await client.send(request).timeout(UsageStatsController.timeout);
      await response.stream.drain<void>().timeout(UsageStatsController.timeout);
      return response.statusCode == 204 || response.statusCode == 400;
    } on http.ClientException {
      return false;
    } on IOException {
      return false;
    } on TimeoutException {
      return false;
    } finally {
      client.close();
    }
  }
}
