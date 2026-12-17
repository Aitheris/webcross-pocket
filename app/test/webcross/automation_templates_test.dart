import 'dart:convert';

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/secrets/secure_storage.dart';
import 'package:dsh_app/ui/theme/theme.dart' show buildLightTheme;
import 'package:dsh_app/webcross/account/account_models.dart';
import 'package:dsh_app/webcross/account/account_repository.dart';
import 'package:dsh_app/webcross/state/account_state.dart';
import 'package:dsh_app/webcross/ui/automation_templates.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../shell/golden_harness.dart';

class _FakeAccountController extends WebCrossAccountController {
  static const _computer = Computer(id: 'mac-1', name: 'Surface-Air.local', platform: 'macos');

  @override
  WebCrossAccountState build() => const WebCrossAccountState(
    ready: true,
    signedIn: true,
    computersLoaded: true,
    computers: [_computer],
    selected: _computer,
  );

  @override
  Future<void> initialize() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'dsh.account': 'separate'});
  });

  WebCrossAccountRepository buildRepository(
    List<String> languages, {
    int total = 2,
    int pageSize = 2,
    bool failList = false,
  }) => WebCrossAccountRepository(
    origin: Uri.parse('https://account.webcross.ai'),
    os: 'ios',
    language: () => 'zh',
    storage: const AppSecureStorage(FlutterSecureStorage()),
    client: MockClient((request) async {
      final lang = request.headers['Accept-Language'] ?? '';
      languages.add(lang);
      if (request.url.path == '/api/v1/automation-templates') {
        if (failList) return http.Response('error', 500);
        final page = int.parse(request.url.queryParameters['page'] ?? '1');
        return http.Response(
          jsonEncode({
            'page': page,
            'pageSize': pageSize,
            'total': total,
            'items': page == 1
                ? [
                    {
                      'id': 'xhs-ops',
                      'name': lang == 'en' ? 'RedNote Ops' : '小红书自动运营',
                      'description': lang == 'en'
                          ? 'Research topics, shortlist creators, and draft notes.'
                          : '按人设研究选题、筛选创作者、管理互动并创作笔记，跟踪每周表现。',
                      'category': lang == 'en' ? 'Social' : '社媒运营',
                      'platforms': [lang == 'en' ? 'RedNote' : '小红书'],
                      'suggestedSchedule': lang == 'en' ? 'Daily 09:00' : '每日 09:00',
                      'actionScope': lang == 'en' ? 'Read & draft by default' : '默认只读和草稿，关注及发布需确认',
                    },
                    {
                      'id': 'price-watch',
                      'name': lang == 'en' ? 'Price Watch' : '竞品价格与促销监测',
                      'description': lang == 'en'
                          ? 'Track product pricing and restock updates.'
                          : '核对多平台同规格商品，跟踪到手价、促销和补货。',
                      'platforms': [lang == 'en' ? 'Commerce' : '电商平台'],
                      'suggestedSchedule': lang == 'en' ? 'Daily 10:00' : '每日 10:00、18:00',
                      'actionScope': lang == 'en' ? 'Read only' : '只读',
                    },
                  ]
                : [
                    {
                      'id': 'orders',
                      'name': '店铺订单与售后巡检',
                      'description': '汇总多店履约、物流、售后和库存风险。',
                      'category': '商家运营',
                      'platforms': ['商家后台'],
                      'suggestedSchedule': '每日 09:30',
                      'actionScope': '只读',
                    },
                  ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        jsonEncode({
          'id': 'xhs-ops',
          'name': '小红书自动运营',
          'description': '按人设研究选题、筛选创作者、管理互动并创作笔记。',
          'category': '社媒运营',
          'platforms': ['小红书'],
          'suggestedSchedule': '每日 09:00',
          'actionScope': '默认只读和草稿',
          'setupInstruction': 'Confirm before running.',
          'presets': [
            {
              'label': '日常巡检',
              'modules': ['选题研究'],
            },
          ],
          'groups': [
            {
              'label': '账号设置',
              'inputs': [
                {'key': 'topic', 'label': '人设方向', 'type': 'text', 'required': true},
              ],
            },
          ],
          'steps': ['研究近期热点'],
          'environment': 'required-page',
          'outputs': ['每周运营周报'],
          'prerequisites': ['已登录桌面浏览器'],
          'taskInstruction': '## 执行规范\n优先只读检索',
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    }),
  );

  for (final brightness in Brightness.values) {
    testWidgets('官方模板列表无语言选择器，窄屏大字号下卡片排版正常（${brightness.name}）', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);

      final languages = <String>[];
      final repo = buildRepository(languages, total: 3, pageSize: 2);

      await tester.pumpWidget(
        goldenApp(
          brightness: brightness,
          overrides: [
            webCrossAccountRepositoryProvider.overrideWithValue(repo),
            webCrossAccountProvider.overrideWith(_FakeAccountController.new),
          ],
          home: Scaffold(
            body: MediaQuery.withClampedTextScaling(
              minScaleFactor: 1.3,
              maxScaleFactor: 1.3,
              child: const SingleChildScrollView(child: AutomationTemplates()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(languages, ['zh']);
      expect(find.byType(DropdownButton<String>), findsNothing);
      expect(find.text('跟随界面语言'), findsNothing);
      expect(find.text('官方推荐模板'), findsOneWidget);
      expect(find.text('Surface-Air.local'), findsOneWidget);
      expect(find.text('小红书自动运营'), findsOneWidget);
      expect(find.text('社媒运营 · 小红书'), findsOneWidget);
      expect(find.text('每日 09:00'), findsOneWidget);
      expect(find.text('默认只读和草稿，关注及发布需确认'), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.text('发送'), findsNWidgets(2));
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip(appL10n.webCrossTemplateNext));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.text('店铺订单与售后巡检'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('模板请求语言跟随当前界面语言并可进入详情页', (tester) async {
    final languages = <String>[];
    final repo = buildRepository(languages);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          webCrossAccountRepositoryProvider.overrideWithValue(repo),
          webCrossAccountProvider.overrideWith(_FakeAccountController.new),
        ],
        child: MaterialApp(
          theme: buildLightTheme(),
          locale: AppLocale.en,
          supportedLocales: AppLocale.supported,
          localizationsDelegates: const [L10n.delegate, ...GlobalMaterialLocalizations.delegates],
          home: const Scaffold(body: SingleChildScrollView(child: AutomationTemplates())),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(languages, ['en']);
    expect(find.byType(DropdownButton<String>), findsNothing);
    expect(find.text('Official templates'), findsOneWidget);
    expect(find.text('RedNote Ops'), findsOneWidget);
    expect(find.text('Social · RedNote'), findsOneWidget);
    expect(find.text('Send'), findsNWidgets(2));

    await tester.tap(find.text('RedNote Ops'));
    await tester.pumpAndSettle();
    expect(find.text('Steps'), findsOneWidget);
    expect(find.text('Send to agent'), findsOneWidget);
  });

  testWidgets('模板加载失败时展示紧凑重试入口', (tester) async {
    var shouldFail = true;
    final repo = WebCrossAccountRepository(
      origin: Uri.parse('https://account.webcross.ai'),
      os: 'ios',
      language: () => 'zh',
      storage: const AppSecureStorage(FlutterSecureStorage()),
      client: MockClient((request) async {
        if (shouldFail) return http.Response('error', 500);
        return http.Response(
          jsonEncode({'page': 1, 'pageSize': 4, 'total': 0, 'items': []}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    await tester.pumpWidget(
      goldenApp(
        brightness: Brightness.light,
        overrides: [
          webCrossAccountRepositoryProvider.overrideWithValue(repo),
          webCrossAccountProvider.overrideWith(_FakeAccountController.new),
        ],
        home: const Scaffold(body: SingleChildScrollView(child: AutomationTemplates())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('模板加载失败，请重试。'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);

    shouldFail = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('暂无推荐模板'), findsOneWidget);
  });
}
