import 'dart:async';

import 'package:dsh_remote/dsh_remote.dart' show RemoteTransportMode;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../state/android_features.dart';
import '../../state/app_info.dart';
import '../../state/market_stats.dart';
import '../../usage/usage_ledger.dart' show usageDay;
import '../../usage/usage_stats.dart';
import 'usage_ledger.dart';
import 'usage_repository.dart';

export 'usage_ledger.dart' show PocketMetric;

final pocketUsageProvider = Provider<PocketUsageController?>((ref) {
  final usage = ref.watch(usageStatsProvider.notifier);
  return usage is PocketUsageController ? usage : null;
});

class PocketMarketController extends MarketEngagementController {
  @override
  Future<void> toggleLike(String target, {ItemEngagementStats? currentStats}) async {}

  @override
  Future<void> setReactions(String target, List<String> tags, {ItemEngagementStats? currentStats}) async {}

  @override
  Future<void> reportInstall(String target) async {}
}

class PocketUsageController extends UsageStatsController {
  static const storageKey = 'webcross.usage.daily';
  static const _enabledKey = 'webcross.usage.enabled';
  late Future<void> _ready;
  SharedPreferences? _storage;
  PocketLedger? _active;
  int? _osVersion;
  Future<void>? _sending;

  @override
  UsageStatsState build() {
    ref.onDispose(ref.read(usageResumesProvider)(() => unawaited(foreground())));
    _ready = _restore();
    return const UsageStatsState(enabled: false, noticed: true, v4Noticed: true);
  }

  Future<void> _restore() async {
    try {
      final storage = await SharedPreferences.getInstance();
      if (!ref.mounted) return;
      _storage = storage;
      if (storage.getBool(_enabledKey) ?? true) {
        final saved = storage.getString(storageKey);
        _active = saved == null ? PocketLedger() : PocketLedger.parse(saved);
      }
    } on Object {
      // Storage failure must never opt an installation into collection.
      _active = null;
    }
    if (!ref.mounted) return;
    state = state.copyWith(loaded: true, enabled: _active != null);
    if (_active != null) await foreground();
  }

  @override
  Future<void> setEnabled(bool enabled) async {
    if (!state.loaded) await _ready;
    if (!ref.mounted || _storage == null || enabled == state.enabled) return;
    _active = enabled ? PocketLedger() : null;
    state = state.copyWith(enabled: enabled);
    final saved = _storage!.setBool(_enabledKey, enabled);
    if (enabled) {
      await saved;
      await foreground();
    } else {
      _osVersion = null;
      final removed = _storage!.remove(storageKey);
      await saved;
      await removed;
    }
  }

  DateTime get _utc => ref.read(usageClockProvider)().toUtc();

  @override
  Future<void> foreground() async {
    final ledger = _active;
    if (ledger == null) return;
    final platform = ref.read(operatingSystemProvider);
    if (platform != 'android' && platform != 'ios') return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    final int? version;
    try {
      version = _osVersion ?? await ref.read(pocketOsVersionProvider)();
    } on Exception {
      return;
    }
    if (!ref.mounted || _active != ledger || version == null || version <= 0) return;
    _osVersion = version;
    ledger.today(_utc, platform, AppInfo.version, version);
    await _storage!.setString(storageKey, ledger.encode());
    if (ref.mounted && _active == ledger) await send();
  }

  void record(PocketMetric metric, {RemoteTransportMode? path}) {
    final ledger = _active;
    final os = _osVersion;
    if (ledger == null || os == null) return;
    final day = ledger.today(_utc, ref.read(operatingSystemProvider), AppInfo.version, os);
    day.counts[metric] = day.counts[metric]! + 1;
    if (path != null) {
      final route = path == RemoteTransportMode.lan ? PocketMetric.lanConnections : PocketMetric.remoteConnections;
      day.counts[route] = day.counts[route]! + 1;
    }
    unawaited(_storage!.setString(storageKey, ledger.encode()));
  }

  @override
  Future<void> send() => _sending ??= _submit().whenComplete(() => _sending = null);

  Future<void> _submit() async {
    final ledger = _active;
    if (ledger == null) return;
    final repository = ref.read(pocketUsageRepositoryProvider);
    if (repository == null) return;
    final today = usageDay(_utc);
    for (final report in ledger.days.values.toList()) {
      if (report.day.compareTo(today) >= 0) continue;
      if (!ref.mounted || ledger != _active) return;
      if (!await repository.submit(report)) return;
      if (!ref.mounted || ledger != _active) return;
      ledger.days.remove(report.day);
      await _storage!.setString(storageKey, ledger.encode());
    }
  }

  @override
  void count(UsageCount c) {
    if (c == UsageCount.turns) record(PocketMetric.chatTurns);
  }

  // Leave the inherited token and operation hooks inactive, including Android V4.
  @override
  bool get observesDaily => false;
  @override
  Future<void> markNoticed() async {}
  @override
  void plugins(int installed) {}
  @override
  void tokens(int input, int output) {}
}
