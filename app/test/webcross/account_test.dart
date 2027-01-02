import 'dart:convert';

import 'package:dsh_app/secrets/secure_storage.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/ui/common/overview_card.dart';
import 'package:dsh_app/webcross/account/account_repository.dart';
import 'package:dsh_app/webcross/desktop/browser_models.dart';
import 'package:dsh_app/webcross/protocol/wire.dart';
import 'package:dsh_app/webcross/state/account_state.dart';
import 'package:dsh_app/webcross/ui/account/account_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../shell/golden_harness.dart';

const _deviceId = '550e8400-e29b-41d4-a716-446655440000';
const _account = 'webcross.account.account-for-tests.';
final _accountOrigin = Uri.parse('https://account.webcross.ai');
const _prefix = '/api/v1/pocket';

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'dsh.account': 'separate'});
  });

  test('官方模板按页读取摘要，按需加载详情并通过远程问答配置任务', () async {
    const summary = {
      'id': 'orders',
      'name': 'Orders',
      'description': 'Review orders',
      'platforms': ['Store'],
      'suggestedSchedule': 'Daily',
      'actionScope': 'Read only',
    };
    final repository = WebCrossAccountRepository(
      origin: _accountOrigin,
      os: 'ios',
      language: () => 'zh',
      storage: const AppSecureStorage(FlutterSecureStorage()),
      client: MockClient((request) async {
        expect(request.headers['Accept-Language'], 'ja');
        expect(request.headers['X-WebCross-Client'], 'pocket');
        expect(request.headers.containsKey('Authorization'), isFalse);
        if (request.url.path == '/api/v1/automation-templates') {
          expect(request.url.queryParameters, {'page': '2'});
          return _json({
            'page': 2,
            'pageSize': 1,
            'total': 2,
            'items': [summary],
          });
        }
        expect(request.url.path, '/api/v1/automation-templates/orders');
        return _json({
          ...summary,
          'setupInstruction': 'Confirm before schedule_create with new_once.',
          'presets': [
            {
              'label': 'Daily',
              'modules': ['Orders'],
            },
          ],
          'groups': [
            {
              'label': 'Shop',
              'inputs': [
                {
                  'key': 'modules',
                  'label': 'Tasks',
                  'type': 'multiselect',
                  'options': ['Orders'],
                  'required': true,
                },
                {
                  'key': 'returns',
                  'label': 'Returns',
                  'type': 'boolean',
                  'required': true,
                  'defaultValue': false,
                  'visibleWhen': {'key': 'modules', 'contains': 'Orders'},
                },
              ],
            },
          ],
          'steps': ['Review'],
          'environment': 'required-page',
          'outputs': ['Report'],
          'prerequisites': ['Sign in'],
          'taskInstruction': 'Report late orders',
        });
      }),
    );
    final page = await repository.automationTemplates(2, 'ja');
    expect(page.page, 2);
    final item = await repository.automationTemplate(page.items.single.id, 'ja');
    expect(item.groups.single.items.first, contains('Orders'));
    expect(item.presets.single.label, 'Daily');
    expect(item.prompt('ja'), contains('Browser snapshot: null'));
    expect(item.prompt('ja', browsers: []), contains('Browser snapshot: []'));
    final prompt = item.prompt(
      'ja',
      browsers: [
        for (final state in ['online', 'offline'])
          BrowserInstance(
            fleetId: 'shop-$state',
            name: 'Shop $state',
            state: state,
            pagesReady: true,
            pages: [
              BrowserTab(
                'tab',
                'Orders $state',
                Uri.parse('https://shop.test/private?key=secret'),
                true,
                BrowserPageLifecycle.ready,
              ),
            ],
          ).toTemplateChoice(),
      ],
    );
    expect(prompt, contains('Shop offline'));
    expect(prompt, contains('Orders online'));
    expect(prompt, contains('shop.test'));
    expect(prompt, isNot(contains('Orders offline')));
    expect(prompt, isNot(contains('secret')));
    expect(prompt, contains('report in ja'));
    expect(prompt, contains('"defaultValue":false'));
    expect(prompt, contains('visibleWhen'));
    for (final part in [
      'Report late orders',
      'ask_user_question',
      'Scheduled execution environment: required-page',
      'schedule_create',
      'new_once',
    ]) {
      expect(prompt, contains(part));
    }
  });

  test('设备列表区分空闲、占用和离线，地址不作为连接凭据', () async {
    final account = WebCrossAccountRepository(
      origin: _accountOrigin,
      os: 'ios',
      language: () => 'zh',
      storage: const AppSecureStorage(FlutterSecureStorage()),
      client: MockClient((request) async {
        if (request.url.path.endsWith('/auth/login'))
          return _json({
            'accessToken': 'test',
            'refreshToken': 'refresh',
            'expiresIn': 3600,
            'account': {'id': 'owner'},
          });
        expect(request.url.path, '$_prefix/computers');
        return _json({
          'computers': [
            for (final id in ['free', 'busy', 'offline'])
              {
                'id': id,
                'name': id,
                'platform': 'macos',
                'online': id != 'offline',
                if (id == 'busy') ...{'connectionId': 'active', 'occupiedBy': 'tablet'},
              },
          ],
        });
      }),
    );
    await account.initialize();
    await account.login('person@example.org', 'test-password');
    final computers = await account.computers();
    expect(computers.map((item) => item.available), [true, false, false]);
    expect(computers[1].occupiedBy, 'tablet');
  });

  test('单台空闲电脑自动选中，断开后刷新不重连，接管必须确认当前连接', () async {
    var occupied = false;
    final repository = WebCrossAccountRepository(
      origin: _accountOrigin,
      os: 'ios',
      language: () => 'zh',
      storage: const AppSecureStorage(FlutterSecureStorage()),
      client: MockClient((request) async {
        if (request.url.path.endsWith('/auth/login')) {
          return _json({
            'accessToken': 'test',
            'refreshToken': 'refresh',
            'expiresIn': 3600,
            'account': {'id': 'owner'},
          });
        }
        expect(request.url.path, '$_prefix/computers');
        return _json({
          'computers': [
            {
              'id': _deviceId,
              'name': 'Mac',
              'platform': 'macos',
              'online': true,
              if (occupied) ...{'connectionId': 'active', 'occupiedBy': 'tablet'},
            },
          ],
        });
      }),
    );
    final scope = ProviderContainer(overrides: [webCrossAccountRepositoryProvider.overrideWithValue(repository)]);
    addTearDown(scope.dispose);
    await scope.read(activeHostProvider.notifier).ready;
    final controller = scope.read(webCrossAccountProvider.notifier);
    await controller.login('person@example.org', 'test-password');
    await controller.refreshComputers();
    final current = scope.read(webCrossAccountProvider).selected!;
    expect(current.id, _deviceId);
    await controller.disconnected(current, 'userDisconnected');
    await controller.refreshComputers();
    expect(scope.read(webCrossAccountProvider).selected, isNull);
    occupied = true;
    await controller.refreshComputers();
    await controller.chooseComputer(current, takeover: 'stale');
    expect(scope.read(webCrossAccountProvider).selected, isNull);
    await controller.chooseComputer(current, takeover: 'active');
    expect(scope.read(webCrossAccountProvider).selected, current);
    expect(controller.consumeTakeover(current), 'active');
    expect(controller.consumeTakeover(current), isNull);
  });

  test('Password login uses the edited display name and keeps it for subsequent sign-in', () async {
    const storage = AppSecureStorage(FlutterSecureStorage());
    final phoneNames = <String>[];
    final session = {
      'accessToken': 'test-access',
      'refreshToken': 'test-refresh',
      'expiresIn': 3600,
      'account': {'id': 'account-for-tests'},
    };
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '$_prefix/auth/login':
          phoneNames.add(string(object(decode(request.body)['phone']), 'name'));
          return _json(session);
        case '$_prefix/lan/identity':
          return _json({}, 503);
        default:
          fail('Unexpected path: ${request.url.path}');
      }
    });
    addTearDown(client.close);
    WebCrossAccountRepository open() => WebCrossAccountRepository(
      origin: _accountOrigin,
      os: 'android',
      language: () => 'en',
      storage: storage,
      client: client,
      readDeviceModel: () async => ' Test model ',
    );
    final repo = open();
    await repo.initialize();
    expect(repo.phoneName, 'Test model');
    await repo.login('person@example.org', 'test-password');
    await repo.login('person@example.org', 'test-password', deviceName: ' Test phone ');
    final restored = open();
    await restored.initialize();
    expect(restored.phoneName, 'Test phone');
    await restored.login('person@example.org', 'test-password', deviceName: '  ');
    expect(phoneNames, ['Test model', 'Test phone', 'Test phone']);
  });

  testWidgets('已登录的手机可改名，保存失败保留输入，成功后保持登录及选中的电脑', (tester) async {
    const storage = AppSecureStorage(FlutterSecureStorage());
    FlutterSecureStorage.setMockInitialValues({
      'webcross.refresh': 'test-refresh',
      'webcross.account-id': 'account-for-tests',
      'webcross.phone-name': '原手机',
      '${_account}selected': _deviceId,
    });
    var saves = 0;
    final repository = WebCrossAccountRepository(
      origin: _accountOrigin,
      os: 'ios',
      language: () => 'zh',
      storage: storage,
      client: MockClient((request) async {
        switch (request.url.path) {
          case '$_prefix/auth/refresh':
            return _json({
              'accessToken': 'test-access',
              'refreshToken': 'test-refresh',
              'expiresIn': 3600,
              'account': {'id': 'account-for-tests'},
            });
          case '$_prefix/lan/identity':
            return _json({}, 503);
          case '$_prefix/device/name':
            expect(request.method, 'PATCH');
            expect(request.headers['authorization'], 'Bearer test-access');
            expect(decode(request.body), {'name': '新手机'});
            return ++saves == 1 ? _json({'code': 'request-failed'}, 503) : _json({'name': '新手机'});
          default:
            fail('Unexpected request to ${request.url.path}');
        }
      }),
    );
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        brightness: Brightness.light,
        overrides: [webCrossAccountRepositoryProvider.overrideWithValue(repository)],
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(onPressed: () => openWebCrossAccount(context), child: const Text('打开账号')),
          ),
        ),
      ),
    );
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('打开账号');
    expect(find.text('原手机'), findsOneWidget);
    await tap('本机名称');
    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).controller?.text, '原手机');
    await tester.enterText(field, ' 新手机 ');
    await tap('保存');
    expect(find.text('修改本机名称'), findsOneWidget);
    expect(tester.widget<TextField>(field).controller?.text, ' 新手机 ');
    expect(repository.phoneName, '原手机');
    await tap('保存');
    expect(find.text('修改本机名称'), findsNothing);
    expect(find.text('新手机'), findsOneWidget);
    expect(repository.signedIn, isTrue);
    expect(await repository.selectedComputer(), _deviceId);
    expect(await storage.read(key: 'webcross.phone-name'), '新手机');
  });

  testWidgets('账号页隐藏注销入口，注销逻辑仍可重试并清除当前账号的本地连接信息', (tester) async {
    const refreshKey = 'webcross.refresh';
    const storage = AppSecureStorage(FlutterSecureStorage());
    FlutterSecureStorage.setMockInitialValues({
      'dsh.account': 'separate',
      'webcross.account.other.selected': 'retained',
      refreshKey: 'test-refresh',
      '${_account}selected': _deviceId,
    });
    var optionsRequests = 0;
    final submitted = <String>[];
    final repository = WebCrossAccountRepository(
      origin: Uri.parse('https://account.webcross.ai'),
      os: 'ios',
      language: () => 'zh',
      storage: storage,
      client: MockClient((request) async {
        switch (request.url.path) {
          case '$_prefix/auth/refresh':
            return _json({
              'accessToken': 'test-access',
              'refreshToken': 'test-refresh',
              'expiresIn': 3600,
              'account': {'id': 'account-for-tests'},
            });
          case '$_prefix/account/deletion':
            optionsRequests++;
            return _json({'email': 'test@example.org', 'desktops': 2, 'phones': 1});
          case '$_prefix/account/deletion/status':
            expect(request.method, 'GET');
            expect(request.headers['authorization'], 'Bearer test-access');
            return _json({'deleted': true});
          case '$_prefix/lan/identity':
            return _json({}, 503);
          case '$_prefix/account':
            expect(request.method, 'DELETE');
            expect(request.headers['authorization'], 'Bearer test-access');
            submitted.add(string(decode(request.body), 'password'));
            return switch (submitted.length) {
              1 => _json({'code': 'reauthentication-required'}, 401),
              2 => throw http.ClientException('disconnected'),
              _ => _json({'deleted': true}),
            };
          default:
            fail('Unexpected request to ${request.url.path}');
        }
      }),
    );
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        brightness: Brightness.light,
        overrides: [webCrossAccountRepositoryProvider.overrideWithValue(repository)],
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(onPressed: () => openWebCrossAccount(context), child: const Text('打开账号')),
          ),
        ),
      ),
    );

    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    final scope = ProviderScope.containerOf(tester.element(find.text('打开账号')));
    final host = scope.read(activeHostProvider.notifier);
    await tester.runAsync(() => host.ready);
    host.select(HostRef.webrtc(_deviceId));
    await tap('打开账号');
    expect(find.text('注销账号'), findsNothing);
    expect(find.text('退出登录'), findsOneWidget);
    expect(optionsRequests, 0);

    final account = scope.read(webCrossAccountProvider.notifier);
    final options = await account.deletionOptions();
    expect(options?.email, 'test@example.org');
    expect(optionsRequests, 1);
    expect(submitted, isEmpty);

    final errors = <String>[];
    expect(await account.deleteAccount('wrong-password', onError: errors.add), isFalse);
    expect(errors, ['reauthentication-required']);
    expect(scope.read(webCrossAccountProvider).signedIn, isTrue);
    expect(await storage.read(key: refreshKey), 'test-refresh');

    expect(await account.deleteAccount('test-password', onError: errors.add), isTrue);
    expect(errors, ['reauthentication-required']);
    expect(scope.read(webCrossAccountProvider).signedIn, isFalse);
    expect(scope.read(activeHostProvider), isNot(HostRef.webrtc(_deviceId)));
    expect(submitted, ['wrong-password', 'test-password']);
    final remainingKeys = await storage.readAll();
    expect(remainingKeys.keys.any((key) => key.startsWith(_account)), isFalse);
    expect(remainingKeys[refreshKey], isNull);
    expect(remainingKeys['dsh.account'], 'separate');
    expect(remainingKeys['webcross.account.other.selected'], 'retained');
  });

  test('requires a factor before replacement and reuses the verified grant', () async {
    var proofs = 0;
    final repository = WebCrossAccountRepository(
      origin: _accountOrigin,
      os: 'ios',
      language: () => 'en',
      storage: const AppSecureStorage(FlutterSecureStorage()),
      client: MockClient((request) async {
        final data = decode(request.body);
        if (request.url.path == '$_prefix/auth/mfa/verify') {
          proofs++;
          expect(data, {'challengeToken': 'challenge', 'factor': '123456'});
          return _json({'grant': 'verified'});
        }
        expect(request.url.path, '$_prefix/auth/login');
        if (!data.containsKey('grant')) return _json({'status': 'mfa-required', 'challengeToken': 'challenge'});
        expect(data['grant'], 'verified');
        if (!data.containsKey('replacePhoneId')) {
          return _json({
            'code': 'device-limit',
            'details': {
              'deviceLimit': 1,
              'devices': [
                {'id': _deviceId, 'name': 'Old phone', 'platform': 'ios'},
              ],
            },
          }, 409);
        }
        expect(data['replacePhoneId'], _deviceId);
        return _json({
          'accessToken': 'access',
          'refreshToken': 'refresh',
          'expiresIn': 3600,
          'account': {'id': 'owner', 'mfaEnabled': true},
        });
      }),
    );
    await repository.initialize();
    await repository.login('person@example.org', 'password', requestFactor: () async => null);
    expect(repository.signedIn, isFalse);
    await repository.login(
      'person@example.org',
      'password',
      requestFactor: () async => '123456',
      confirmReplacement: (devices) async => devices.single.id,
    );
    expect(proofs, 1);
    expect(repository.mfaEnabled, isTrue);
    expect(repository.signedIn, isTrue);
  });

  test('换机确认后才提交旧手机标识，远程撤销后清除本机登录', () async {
    const storage = AppSecureStorage(FlutterSecureStorage());
    var replacements = 0;
    final repository = WebCrossAccountRepository(
      origin: _accountOrigin,
      os: 'ios',
      language: () => 'zh',
      storage: storage,
      client: MockClient((request) async {
        switch (request.url.path) {
          case '$_prefix/auth/login':
            final data = decode(request.body);
            if (!data.containsKey('replacePhoneId')) {
              return _json({
                'code': 'device-limit',
                'details': {
                  'deviceLimit': 1,
                  'devices': [
                    {'id': _deviceId, 'name': 'Old phone', 'platform': 'ios'},
                  ],
                },
              }, 409);
            }
            expect(data['replacePhoneId'], _deviceId);
            expect(data['password'], 'test-password');
            replacements++;
            return _json({
              'accessToken': 'test-access',
              'refreshToken': 'test-refresh',
              'expiresIn': 3600,
              'account': {'id': 'account-for-tests'},
            });
          case '$_prefix/lan/identity':
            return _json({}, 503);
          case '$_prefix/computers':
            return _json({'code': 'session-invalid'}, 401);
          default:
            fail('Unexpected request to ${request.url.path}');
        }
      }),
    );
    await repository.initialize();
    await repository.login('person@example.org', 'test-password', confirmReplacement: (_) async => null);
    expect(repository.signedIn, isFalse);
    expect(replacements, 0);
    await repository.login(
      'person@example.org',
      'test-password',
      confirmReplacement: (devices) async => devices.single.id,
    );
    expect(repository.signedIn, isTrue);
    expect(replacements, 1);
    await expectLater(repository.computers(), throwsA(isA<RemoteError>()));
    expect(repository.signedIn, isFalse);
    expect(await storage.read(key: 'webcross.refresh'), isNull);
  });

  testWidgets('已登录的电脑和移动设备只展示名称与平台', (tester) async {
    FlutterSecureStorage.setMockInitialValues({'webcross.refresh': 'test-refresh'});
    final repository = WebCrossAccountRepository(
      origin: _accountOrigin,
      os: 'ios',
      language: () => 'zh',
      storage: const AppSecureStorage(FlutterSecureStorage()),
      client: MockClient((request) async {
        switch (request.url.path) {
          case '$_prefix/auth/refresh':
            return _json({
              'accessToken': 'test-access',
              'refreshToken': 'test-refresh',
              'expiresIn': 3600,
              'account': {'id': 'account-for-tests'},
            });
          case '$_prefix/lan/identity':
            return _json({}, 503);
          case '$_prefix/account/devices':
            expect(request.method, 'GET');
            return _json({
              'devices': [
                {'id': _deviceId, 'name': 'Surface-Air.local', 'platform': 'macos'},
              ],
            });
          case '$_prefix/phones':
            expect(request.method, 'GET');
            return _json({
              'current': _deviceId,
              'devices': [
                {'id': _deviceId, 'name': 'Current phone', 'platform': 'ios'},
                {'id': '22222222-2222-4222-8222-222222222222', 'name': 'Other phone', 'platform': 'android'},
              ],
            });
          default:
            fail('Unexpected request to ${request.url.path}');
        }
      }),
    );
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        brightness: Brightness.light,
        overrides: [webCrossAccountRepositoryProvider.overrideWithValue(repository)],
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(onPressed: () => openWebCrossAccount(context), child: const Text('打开账号')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开账号'));
    await tester.pumpAndSettle();

    final dialog = find.byType(AlertDialog);
    for (final (entry, name, platform) in [
      ('已登录的电脑', 'Surface-Air.local', 'macOS'),
      ('其他已登录的移动设备', 'Other phone', 'Android'),
    ]) {
      await tester.tap(find.text(entry));
      await tester.pumpAndSettle();

      expect(dialog, findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.text(name)), findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.text(platform)), findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.text('Current phone')), findsNothing);
      expect(find.descendant(of: dialog, matching: find.text('退出登录')), findsNothing);
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);

      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      expect(find.text('退出登录'), findsOneWidget);
    }

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('已登录的电脑弹框支持多台长名称设备完整换行展示且无内嵌卡片', (tester) async {
    FlutterSecureStorage.setMockInitialValues({'webcross.refresh': 'test-refresh'});
    const first = 'Surface-Air-Office-Workstation.local';
    const second = 'Surface-Pro-Studio-Home.local';
    final repository = WebCrossAccountRepository(
      origin: _accountOrigin,
      os: 'ios',
      language: () => 'zh',
      storage: const AppSecureStorage(FlutterSecureStorage()),
      client: MockClient((request) async {
        switch (request.url.path) {
          case '$_prefix/auth/refresh':
            return _json({
              'accessToken': 'test-access',
              'refreshToken': 'test-refresh',
              'expiresIn': 3600,
              'account': {'id': 'account-for-tests'},
            });
          case '$_prefix/lan/identity':
            return _json({}, 503);
          case '$_prefix/account/devices':
            return _json({
              'devices': [
                {'id': _deviceId, 'name': first, 'platform': 'macos'},
                {'id': '22222222-2222-4222-8222-222222222222', 'name': second, 'platform': 'win32'},
              ],
            });
          default:
            fail('Unexpected request to ${request.url.path}');
        }
      }),
    );
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        brightness: Brightness.light,
        overrides: [webCrossAccountRepositoryProvider.overrideWithValue(repository)],
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(onPressed: () => openWebCrossAccount(context), child: const Text('打开账号')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开账号'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('已登录的电脑'));
    await tester.pumpAndSettle();

    final dialog = find.byType(AlertDialog);
    expect(dialog, findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.byType(Divider)), findsOneWidget);
    expect(tester.widget<Text>(find.text(first)).maxLines, isNull);
    expect(tester.widget<Text>(find.text(second)).maxLines, isNull);
    expect(find.text('macOS'), findsOneWidget);
    expect(find.text('Windows'), findsOneWidget);

    expect(find.descendant(of: dialog, matching: find.text('退出登录')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('登录与刷新解析并持久化账号名称和邮箱，缺字段时兜底保留，登出及失效时清空', () async {
    const storage = AppSecureStorage(FlutterSecureStorage());
    var refreshCount = 0;
    var failSessionInvalid = false;
    final client = MockClient((request) async {
      switch (request.url.path) {
        case '$_prefix/auth/login':
          return _json({
            'accessToken': 'access-1',
            'refreshToken': 'refresh-1',
            'expiresIn': 1,
            'account': {'id': 'account-a', 'name': ' Alice ', 'email': 'alice@example.org', 'mfaEnabled': false},
          });
        case '$_prefix/auth/refresh':
          refreshCount++;
          if (failSessionInvalid) return _json({'code': 'session-invalid'}, 401);
          return _json({
            'accessToken': 'access-$refreshCount',
            'refreshToken': 'refresh-$refreshCount',
            'expiresIn': 1,
            'account': {'id': 'account-a', 'name': 'Alice Lin', 'mfaEnabled': true},
          });
        case '$_prefix/auth/logout':
          return _json({});
        default:
          fail('Unexpected path: ${request.url.path}');
      }
    });
    addTearDown(client.close);

    WebCrossAccountRepository open() => WebCrossAccountRepository(
      origin: _accountOrigin,
      os: 'ios',
      language: () => 'zh',
      storage: storage,
      client: client,
    );

    final repo = open();
    await repo.initialize();
    await repo.login('Alice@Example.org', 'test-password');
    expect(repo.accountName, 'Alice');
    expect(repo.accountEmail, 'alice@example.org');
    expect(await storage.read(key: 'webcross.account-name'), 'Alice');
    expect(await storage.read(key: 'webcross.account-email'), 'alice@example.org');

    final restored = open();
    await restored.initialize();
    expect(restored.accountName, 'Alice');
    expect(restored.accountEmail, 'alice@example.org');

    // Refresh updates name/mfa while preserving cached email when omitted for the same accountId.
    await restored.authorization();
    expect(restored.accountName, 'Alice Lin');
    expect(restored.accountEmail, 'alice@example.org');
    expect(restored.mfaEnabled, isTrue);
    expect(await storage.read(key: 'webcross.account-name'), 'Alice Lin');
    expect(await storage.read(key: 'webcross.account-email'), 'alice@example.org');

    await restored.logout();
    expect(restored.accountName, isNull);
    expect(restored.accountEmail, isNull);
    expect(await storage.read(key: 'webcross.account-name'), isNull);
    expect(await storage.read(key: 'webcross.account-email'), isNull);

    // Fallback: login response omits name/email; normalized login email is cached and preserved on refresh.
    final fallbackClient = MockClient((request) async {
      switch (request.url.path) {
        case '$_prefix/auth/login':
          return _json({
            'accessToken': 'access-f1',
            'refreshToken': 'refresh-f1',
            'expiresIn': 1,
            'account': {'id': 'account-b'},
          });
        case '$_prefix/auth/refresh':
          return _json({
            'accessToken': 'access-f2',
            'refreshToken': 'refresh-f2',
            'expiresIn': 3600,
            'account': {'id': 'account-b'},
          });
        default:
          fail('Unexpected path: ${request.url.path}');
      }
    });
    addTearDown(fallbackClient.close);
    final fallbackRepo = WebCrossAccountRepository(
      origin: _accountOrigin,
      os: 'ios',
      language: () => 'zh',
      storage: storage,
      client: fallbackClient,
    );
    await fallbackRepo.initialize();
    await fallbackRepo.login(' Person@Example.ORG ', 'test-password');
    expect(fallbackRepo.accountName, isNull);
    expect(fallbackRepo.accountEmail, 'person@example.org');
    await fallbackRepo.authorization();
    expect(fallbackRepo.accountEmail, 'person@example.org');
    expect(await storage.read(key: 'webcross.account-name'), isNull);
    expect(await storage.read(key: 'webcross.account-email'), 'person@example.org');

    // session-invalid clears both cached identity keys.
    failSessionInvalid = true;
    await expectLater(repo.login('alice@example.org', 'test-password'), completes);
    await expectLater(repo.authorization(), throwsA(isA<RemoteError>()));
    expect(repo.accountName, isNull);
    expect(repo.accountEmail, isNull);
    expect(await storage.read(key: 'webcross.account-name'), isNull);
    expect(await storage.read(key: 'webcross.account-email'), isNull);
  });

  testWidgets('账号页在概览卡展示昵称与邮箱，仅邮箱时副标题显示已登录', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'webcross.refresh': 'test-refresh',
      'webcross.account-id': 'account-for-tests',
      'webcross.account-name': '张小明',
      'webcross.account-email': 'xiaoming@example.org',
    });
    final repository = WebCrossAccountRepository(
      origin: _accountOrigin,
      os: 'ios',
      language: () => 'zh',
      storage: const AppSecureStorage(FlutterSecureStorage()),
      client: MockClient((request) async => fail('Should not refresh: ${request.url.path}')),
    );
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        brightness: Brightness.light,
        overrides: [webCrossAccountRepositoryProvider.overrideWithValue(repository)],
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(onPressed: () => openWebCrossAccount(context), child: const Text('打开账号')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开账号'));
    await tester.pumpAndSettle();

    final card = find.byType(OverviewCard);
    expect(card, findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('张小明')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('xiaoming@example.org')), findsOneWidget);
    expect(find.text('已登录'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('账号页仅有邮箱时概览卡主显邮箱且副标题显示已登录', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'webcross.refresh': 'test-refresh',
      'webcross.account-id': 'account-for-tests',
      'webcross.account-email': 'only@example.org',
    });
    final emailOnlyRepo = WebCrossAccountRepository(
      origin: _accountOrigin,
      os: 'ios',
      language: () => 'zh',
      storage: const AppSecureStorage(FlutterSecureStorage()),
      client: MockClient((request) async => fail('Should not refresh: ${request.url.path}')),
    );
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        brightness: Brightness.light,
        overrides: [webCrossAccountRepositoryProvider.overrideWithValue(emailOnlyRepo)],
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(onPressed: () => openWebCrossAccount(context), child: const Text('打开账号')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开账号'));
    await tester.pumpAndSettle();

    final emailCard = find.byType(OverviewCard);
    expect(emailCard, findsOneWidget);
    expect(find.descendant(of: emailCard, matching: find.text('only@example.org')), findsOneWidget);
    expect(find.descendant(of: emailCard, matching: find.text('已登录')), findsOneWidget);
  });

  testWidgets('存量已登录账号打开账号页静默刷新回填资料，刷新失败时降级显示已登录', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'webcross.refresh': 'legacy-refresh',
      'webcross.account-id': 'account-for-tests',
    });
    var refreshes = 0;
    final repo = WebCrossAccountRepository(
      origin: _accountOrigin,
      os: 'ios',
      language: () => 'zh',
      storage: const AppSecureStorage(FlutterSecureStorage()),
      client: MockClient((request) async {
        expect(request.url.path, '$_prefix/auth/refresh');
        refreshes++;
        return _json({
          'accessToken': 'test-access',
          'refreshToken': 'new-refresh',
          'expiresIn': 3600,
          'account': {'id': 'account-for-tests', 'name': '老用户', 'email': 'legacy@example.org', 'mfaEnabled': true},
        });
      }),
    );
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        brightness: Brightness.light,
        overrides: [webCrossAccountRepositoryProvider.overrideWithValue(repo)],
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(onPressed: () => openWebCrossAccount(context), child: const Text('打开账号')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开账号'));
    await tester.pumpAndSettle();

    expect(refreshes, 1);
    final card = find.byType(OverviewCard);
    expect(card, findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('老用户')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('legacy@example.org')), findsOneWidget);
    expect(find.text('已开启，请在桌面端管理。'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('存量已登录账号静默刷新失败时降级显示已登录且不弹错', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'webcross.refresh': 'legacy-refresh',
      'webcross.account-id': 'account-for-tests',
    });
    final offlineRepo = WebCrossAccountRepository(
      origin: _accountOrigin,
      os: 'ios',
      language: () => 'zh',
      storage: const AppSecureStorage(FlutterSecureStorage()),
      client: MockClient((request) async {
        expect(request.url.path, '$_prefix/auth/refresh');
        return _json({'code': 'request-failed'}, 503);
      }),
    );
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        brightness: Brightness.light,
        overrides: [webCrossAccountRepositoryProvider.overrideWithValue(offlineRepo)],
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(onPressed: () => openWebCrossAccount(context), child: const Text('打开账号')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开账号'));
    await tester.pumpAndSettle();

    expect(find.byType(OverviewCard), findsNothing);
    expect(find.text('已登录'), findsOneWidget);
    expect(find.text('请求失败，请重试'), findsNothing);
    expect(find.text('退出登录'), findsOneWidget);
  });
}
