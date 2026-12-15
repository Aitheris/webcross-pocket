import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/android_features.dart';
import 'package:dsh_app/state/star_prompt.dart';
import 'package:dsh_app/ui/settings/index/settings_pages.dart';
import 'package:dsh_app/ui/settings/usage_stats_section.dart';
import 'package:dsh_app/webcross/integration/app_overrides.dart';
import 'package:dsh_app/webcross/state/account_state.dart';
import 'package:dsh_app/webcross/ui/account/account_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../shell/golden_harness.dart';

class _SignedOutAccount extends WebCrossAccountController {
  @override
  WebCrossAccountState build() => const WebCrossAccountState(ready: true);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final browserOpened in [true, false]) {
    testWidgets(browserOpened ? '从隐私设置打开官网政策' : '浏览器打不开时复制官网政策链接', (tester) async {
      Uri? opened;
      String? copied;
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await tester.pumpWidget(
        goldenApp(
          home: settingsPageForLink('privacy', sessionId: null)!,
          brightness: Brightness.light,
          overrides: [
            ...webCrossAppOverrides(),
            operatingSystemProvider.overrideWithValue('ios'),
            starLinkOpenerProvider.overrideWithValue((url) async {
              opened = url;
              return browserOpened;
            }),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(UsageStatsSection), findsOneWidget);
      expect(find.text('文字识别'), findsNothing);
      await tester.tap(find.text('隐私政策'));
      await tester.pumpAndSettle();

      const expected = 'https://webcrossai.cn/zh/privacy';
      expect(opened.toString(), expected);
      expect(copied, browserOpened ? isNull : expected);
    });
  }

  testWidgets('英文界面从隐私设置打开英文官网政策', (tester) async {
    AppLocale.use(AppLocale.en);
    addTearDown(() => AppLocale.use(AppLocale.zhCN));
    Uri? opened;
    await tester.pumpWidget(
      goldenApp(
        home: Builder(
          builder: (context) => Localizations.override(
            context: context,
            locale: AppLocale.en,
            child: settingsPageForLink('privacy', sessionId: null)!,
          ),
        ),
        brightness: Brightness.light,
        overrides: [
          ...webCrossAppOverrides(),
          operatingSystemProvider.overrideWithValue('ios'),
          starLinkOpenerProvider.overrideWithValue((url) async {
            opened = url;
            return true;
          }),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Privacy Policy'));
    await tester.pumpAndSettle();
    expect(opened.toString(), 'https://webcrossai.cn/en/privacy');
  });

  testWidgets('未登录页提供隐私政策入口', (tester) async {
    Uri? opened;
    await tester.pumpWidget(
      goldenApp(
        home: Consumer(
          builder: (context, _, _) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => openWebCrossAccount(context),
                child: const Text('打开登录'),
              ),
            ),
          ),
        ),
        brightness: Brightness.light,
        overrides: [
          ...webCrossAppOverrides(),
          webCrossAccountProvider.overrideWith(_SignedOutAccount.new),
          starLinkOpenerProvider.overrideWithValue((url) async {
            opened = url;
            return true;
          }),
        ],
      ),
    );
    await tester.tap(find.text('打开登录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('隐私政策'));
    await tester.pumpAndSettle();
    expect(opened.toString(), 'https://webcrossai.cn/zh/privacy');
  });
}
