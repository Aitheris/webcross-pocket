import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:dsh_app/links/link_router.dart';
import 'package:dsh_app/secrets/secure_storage.dart';
import 'package:dsh_app/webcross/config/app_config.dart';
import 'package:dsh_app/webcross/integration/app_overrides.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/ui/common/empty_view.dart';
import 'package:dsh_app/ui/common/smooth_size.dart';
import 'package:dsh_app/ui/remote/pairing_page.dart' show pairingScannerProvider;
import 'package:dsh_app/webcross/account/account_models.dart';
import 'package:dsh_app/webcross/account/account_repository.dart';
import 'package:dsh_app/webcross/desktop/browser_models.dart';
import 'package:dsh_app/webcross/protocol/wire.dart';
import 'package:dsh_app/webcross/state/account_state.dart';
import 'package:dsh_app/webcross/ui/account/account_page.dart';
import 'package:dsh_app/webcross/ui/account/pairing_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../shell/golden_harness.dart';

const _binding = '550e8400-e29b-41d4-a716-446655440000';
const _account = 'webcross.account.account-for-tests.';
final _pairOrigin = Uri.parse('https://account.webcross.ai');
const _prefix = '/api/v1/pocket';

const _v4 =
    'AlUOhADim0HUpxZEZlVEAAA2IUa7TNNDN3xnnwd0rknQixio7FtQia9lRVblLeZj2QMDAwMDAwMDAwMD'
    'AwMDAwMDAwMDAwMDAwMDAwMDAwMDsKMFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBaA48F5a'
    'teAwGQKW1q5TeJxAGw0j0GMQ-pfWpHtDmsyco_AiXB2G88OlfnwKoJTpI4Wvw1v6WyL4YGszLJvB2Q_A'
    'qAAC';
const _v6 =
    'A1UOhADim0HUpxZEZlVEAAA2IUa7TNNDN3xnnwd0rknQixio7FtQia9lRVblLeZj2QMDAwMDAwMDAwMD'
    'AwMDAwMDAwMDAwMDAwMDAwMDAwMDsKMFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBXOHdwzp'
    'ksaxycTJsUBqKK4n0K7ZigcJv6qHRJax8pUx_USzFTWfuf7plaEp-Dkg43c0_YnNzffH7OuIiq0AEgX9'
    'ABI0AAAAAAAAAAAAAAAC';

String _qr(String desktopKey, String secret, {int flags = 1}) =>
    _pairLink(encodeKey([flags, ...decodeKey(_v4).sublist(1, 17), ...decodeKey(desktopKey), ...decodeKey(secret)]));

