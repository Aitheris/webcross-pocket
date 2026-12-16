import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dsh_app/state/android_features.dart';
import 'package:dsh_app/update/update_http.dart';
import 'package:dsh_app/update/installer.dart';
import 'package:dsh_app/state/update_state.dart';
import 'package:dsh_app/ui/update/update_tiles.dart';
import 'package:dsh_app/webcross/config/app_config.dart';
import 'package:dsh_app/webcross/integration/app_overrides.dart';
import 'package:dsh_app/webcross/update/update_release.dart';
import 'package:dsh_app/webcross/ui/about/about_page.dart';
import 'package:dsh_app/webcross/update/update_client.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../shell/golden_harness.dart';
import '../update/support.dart';

class _WidgetResponse extends UpdateHttpResponse {
  _WidgetResponse(this.payload) : super(status: 200, body: const Stream.empty());
  final String payload;

  @override
  Future<String> text({int maxBytes = 2 * 1024 * 1024, Duration timeout = const Duration(seconds: 20)}) async =>
      payload;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const origin = 'https://account.example';
  const name = 'webcross-pocket-1.2.0-cn.apk';
  const path = '/installers/versions/v1.2.0/android/$name';
  const cos = 'https://cos.example$path';
  const r2 = 'https://r2.example$path';
  const cn = WebCrossDistribution.cn;
  final config = WebCrossAppConfig.parse(environment: 'prod', accountUrl: origin, debug: false);
  final bytes = utf8.encode('signed apk fixture');
  final release = {
    'region': 'cn',
    'platform': 'android',
    'version': '1.2.0',
    'title': '新版本',
    'notes': '## 新功能',
    'publishedAt': '2026-12-16T00:00:00Z',
    'apk': {
      'name': name,
      'versionCode': 10,
      'size': bytes.length,
      'abi': 'arm64',
      'sha256': sha256.convert(bytes).toString(),
      'sources': [
        {'provider': 'cos', 'url': cos},
        {'provider': 'r2', 'url': r2},
      ],
    },
  };
  late FakeHttp http;
  late Directory dir;
  setUp(() {
    SharedPreferences.setMockInitialValues({'update_latest': '{"version":"99.0.0"}'});
    http = FakeHttp();
    dir = Directory.systemTemp.createTempSync('pocket-update-');
    addTearDown(() => dir.deleteSync(recursive: true));
  });
  ProviderContainer app(String os, {WebCrossAppConfig? region, FakeInstaller? installer}) {
    final container = ProviderContainer(
      overrides: [
        ...webCrossAppOverrides(),
        webCrossAppConfigProvider.overrideWithValue(region ?? config),
        operatingSystemProvider.overrideWithValue(os),
        updateHttpProvider.overrideWithValue(http),
        updateInstallerProvider.overrideWithValue(installer ?? FakeInstaller()),
        updateDirectoryProvider.overrideWithValue(() async => dir),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  const endpoint = '$origin/api/v1/pocket/updates/latest?platform=android';
  for (final (primary, secondary) in [('cos', 'r2'), ('r2', 'cos')]) {
    for (final fallback in [false, true]) {
      test('国内首选 $primary，备用 $secondary，切换 $fallback', () async {
        const addresses = {'cos': cos, 'r2': r2};
        final first = addresses[primary]!;
        final second = addresses[secondary]!;
        http.routes[endpoint] = (_, _) => textResponse(
          jsonEncode({
            ...release,
            'apk': {
              ...release['apk'] as Map,
              'sources': [
                {'provider': primary, 'url': first},
                {'provider': secondary, 'url': second},
              ],
            },
          }),
        );
        http.routes[second] = fileRoute(bytes);
        if (!fallback) http.routes[first] = fileRoute(bytes);
        final container = app('android');
        final controller = container.read(appUpdateProvider.notifier);
        await controller.ready;
        expect(container.read(appUpdateProvider).latest, isNull);
        expect(await controller.check(), UpdateCheckPhase.available);
        await controller.startDownload();
        expect(http.urls, [endpoint, endpoint, first, if (fallback) second]);
        final clientHeaders = http.requests.map((request) => request.$2['X-WebCross-Client']);
        expect(clientHeaders, ['pocket', 'pocket', null, if (fallback) null]);
        expect(File('${dir.path}/$name').readAsBytesSync(), bytes);
        expect((await SharedPreferences.getInstance()).getString('update_latest'), '{"version":"99.0.0"}');
      });
    }
  }
  test('海外自动检查只请求海外后台和 R2，安装前再次核对', () async {
    const global = 'https://account.webcross.ai';
    const check = '$global/api/v1/pocket/updates/latest?platform=android';
    const file = 'webcross-pocket-1.2.0-global.apk';
    const source = 'https://r2.example/installers/pocket/releases/global/android/1.2.0/$file';
    final installer = FakeInstaller(
      inspection: const ApkInspection(
        valid: true,
        signatureMatches: true,
        packageName: 'cn.webcrossai.mobile',
        versionName: '1.2.0',
        versionCode: 10,
      ),
    );
    final container = app(
      'android',
      installer: installer,
      region: WebCrossAppConfig.parse(environment: 'prod', distribution: 'global', accountUrl: global, debug: false),
    );
    http.routes[check] = (_, _) => textResponse(
      jsonEncode({
        ...release,
        'region': 'global',
        'apk': {
          ...release['apk'] as Map,
          'name': file,
          'sources': [
            {'provider': 'r2', 'url': source},
          ],
        },
      }),
    );
    http.routes[source] = fileRoute(bytes);
    final controller = container.read(appUpdateProvider.notifier);
    expect(await controller.autoCheckIfDue(), isTrue);
    await controller.startDownload();
    await controller.install();
    expect(installer.installed, ['${dir.path}/$file']);
    expect(http.urls, [check, check, source, check]);
  });
  test('拒绝错区或异常来源，并按版本号发现更新', () async {
    const installed = InstalledApp(versionName: '1.0.0', versionCode: 11, abi: 'arm64');
    final container = app('android', installer: FakeInstaller(app: installed));
    final controller = container.read(appUpdateProvider.notifier);
    for (final data in [
      {...release, 'region': 'global'},
      {
        ...release,
        'apk': {
          ...release['apk'] as Map,
          'sources': [
            {'provider': 'r2', 'url': r2},
          ],
        },
      },
      {
        ...release,
        'apk': {
          ...release['apk'] as Map,
          'sources': [
            {'provider': 'r2', 'url': r2},
            {'provider': 'r2', 'url': r2},
          ],
        },
      },
    ]) {
      http.routes[endpoint] = (_, _) => textResponse(jsonEncode(data));
      expect(await controller.check(), UpdateCheckPhase.unavailable);
    }
    http.routes[endpoint] = (_, _) => textResponse(
      jsonEncode({
        ...release,
        'apk': {...release['apk'] as Map, 'versionCode': 1},
      }),
    );
    expect(await controller.check(), UpdateCheckPhase.available);
    expect(container.read(appUpdateProvider).latest?.version.name, '1.2.0');
    expect(http.urls, [endpoint, endpoint, endpoint, endpoint]);
  });
  test('下载完成后下架，阻止交给系统安装', () async {
    final installer = FakeInstaller();
    final container = app('android', installer: installer);
    final controller = container.read(appUpdateProvider.notifier);
    http.routes[endpoint] = (_, _) => textResponse(jsonEncode(release));
    http.routes[cos] = fileRoute(bytes);
    await controller.check();
    await controller.startDownload();
    expect(container.read(appUpdateProvider).apkHere, isTrue);
    http.routes[endpoint] = (_, _) => textResponse('', status: 204);
    await controller.install();
    expect(installer.installed, isEmpty);
    expect(container.read(appUpdateProvider).latest, isNull);
    expect(http.urls, [endpoint, endpoint, cos, endpoint]);
  });
  test('后台不可用时不回退到上游或沿用已有提示启动下载', () async {
    final container = app('android');
    final controller = container.read(appUpdateProvider.notifier);
    expect(container.read(updateSourcesProvider).metadataEndpoints(), isEmpty);
    http.routes[endpoint] = (_, _) => textResponse(jsonEncode(release));
    await controller.check();
    http.routes.clear();
    expect(await controller.check(), UpdateCheckPhase.unavailable);
    await controller.startDownload();
    expect(http.urls, [endpoint, endpoint, endpoint]);
    expect(dir.listSync(), isEmpty);
  });

  test('更新使用独立请求标识，禁用自动重定向', () {
    final container = ProviderContainer(overrides: webCrossAppOverrides());
    addTearDown(container.dispose);
    final transport = container.read(updateHttpProvider) as IoUpdateHttp;
    expect(transport.followRedirects, isFalse);
    expect(transport.userAgent, 'WebCross Pocket');
  });

  test('下架后不下载旧包', () async {
    http.routes[endpoint] = (_, _) => textResponse(jsonEncode(release));
    final container = app('android');
    final controller = container.read(appUpdateProvider.notifier);
    await controller.check();
    http.routes[endpoint] = (_, _) => textResponse('', status: 204);
    await controller.startDownload();
    expect(http.urls, [endpoint, endpoint]);
    expect(container.read(appUpdateProvider).latest, isNull);
  });
  test('苹果手机只提供商店链接', () async {
    const url = '$origin/api/v1/pocket/updates/latest?platform=ios';
    const page = 'https://apps.apple.com/app/id123456';
    http.routes[url] = (_, _) => textResponse(
      jsonEncode({...release, 'version': '100.0.0', 'platform': 'ios', 'appStoreUrl': page}..remove('apk')),
    );
    final container = app('ios');
    final controller = container.read(appUpdateProvider.notifier);
    expect(await controller.check(), UpdateCheckPhase.available);
    final state = container.read(appUpdateProvider);
    expect(state.noticePage.toString(), page);
    expect(state.installable, isFalse);
    expect(state.asset, isNull);
    await controller.startDownload();
    expect(http.urls, [url]);
  });
  test('拒绝跨平台数据、不可信商店地址及缺少校验值的安装包', () {
    expect(() => parsePocketRelease(release, 'ios', cn), throwsFormatException);
    expect(
      () =>
          parsePocketRelease({...release, 'platform': 'ios', 'appStoreUrl': 'https://example.org/app/id42'}, 'ios', cn),
      throwsFormatException,
    );
    expect(
      () => parsePocketRelease(
        {
          ...release,
          'apk': {...release['apk'] as Map, 'sha256': ''},
        },
        'android',
        cn,
      ),
      throwsFormatException,
    );
  });

  testWidgets('关于页检查苹果更新，展示后台标题和商店按钮', (tester) async {
    usePhoneSurface(tester);
    final http = FakeHttp();
    SharedPreferences.setMockInitialValues({});
    const device = MethodChannel('dsh/usage');
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final launched = <Object?>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(launcher, (call) async {
      launched.add((call.arguments as Map)['url']);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
    messenger.setMockMethodCallHandler(device, (_) async => {'versionName': '1.0.0', 'versionCode': 2});
    addTearDown(() => messenger.setMockMethodCallHandler(device, null));
    const url = '$origin/api/v1/pocket/updates/latest?platform=ios';
    http.routes[url] = (_, _) => _WidgetResponse(
      jsonEncode(
        {
          ...release,
          'platform': 'ios',
          'version': '100.0.0',
          'title': '体验优化',
          'appStoreUrl': 'https://apps.apple.com/app/id123456',
        }..remove('apk'),
      ),
    );
    await tester.pumpWidget(
      goldenApp(
        home: const WebCrossAboutPage(),
        brightness: Brightness.light,
        overrides: [
          managedUpdatesProvider.overrideWithValue(PocketUpdateClient(config, 'ios')),
          operatingSystemProvider.overrideWithValue('ios'),
          updateHttpProvider.overrideWithValue(http),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('检查更新'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('WebCross Pocket 100.0.0'), findsOneWidget);
    expect(find.text('新版本 100.0.0', skipOffstage: false), findsOneWidget);
    expect(find.byType(UpdateBadge, skipOffstage: false), findsNothing);
    expect(find.text('体验优化'), findsOneWidget);
    expect(find.text('前往 App Store'), findsOneWidget);
    expect(find.text('立即更新'), findsNothing);
    await tester.tap(find.text('前往 App Store'));
    await tester.pumpAndSettle();
    expect(launched, ['https://apps.apple.com/app/id123456']);
    http.routes[url] = (_, _) => textResponse('', status: 204);
    await tester.tap(find.text('前往 App Store'));
    await tester.pumpAndSettle();
    expect(launched, hasLength(1));
    expect(find.text('前往 App Store'), findsNothing);
    expect(http.urls, [url, url, url]);
  });
}
