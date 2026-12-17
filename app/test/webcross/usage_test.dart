import 'dart:convert';
import 'dart:io';

import 'package:dsh_app/state/android_features.dart';
import 'package:dsh_app/state/market_stats.dart';
import 'package:dsh_app/state/plugins_state.dart';
import 'package:dsh_app/usage/usage_net.dart';
import 'package:dsh_app/usage/usage_stats.dart';
import 'package:dsh_app/webcross/config/app_config.dart';
import 'package:dsh_app/webcross/integration/app_overrides.dart';
import 'package:dsh_app/webcross/usage/usage_controller.dart';
import 'package:dsh_app/webcross/usage/usage_ledger.dart';
import 'package:dsh_app/webcross/usage/usage_repository.dart';
import 'package:dsh_remote/dsh_remote.dart' show RemoteTransportMode;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late DateTime now;
  late ProviderContainer container;
  late SharedPreferences prefs;
  late HttpServer server;
  late List<Map<String, dynamic>> reports;
  late int status;

  ProviderContainer scope(String os) => ProviderContainer(
    overrides: [
      ...webCrossAppOverrides(),
      webCrossAppConfigProvider.overrideWithValue(
        WebCrossAppConfig.parse(environment: 'dev', accountUrl: 'http://127.0.0.1:${server.port}', debug: true),
      ),
      operatingSystemProvider.overrideWithValue(os),
      usageClockProvider.overrideWithValue(() => now),
      pocketOsVersionProvider.overrideWithValue(() async => 16),
      usageEndpointProvider.overrideWith((_) => throw StateError('unexpected upstream endpoint')),
      usageV4EndpointProvider.overrideWith((_) => throw StateError('unexpected upstream V4 endpoint')),
      marketApiClientProvider.overrideWith((_) => throw StateError('unexpected install report')),
      marketStatsFetcherProvider.overrideWith(
        (_) =>
            () async => throw StateError('unexpected market stats fetch'),
      ),
      officialMarketFetcherProvider.overrideWith(
        (_) =>
            () async => throw StateError('unexpected official market fetch'),
      ),
      communityMarketFetcherProvider.overrideWith(
        (_) =>
            (_, {bool refresh = false}) async => throw StateError('unexpected community market fetch'),
      ),
    ],
  );

  setUp(() async {
    final active = UsageBuild.active;
    UsageBuild.active = true;
    addTearDown(() => UsageBuild.active = active);
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    SharedPreferences.setMockInitialValues({
      UsageStatsController.enabledKey: true,
      UsageStatsController.iidKey: 'previous',
    });
    prefs = await SharedPreferences.getInstance();
    now = DateTime.utc(2026, 12, 1, 23, 59);
    status = 204;
    reports = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      expect(request.method, 'POST');
      expect(request.uri.toString(), '/api/v1/reports/pocket-usage');
      expect(request.headers.value(HttpHeaders.authorizationHeader), isNull);
      expect(request.cookies, isEmpty);
      reports.add(jsonDecode(await utf8.decoder.bind(request).join()) as Map<String, dynamic>);
      request.response.statusCode = status;
      await request.response.close();
    });
    container = scope('android');
  });

  tearDown(() async {
    container.dispose();
    await server.close(force: true);
  });

  test('默认开启，关闭后重启仍关闭，安装和模型事件不进入上游', () async {
    var usage = container.read(usageStatsProvider.notifier);
    expect(usage, isA<PocketUsageController>());
    await Future<void>.delayed(Duration.zero);
    expect(container.read(usageStatsProvider).collecting, isTrue);
    await usage.setEnabled(false);
    container.dispose();
    container = scope('android');
    usage = container.read(usageStatsProvider.notifier);
    await Future<void>.delayed(Duration.zero);
    await usage.markNoticed();
    usage.count(UsageCount.turns);
    usage.tokens(1, 2);
    usage.plugins(4);
    await usage.foreground();
    expect(container.read(usageStatsProvider).collecting, isFalse);
    expect(usage.observesDaily, isFalse);
    expect(prefs.containsKey(PocketUsageController.storageKey), isFalse);
    await usage.setEnabled(true);
    expect(usage.observesChatLogUsage, isFalse);
    expect(usage.beginOperation(UsageOperation.pluginInstall), isNull);
    await container.read(marketEngagementProvider.notifier).reportInstall('plugin/test');
    await container.read(marketEngagementProvider.notifier).toggleLike('plugin:test');
    await container.read(marketEngagementProvider.notifier).setReactions('plugin:test', ['useful']);
    expect((await container.read(marketStatsProvider.future)).plugins, isEmpty);
    expect((await container.read(officialMarketProvider.future)).entries, isEmpty);
    expect((await container.read(marketCatalogProvider.future)).entries, isEmpty);
    expect(container.read(marketEngagementProvider.notifier), isA<PocketMarketController>());
    await usage.setEnabled(false);
    expect(reports, isEmpty);
  });

  test('跨日只发送已完成日报，失败重试保留原标识，撤回后清空并轮换', () async {
    final usage = container.read(pocketUsageProvider)!;
    await usage.setEnabled(true);
    usage.count(UsageCount.turns);
    usage.count(UsageCount.voice);
    usage.record(PocketMetric.connectionSuccess, path: RemoteTransportMode.lan);
    usage.record(PocketMetric.connectionSuccess, path: RemoteTransportMode.turn);
    usage.record(PocketMetric.connectionFailure);
    usage.record(PocketMetric.browserPreviews);
    usage.record(PocketMetric.browserControls);
    await usage.foreground();
    expect(reports, isEmpty);
    now = now.add(const Duration(minutes: 2));
    status = 503;
    await usage.foreground();
    expect(reports.single.keys, unorderedEquals(['day', 'platform', 'appVersion', 'osVersion', 'usageId', 'counts']));
    expect(reports.single['day'], '2026-12-01');
    expect(reports.single['usageId'], isNot('previous'));
    expect(reports.single['platform'], 'android');
    expect(reports.single['counts'], {
      'connectionSuccess': 2,
      'connectionFailure': 1,
      'lanConnections': 1,
      'remoteConnections': 1,
      'chatTurns': 1,
      'browserPreviews': 1,
      'browserControls': 1,
    });
    status = 204;
    await usage.foreground();
    await usage.foreground();
    expect(reports.length, 2);
    expect(reports.first, reports.last);
    await usage.setEnabled(false);
    expect(prefs.containsKey(PocketUsageController.storageKey), isFalse);
    now = now.add(const Duration(days: 1));
    await usage.foreground();
    await usage.setEnabled(true);
    final ledger = PocketLedger.parse(prefs.getString(PocketUsageController.storageKey)!);
    expect(ledger.days.values.single.usageId, isNot(reports.first['usageId']));
    expect(reports.length, 2);
  });

  test('iOS 恢复授权和离线队列，过期日报不再补发', () async {
    container.dispose();
    container = scope('ios');
    final usage = container.read(pocketUsageProvider)!;
    await usage.setEnabled(true);
    usage.count(UsageCount.turns);
    container.dispose();
    now = now.add(const Duration(days: 1));
    container = scope('ios');
    final restored = container.read(pocketUsageProvider)!;
    await restored.setEnabled(true);
    expect(reports.single['platform'], 'ios');
    expect(reports.single['counts']['chatTurns'], 1);
    now = now.add(const Duration(days: 8));
    await restored.foreground();
    expect(reports.length, 1);
  });

  test('仅前台建立日报，限流时保留待报项，无效报文不再重试', () async {
    final usage = container.read(pocketUsageProvider)!;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await usage.setEnabled(true);
    await usage.foreground();
    expect(prefs.containsKey(PocketUsageController.storageKey), isFalse);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await usage.foreground();
    expect(container.read(usageStatsProvider).noticed, isTrue);
    expect(container.read(usageStatsProvider).v4Noticed, isTrue);
    now = now.add(const Duration(days: 1));
    status = 429;
    await usage.foreground();
    status = 400;
    await usage.foreground();
    await usage.foreground();
    expect(reports, hasLength(2));
    expect(reports.first, reports.last);
    expect(reports.first['day'], '2026-12-01');
  });

  test('统计标识按完整统计日轮换', () {
    final ledger = PocketLedger();
    PocketDay day(int offset) => ledger.today(now.add(Duration(days: offset)), 'ios', '1.9.2', 26);
    final first = day(0).usageId;
    expect(day(89).usageId, first);
    expect(day(90).usageId, isNot(first));
    expect(ledger.days.length, 2);
  });
}