String _pairLink(String fragment) => _pairOrigin.replace(path: '/pocket/pair', fragment: fragment).toString();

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
      origin: _pairOrigin,
      os: 'ios',
      language: () => 'zh',
      storage: const AppSecureStorage(FlutterSecureStorage()),
      client: MockClient((request) async {
        expect(request.headers['Accept-Language'], 'ja');
        expect(request.headers.containsKey('Authorization'), isFalse);
        if (request.url.path == '/api/v1/automation-templates') {
          expect(request.url.queryParameters, {'page': '2'});
          return _json({'page': 2, 'pageSize': 1, 'total': 2, 'items': [summary]});
        }
        expect(request.url.path, '/api/v1/automation-templates/orders');
        return _json({
          ...summary,
          'setupInstruction': 'Confirm before schedule_create with new_once.',
          'presets': [
            {'label': 'Daily', 'modules': ['Orders']},
          ],
          'groups': [
            {
              'label': 'Shop',
              'inputs': [
                {'key': 'modules', 'label': 'Tasks', 'type': 'multiselect', 'options': ['Orders'], 'required': true},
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
    final prompt = item.prompt('ja', browsers: [
      for (final state in ['online', 'offline'])
        BrowserInstance(
          fleetId: 'shop-$state',
          name: 'Shop $state',
          state: state,
          pagesReady: true,
          pages: [
            BrowserTab('tab', 'Orders $state', Uri.parse('https://shop.test/private?key=secret'), true, BrowserPageLifecycle.ready),
          ],
        ).toTemplateChoice(),
    ]);
    expect(prompt, contains('Shop offline'));
    expect(prompt, contains('Orders online'));
    expect(prompt, contains('shop.test'));
    expect(prompt, isNot(contains('Orders offline')));
    expect(prompt, isNot(contains('secret')));
    expect(prompt, contains('report in ja'));
    expect(prompt, contains('"defaultValue":false'));
    expect(prompt, contains('visibleWhen'));
    for (final part in ['Report late orders', 'ask_user_question', 'Scheduled execution environment: required-page', 'schedule_create', 'new_once']) {
      expect(prompt, contains(part));
    }
  });

  test('配对链接解析支持不同地址的入口，并校验路径和公钥', () {
    final key = encodeKey(List.filled(32, 2));
    final secret = encodeKey(List.filled(32, 3));
    final code = _qr(key, secret);
    expect(PairInvite.parse(' $code ').id, _binding);
    final cnCode = code.replaceFirst(_pairOrigin.origin, 'https://account.webcrossai.cn');
    final devCode = code.replaceFirst(_pairOrigin.origin, 'http://localhost:9310');
    expect(PairInvite.parse(cnCode).id, _binding);
    expect(PairInvite.parse(devCode).id, _binding);
    expect(() => PairInvite.parse(code.replaceFirst('/pocket/pair', '/pair')), throwsFormatException);
    for (final flags in [1, 2, 3]) {
      final invite = PairInvite.parse(_qr(key, secret, flags: flags));
      expect(invite.publicInvite, flags != 2);
      expect(invite.localInvite, flags != 1);
      expect(invite.desktopKey, key);
      expect(invite.secret, secret);
      expect(invite.endpoint, isNull);
    }
  });

  test('verifies signed desktop IPv4 and IPv6 pairing vectors', () async {
    final client = MockClient((_) async => fail('Unexpected network request'));
    addTearDown(client.close);
    final repo = WebCrossAccountRepository(
      origin: _pairOrigin,
      os: 'ios',
      language: () => 'en',
      storage: const AppSecureStorage(FlutterSecureStorage()),
      client: client,
    );
    for (final fragment in [_v4, _v6]) {
      final invite = PairInvite.parse(_pairLink(fragment));
      expect(invite.id, _binding);
      expect(invite.desktopKey, 'NiFGu0zTQzd8Z58HdK5J0IsYqOxbUImvZUVW5S3mY9k');
      expect(invite.secret, encodeKey(List.filled(32, 3)));
      expect(invite.publicInvite, fragment == _v6);
      expect(invite.localInvite, isTrue);
      final endpoint = invite.endpoint!;
      expect(endpoint.host, fragment == _v4 ? '192.168.0.2' : 'fd00:1234::2');
      expect(endpoint.port, 45219);
      expect(
        await repo.verify(invite.desktopKey, endpoint.proof!, [
          'pocket-lan-endpoint-v1',
          endpoint.port.toString(),
          endpoint.pin,
          endpoint.host,
        ]),
        isTrue,
      );
    }
  });

  test('rejects legacy, malformed and inconsistent invitations', () {
    final data = decodeKey(_v4);
    for (final fragment in [
      'd.AAAA',
      'not-a-code',
      '$_v4=',
      _v4.substring(1),
      '${_v6}AA',
      for (final flag in [0, 1, 4, 255]) encodeKey([flag, ...data.skip(1)]),
      encodeKey([...data.take(81), 0, 0, ...data.skip(83)]),
      encodeKey([...data.take(7), 0, ...data.skip(8)]),
      encodeKey([...data.take(179), 0xfe, 0x80, ...List.filled(14, 0)]),
    ]) {
      expect(() => PairInvite.parse(_pairLink(fragment)), throwsFormatException);
    }
  });

  group('配对链接输入', () {
    const openPairing = '打开配对';
    const readClipboard = '从剪贴板读取';
    const waiting = '等待电脑确认';
    const invalidCode = '这不是有效的 WebCross 配对码';
    final accountOrigin = Uri.parse('http://192.168.10.9:9310');
    final code = _qr(
      encodeKey(List.filled(32, 2)),
      encodeKey(List.filled(32, 3)),
    ).replaceFirst(_pairOrigin.origin, 'http://localhost:9310');
    late int claims;

    Future<void> tap(WidgetTester tester, String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    Future<void> open(
      WidgetTester tester, {
      bool animations = false,
      String scannedCode = '无效链接',
      bool systemLink = false,
    }) async {
      claims = 0;
      FlutterSecureStorage.setMockInitialValues({'webcross.refresh': 'test-refresh'});
      final repository = WebCrossAccountRepository(
        origin: accountOrigin,
        os: 'ios',
        language: () => 'zh',
        storage: const AppSecureStorage(FlutterSecureStorage()),
        client: MockClient((request) async {
          expect(request.url.origin, accountOrigin.origin);
          switch (request.url.path) {
            case '$_prefix/auth/refresh':
              return _json({
                'accessToken': 'test-access',
                'refreshToken': 'test-refresh',
                'expiresIn': 3600,
                'account': {'id': 'account-for-tests'},
              });
            case '$_prefix/pairings/$_binding/claim':
              claims++;
              return _json({
                'id': _binding,
                'expiresAt': DateTime.now().add(const Duration(minutes: 1)).millisecondsSinceEpoch,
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
          animations: animations,
          overrides: [
            if (systemLink) ...[
              ...webCrossAppOverrides(),
              webCrossAppConfigProvider.overrideWithValue(
                WebCrossAppConfig.parse(environment: 'prod', accountUrl: _pairOrigin.origin, debug: false),
              ),
            ],
            webCrossAccountRepositoryProvider.overrideWithValue(repository),
            pairingScannerProvider.overrideWithValue(
              (_, onCode) => Center(
                child: TextButton(onPressed: () => onCode(scannedCode), child: const Text('模拟扫码')),
              ),
            ),
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  if (systemLink) {
                    final scope = ProviderScope.containerOf(context, listen: false);
                    final links = scope.read(appLinksProvider);
                    links.add(Uri.parse(code).replace(scheme: 'https', host: _pairOrigin.host, port: 443));
                    scope.read(linkRouterProvider).attach(context, toast: fail);
                  } else {
                    openWebCrossPairing(context);
                  }
                },
                child: const Text(openPairing),
              ),
            ),
          ),
        ),
      );
      await tap(tester, openPairing);
    }

    testWidgets('system links require confirmation before submitting an invitation', (tester) async {
      await open(tester, systemLink: true);
      expect(claims, 0);
      expect(find.text('模拟扫码'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, '开始配对'));
      await tester.pumpAndSettle();
      expect(claims, 1);
      expect(find.text(waiting), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('扫码识别无效链接，手动提交无效链接后可就地更正', (tester) async {
      await open(tester, animations: true);
      await tap(tester, '模拟扫码');
      expect(find.text(invalidCode), findsOneWidget);
      expect(claims, 0);

      await tap(tester, '重新扫码');
      final scanner = find.text('模拟扫码');
      final scannerElement = tester.element(scanner);
      await tester.tap(find.text('输入配对链接'));
      await tester.pump();
      final input = find.byType(TextField);
      final panel = find.ancestor(of: input, matching: find.byType(SmoothSize));
      await tester.pump(const Duration(milliseconds: 80));
      final expandingHeight = tester.getSize(panel).height;
      await tester.pumpAndSettle();
      expect(expandingHeight, greaterThan(0));
      expect(expandingHeight, lessThan(tester.getSize(panel).height));
      expect(tester.element(scanner), same(scannerElement));
      expect(find.text('扫描 WebCross 桌面端显示的配对码'), findsOneWidget);
      expect(find.text('请先将电脑上的配对链接复制到手机剪贴板'), findsNothing);
      await tester.enterText(input, '无效链接');
      await tap(tester, '开始配对');
      expect(find.text(invalidCode), findsOneWidget);
      expect(tester.widget<TextField>(input).controller!.text, '无效链接');
      expect(claims, 0);

      await tester.enterText(input, code);
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();
      expect(find.text(waiting), findsOneWidget);
      expect(claims, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('扫码后通过手机配置的局域网入口提交桌面配对邀请', (tester) async {
      await open(tester, scannedCode: code);
      await tap(tester, '模拟扫码');
      expect(claims, 1);
      expect(find.text(waiting), findsOneWidget);
      final emptyView = find.byType(EmptyView);
      final slot = find.ancestor(of: emptyView, matching: find.byType(Center)).first;
      expect(tester.getCenter(emptyView).dx, closeTo(tester.getCenter(slot).dx, 1.0));
      expect(tester.getCenter(emptyView).dy, closeTo(tester.getCenter(slot).dy, 1.0));
      expect(tester.getCenter(emptyView).dy, greaterThan(400));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('一键读取为每次失败提供反馈，有效链接直接提交', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      String? clipboard;
      var denied = false;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method != 'Clipboard.getData') return null;
        if (denied) throw PlatformException(code: 'denied');
        return clipboard == null ? null : {'text': clipboard};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

      await open(tester);
      await tap(tester, readClipboard);
      expect(find.text('剪贴板里没有配对链接'), findsOneWidget);

      denied = true;
      await tap(tester, readClipboard);
      expect(find.text('无法读取剪贴板，请重新复制后再试'), findsOneWidget);

      denied = false;
      clipboard = '无效链接';
      await tap(tester, readClipboard);
      expect(find.text(invalidCode), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text(invalidCode), findsNothing);
      await tap(tester, readClipboard);
      expect(find.text(invalidCode), findsOneWidget);
      expect(claims, 0);

      await tap(tester, '输入配对链接');
      clipboard = code;
      await tester.state<EditableTextState>(find.byType(EditableText)).pasteText(SelectionChangedCause.toolbar);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, code);
      expect(claims, 0);

      await tap(tester, '收起');
      expect(find.byType(TextField), findsNothing);
      await tap(tester, readClipboard);
      expect(find.text(waiting), findsOneWidget);
      expect(claims, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  test('restores the LAN issuer independently of HTTP and rejects a tampered dual-channel endpoint without public fallback', () async {
    const issuer = 'http://localhost:9310';
    final address = Uri.parse('http://192.168.5.20:9310');
    final signer = Ed25519();
    final signingKey = await signer.newKeyPair();
    const storage = AppSecureStorage(FlutterSecureStorage());
    await storage.write(key: 'webcross.refresh', value: 'test-refresh');
    await storage.write(key: 'webcross.account-id', value: 'account-for-tests');
    var identityRequests = 0;
    var publicClaims = 0;
    final client = MockClient((request) async {
      expect(request.url.origin, address.origin);
      switch (request.url.path) {
        case '$_prefix/auth/refresh':
          return _json({
            'accessToken': 'test-access',
            'refreshToken': 'test-refresh',
            'expiresIn': 3600,
            'account': {'id': 'account-for-tests'},
          });
        case '$_prefix/lan/identity':
          identityRequests++;
          expect(request.headers['authorization'], 'Bearer test-access');
          final claims = encodeKey(
            utf8.encode(
              jsonEncode({
                'aud': 'webcross-pocket-lan',
                'role': 'phone',
                'phoneName': 'Test phone',
                'iss': issuer,
                'exp': DateTime.now().add(const Duration(minutes: 1)).millisecondsSinceEpoch ~/ 1000,
                'sub': 'account-for-tests',
                'key': string(decode(request.body), 'key'),
              }),
            ),
          );
          final message = '${encodeKey(utf8.encode('{"alg":"EdDSA"}'))}.$claims';
          final signature = await signer.sign(utf8.encode(message), keyPair: signingKey);
          return _json({
            'assertion': '$message.${encodeKey(signature.bytes)}',
            'key': encodeKey((await signingKey.extractPublicKey()).bytes),
          });
        case '$_prefix/pairings/$_binding/claim':
          publicClaims++;
          return _json({
            'id': _binding,
            'expiresAt': DateTime.now().add(const Duration(minutes: 1)).millisecondsSinceEpoch,
          });
        default:
          fail('Unexpected request to ${request.url.path}');
      }
    });
    addTearDown(client.close);
    final repo = WebCrossAccountRepository(
      origin: address,
      os: 'ios',
      language: () => 'en',
      storage: storage,
      client: client,
    );
    await repo.initialize();
    final tampered = decodeKey(_v6);
    tampered.last ^= 1;
    await expectLater(
      repo.claim(PairInvite.parse(_pairLink(encodeKey(tampered)))),
      throwsA(isA<RemoteError>().having((error) => error.code, 'code', 'permission-denied')),
    );
    expect(publicClaims, 0);
    final local = PairInvite.parse(_pairLink(encodeKey(decodeKey(_v4).take(81).toList())));
    await expectLater(
      repo.claim(local),
      throwsA(isA<RemoteError>().having((error) => error.code, 'code', 'lan-not-discovered')),
    );
    expect(publicClaims, 0);
    final dual = PairInvite.parse(_pairLink(encodeKey(decodeKey(_v6).take(81).toList())));
    expect((await repo.claim(dual)).id, _binding);
    expect(publicClaims, 1);
    expect(identityRequests, 1);
    expect(await storage.read(key: '${_account}lan-identity'), isNotNull);
  });

  test('账号与桌面签名验证贯通，只有通过验证的绑定会恢复', () async {
    final sign = Ed25519();
    final desktop = await sign.newKeyPair();
    final desktopKey = encodeKey((await desktop.extractPublicKey()).bytes);
    final secret = encodeKey(List.filled(32, 3));
    const storage = AppSecureStorage(FlutterSecureStorage());
    var wrongProof = true;
    var loseReceipt = false;
    var claims = 0;
    var bindingReads = 0;
    String? phoneKey;
    String? installation;
    final client = MockClient((request) async {
      if (request.url.path == '$_prefix/auth/login') {
        final input = decode(request.body);
        final phone = object(input['phone']);
        installation = string(phone, 'installationId');
        expect(phone['name'], '测试手机');
      }
      if (request.url.path == '$_prefix/auth/login' || request.url.path == '$_prefix/auth/refresh') {
        return _json({
          'accessToken': 'test-access',
          'refreshToken': 'test-refresh',
          'expiresIn': 3600,
          'account': {'id': 'account-for-tests'},
        });
      }

      expect(request.headers['authorization'], 'Bearer test-access');
      if (request.url.path.endsWith('/claim')) {
        claims++;
        final body = decode(request.body);
        expect(body['secret'], secret);
        final key = phoneKey = string(body, 'phoneKey');
        final proof = string(body, 'proof');
        expect(
          await sign.verify(
            utf8.encode(jsonEncode(['pocket-claim-v1', _binding, desktopKey, key, secret])),
            signature: Signature(
              decodeKey(proof),
              publicKey: SimplePublicKey(decodeKey(key), type: KeyPairType.ed25519),
            ),
          ),
          isTrue,
        );
        if (loseReceipt) throw http.ClientException('Response lost');
        return _json({
          'id': _binding,
          'expiresAt': DateTime.now().add(const Duration(minutes: 1)).millisecondsSinceEpoch,
        });
      }
      if (request.url.path == '$_prefix/bindings') {
        bindingReads++;
        final proof = await sign.sign(
          utf8.encode(jsonEncode(['pocket-binding-v1', _binding, desktopKey, wrongProof ? 'another-phone' : phoneKey])),
          keyPair: desktop,
        );
        return _json({
          'items': [
            {
              'id': _binding,
              'name': '测试电脑',
              'platform': 'macos',
              'desktopKey': desktopKey,
              'phoneKey': phoneKey,
              'desktopProof': encodeKey(proof.bytes),
            },
          ],
        });
      }
      expect(request.url.path, '$_prefix/auth/logout');
      return _json({'revoked': true});
    });

    WebCrossAccountRepository open() => WebCrossAccountRepository(
      origin: Uri.parse('https://account.webcross.ai'),
      os: 'android',
      language: () => 'zh',
      storage: storage,
      client: client,
    );
    final repo = open();
    await repo.initialize();
    await repo.login('person@example.org', 'test-password', deviceName: ' 测试手机 ');
    expect(repo.phoneName, '测试手机');
    expect(installation, matches(r'^[0-9a-f-]{36}$'));
    final receipt = await repo.claim(PairInvite.parse(_qr(desktopKey, secret)));
    expect(receipt.id, _binding);
    expect(await repo.computers(), isEmpty);
    expect(await storage.read(key: '${_account}pairing.binding.$_binding'), isNull);
    expect((await storage.read(key: '${_account}pairing.pending-pair'))?.contains(secret), isFalse);

    await repo.expireClaim(receipt.id);
    expect(await storage.read(key: '${_account}pairing.pending-pair'), isNull);
    wrongProof = false;
    loseReceipt = true;
    final recovered = await repo.claim(PairInvite.parse(_qr(desktopKey, secret)));
    expect(recovered.expiresAt, isNull);
    expect(claims, 2);
    final computer = (await repo.computers()).single;
    expect(computer.name, '测试电脑');
    expect(await storage.read(key: '${_account}pairing.pending-pair'), isNull);
    final scope = ProviderContainer(overrides: [webCrossAccountRepositoryProvider.overrideWithValue(open())]);
    addTearDown(scope.dispose);
    scope.listen(webCrossAccountProvider, (_, _) {});
    final account = scope.read(webCrossAccountProvider.notifier);
    final before = bindingReads;
    await Future.wait([account.refreshComputers(), account.refreshComputers()]);
    expect(bindingReads, before + 1);
    await account.chooseComputer(computer);
    final state = scope.read(webCrossAccountProvider);
    expect(state.error, isNull);
    expect(state.selected, computer);
    expect(scope.read(activeHostProvider), HostRef.webrtc(computer.id));

    final restored = open();
    await restored.initialize();
    expect(restored.signedIn, isTrue);
    expect(restored.phoneName, '测试手机');
    expect(await restored.computers(), [computer]);
    expect(await restored.selectedComputer(), computer.id);
    await restored.logout();
    expect(restored.signedIn, isFalse);
    expect(await storage.read(key: 'dsh.account'), 'separate');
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
      origin: _pairOrigin,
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
      '${_account}pairing.selected': _binding,
    });
    var saves = 0;
    var lanRequests = 0;
    final repository = WebCrossAccountRepository(
      origin: _pairOrigin,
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
            lanRequests++;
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
    expect(await repository.selectedComputer(), _binding);
    expect(await storage.read(key: 'webcross.phone-name'), '新手机');
    expect(lanRequests, 2);
  });

  testWidgets('注销需要两次确认，失败可重试，成功后清除当前账号的本地连接信息', (tester) async {
    const refreshKey = 'webcross.refresh';
    const storage = AppSecureStorage(FlutterSecureStorage());
    FlutterSecureStorage.setMockInitialValues({
      'dsh.account': 'separate',
      'webcross.account.other.pairing.selected': 'retained',
      refreshKey: 'test-refresh',
      '${_account}pairing.binding.$_binding': 'desktop-key',
      '${_account}pairing.selected': _binding,
      '${_account}pairing.pending-pair': 'pending-pair',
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
            return _json({
              'email': 'test@example.org',
              'desktops': 2,
              'bindings': 1,
            });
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
    host.select(HostRef.webrtc(_binding));
    await tap('打开账号');
    await tap('注销账号');
    expect(find.textContaining('原账号无法恢复'), findsOneWidget);
    await tap('取消');
    expect(optionsRequests, 0);

    await tap('注销账号');
    await tap('继续注销');
    expect(find.textContaining('test@example.org'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '确认注销')).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'test-password');
    await tap('取消');
    expect(optionsRequests, 1);
    expect(submitted, isEmpty);

    await tap('注销账号');
    await tap('继续注销');
    await tester.enterText(find.byType(TextField), 'wrong-password');
    await tester.pump();
    await tap('确认注销');
    expect(find.text('当前密码错误，请重试'), findsOneWidget);
    expect(scope.read(webCrossAccountProvider).signedIn, isTrue);
    expect(await storage.read(key: refreshKey), 'test-refresh');

    await tester.enterText(find.byType(TextField), 'test-password');
    await tester.pump();
    await tap('确认注销');

    expect(find.text('账号已注销'), findsOneWidget);
    expect(find.text('打开账号'), findsOneWidget);
    expect(scope.read(webCrossAccountProvider).signedIn, isFalse);
    expect(scope.read(activeHostProvider), isNot(HostRef.webrtc(_binding)));
    expect(submitted, ['wrong-password', 'test-password']);
    final remainingKeys = await storage.readAll();
    expect(remainingKeys.keys.any((key) => key.startsWith(_account)), isFalse);
    expect(remainingKeys[refreshKey], isNull);
    expect(remainingKeys['dsh.account'], 'separate');
    expect(remainingKeys['webcross.account.other.pairing.selected'], 'retained');
  });

  test('换机确认后才提交旧手机标识，远程撤销后清除本机登录', () async {
    const storage = AppSecureStorage(FlutterSecureStorage());
    var replacements = 0;
    final repository = WebCrossAccountRepository(
      origin: _pairOrigin,
      os: 'ios',
      language: () => 'zh',
      storage: storage,
      client: MockClient((request) async {
        switch (request.url.path) {
          case '$_prefix/auth/login':
            final data = decode(request.body);
            if (!data.containsKey('replacePhoneId')) {
              return _json({
                'code': 'conflict',
                'details': {'reason': 'pocket-phone-already-registered', 'phoneId': _binding, 'name': 'Old phone'},
              }, 409);
            }
            expect(data['replacePhoneId'], _binding);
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
          case '$_prefix/bindings':
            return _json({'code': 'session-invalid'}, 401);
          default:
            fail('Unexpected request to ${request.url.path}');
        }
      }),
    );
    await repository.initialize();
    await repository.login('person@example.org', 'test-password', confirmReplacement: (_) async => false);
    expect(repository.signedIn, isFalse);
    expect(replacements, 0);
    await repository.login(
      'person@example.org',
      'test-password',
      confirmReplacement: (name) async => name == 'Old phone',
    );
    expect(repository.signedIn, isTrue);
    expect(replacements, 1);
    await expectLater(repository.computers(), throwsA(isA<RemoteError>()));
    expect(repository.signedIn, isFalse);
    expect(await storage.read(key: 'webcross.refresh'), isNull);
  });

  test('退出指定电脑需要重新验证密码，保留手机登录', () async {
    const storage = AppSecureStorage(FlutterSecureStorage());
    var revoked = false;
    final repository = WebCrossAccountRepository(
      origin: Uri.parse('https://account.webcross.ai'),
      os: 'android',
      language: () => 'zh',
      storage: storage,
      client: MockClient((request) async {
        switch (request.url.path) {
          case '$_prefix/auth/login':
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
                {'id': _binding, 'name': 'Laptop', 'platform': 'macos'},
              ],
            });
          case '$_prefix/account/devices/$_binding':
            expect(request.method, 'DELETE');
            expect(decode(request.body), {'password': 'test-password'});
            expect(request.headers['authorization'], 'Bearer test-access');
            revoked = true;
            return _json({'revoked': true});
          default:
            fail('Unexpected request to ${request.url.path}');
        }
      }),
    );
    await repository.initialize();
    await repository.login('person@example.org', 'test-password');
    final devices = await repository.signedInDesktops();
    expect(devices.single.name, 'Laptop');
    expect(revoked, isFalse);
    await repository.revokeDesktop(devices.single.id, 'test-password');
    expect(repository.signedIn, isTrue);
    expect(revoked, isTrue);
  });

  testWidgets('已登录的电脑弹框展示平台名称与操作按钮', (tester) async {
    FlutterSecureStorage.setMockInitialValues({'webcross.refresh': 'test-refresh'});
    final repository = WebCrossAccountRepository(
      origin: _pairOrigin,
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
                {'id': _binding, 'name': 'Surface-Air.local', 'platform': 'macos'},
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
            builder: (context) => TextButton(
              onPressed: () => openWebCrossAccount(context),
              child: const Text('打开账号'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开账号'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('已登录的电脑'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Surface-Air.local'), findsOneWidget);
    expect(find.text('macOS'), findsOneWidget);
    expect(find.text('关闭'), findsOneWidget);

    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('退出登录')));
    await tester.pumpAndSettle();
    expect(find.text('退出 Surface-Air.local？'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
