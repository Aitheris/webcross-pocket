import 'package:dsh_app/companion/companion_voice_source.dart';
import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/android_features.dart';
import 'package:dsh_app/state/providers_state.dart';
import 'package:dsh_app/state/star_prompt.dart';
import 'package:dsh_app/ui/settings/index/settings_pages.dart';
import 'package:dsh_app/webcross/integration/app_overrides.dart';
import 'package:dsh_app/webcross/state/ai_consent_state.dart';
import 'package:dsh_app/webcross/ui/privacy/ai_consent_dialog.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../shell/golden_harness.dart';

const _deepseek = AiProviderIdentity(
  id: 'llm:deepseek',
  name: 'DeepSeek',
  endpoint: 'api.deepseek.com',
  kind: AiDataUseKind.chat,
);
const _zhipu = AiProviderIdentity(
  id: 'llm:zhipu',
  name: '智谱 GLM',
  endpoint: 'open.bigmodel.cn',
  kind: AiDataUseKind.chat,
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppLocale.use(AppLocale.zhCN);
  });

  group('AiDataConsentController', () {
    test('全局一次授权后记住已同意服务商，更换新服务商时再次提示，并可持久化与撤回', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final initial = await container.read(webCrossAiConsentProvider.notifier).ensureLoaded();
      expect(initial.consented, isFalse);
      expect(initial.needsConsent(_deepseek), isTrue);
      expect(initial.needsConsent(const AiProviderIdentity.unknownChat()), isTrue);

      await container.read(webCrossAiConsentProvider.notifier).grant(
        _deepseek,
        fallbackLabel: 'Configured Provider',
      );
      final afterDeepSeek = container.read(webCrossAiConsentProvider);
      expect(afterDeepSeek.consented, isTrue);
      expect(afterDeepSeek.needsConsent(_deepseek), isFalse);
      expect(afterDeepSeek.needsConsent(_zhipu), isTrue);

      // Persist across containers.
      final restarted = ProviderContainer();
      addTearDown(restarted.dispose);
      final restored = await restarted.read(webCrossAiConsentProvider.notifier).ensureLoaded();
      expect(restored.consented, isTrue);
      expect(restored.needsConsent(_deepseek), isFalse);
      expect(restored.needsConsent(_zhipu), isTrue);

      await restarted.read(webCrossAiConsentProvider.notifier).grant(
        _zhipu,
        fallbackLabel: 'Configured Provider',
      );
      final afterBoth = restarted.read(webCrossAiConsentProvider);
      expect(afterBoth.needsConsent(_deepseek), isFalse);
      expect(afterBoth.needsConsent(_zhipu), isFalse);

      await restarted.read(webCrossAiConsentProvider.notifier).revokeAll();
      final afterRevoke = restarted.read(webCrossAiConsentProvider);
      expect(afterRevoke.consented, isFalse);
      expect(afterRevoke.approvedProviders, isEmpty);
      expect(afterRevoke.needsConsent(_deepseek), isTrue);
    });

    test('全局授予未知服务商后，具体服务商出现时仍会提示确认', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(webCrossAiConsentProvider.notifier).grant(
        const AiProviderIdentity.unknownChat(),
        fallbackLabel: 'Configured Provider',
      );
      final state = container.read(webCrossAiConsentProvider);
      expect(state.consented, isTrue);
      expect(state.needsConsent(const AiProviderIdentity.unknownChat()), isFalse);
      expect(state.needsConsent(_deepseek), isTrue);
    });
  });

  group('Provider resolvers', () {
    test('resolveChatAiProvider 识别国内预设并剥离自定义地址路径与查询参数', () {
      const custom = CustomProvider(
        id: 'custom-gateway',
        displayName: 'My Gateway',
        baseUrl: 'https://user:pass@llm.example.com/v1/chat?token=secret',
      );
      final resolvedCustom = resolveChatAiProvider(
        selection: const ModelSelection(provider: 'custom-gateway', model: 'm1'),
        providers: const ProvidersSnapshot(supported: true, providers: [custom]),
      );
      expect(resolvedCustom.id, 'llm:llm.example.com');
      expect(resolvedCustom.name, 'My Gateway');
      expect(resolvedCustom.endpoint, 'llm.example.com');

      const zhipuCustom = CustomProvider(
        id: 'custom-zhipu',
        displayName: 'GLM',
        baseUrl: 'https://open.bigmodel.cn/api/paas/v4',
      );
      final resolvedZhipu = resolveChatAiProvider(
        selection: const ModelSelection(provider: 'custom-zhipu', model: 'glm-4'),
        providers: const ProvidersSnapshot(supported: true, providers: [zhipuCustom]),
      );
      expect(resolvedZhipu.id, 'llm:zhipu');
      expect(resolvedZhipu.name, '智谱 GLM');
      expect(resolvedZhipu.endpoint, 'open.bigmodel.cn');
      expect(resolveChatAiProvider().isConcrete, isFalse);
    });

    test('resolveVoiceAiProvider 系统朗读无需授权，第三方服务返回语音接收方', () {
      expect(resolveVoiceAiProvider(const CompanionVoiceSettings(source: CompanionVoiceSource.system)), isNull);
      final ds = resolveVoiceAiProvider(const CompanionVoiceSettings(source: CompanionVoiceSource.deepseek));
      expect(ds?.id, 'tts:deepseek');
      expect(ds?.kind, AiDataUseKind.voice);
      final mimo = resolveVoiceAiProvider(const CompanionVoiceSettings(source: CompanionVoiceSource.preset, preset: 'mimo'));
      expect(mimo?.id, 'tts:preset:mimo');
      expect(mimo?.endpoint, 'platform.xiaomimimo.com');
      final custom = resolveVoiceAiProvider(
        const CompanionVoiceSettings(
          source: CompanionVoiceSource.custom,
          customUrl: 'https://tts.example.com/api/speak?key=abc',
        ),
      );
      expect(custom?.id, 'tts:custom:tts.example.com');
      expect(custom?.endpoint, 'tts.example.com');
    });
  });

  group('Consent dialog', () {
    Widget triggerApp({
      required AiProviderIdentity provider,
      required void Function(bool) onResult,
      bool requiredFlag = true,
      Future<bool> Function(Uri)? openLink,
    }) => goldenApp(
      brightness: Brightness.light,
      overrides: [
        if (requiredFlag) ...webCrossAppOverrides(),
        if (openLink != null) starLinkOpenerProvider.overrideWithValue(openLink),
      ],
      home: Consumer(
        builder: (context, ref, _) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () async => onResult(
                await ensureWebCrossAiConsent(context, ref, provider: provider),
              ),
              child: const Text('触发发送'),
            ),
          ),
        ),
      ),
    );

    testWidgets('未开启要求时直接放行', (tester) async {
      bool? result;
      await tester.pumpWidget(triggerApp(provider: _deepseek, onResult: (v) => result = v, requiredFlag: false));
      await tester.tap(find.text('触发发送'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
      expect(find.byKey(const ValueKey('ai-consent-allow')), findsNothing);
    });

    testWidgets('首次弹窗展示接收方/数据/隐私政策链接，拒绝不放行', (tester) async {
      bool? result;
      Uri? opened;
      await tester.pumpWidget(
        triggerApp(
          provider: _deepseek,
          onResult: (v) => result = v,
          openLink: (url) async {
            opened = url;
            return true;
          },
        ),
      );
      await tester.tap(find.text('触发发送'));
      await tester.pumpAndSettle();

      expect(find.text('第三方 AI 数据共享'), findsOneWidget);
      expect(find.text('DeepSeek (api.deepseek.com)'), findsOneWidget);
      expect(find.text('隐私政策'), findsOneWidget);

      await tester.tap(find.text('隐私政策'));
      await tester.pumpAndSettle();
      expect(opened.toString(), 'https://webcrossai.cn/zh/privacy');

      await tester.tap(find.byKey(const ValueKey('ai-consent-decline')));
      await tester.pumpAndSettle();
      expect(result, isFalse);
    });

    testWidgets('同意后同一服务商不再弹窗，更换新服务商再次弹窗', (tester) async {
      bool? result;
      var current = _deepseek;
      await tester.pumpWidget(
        goldenApp(
          brightness: Brightness.light,
          overrides: webCrossAppOverrides(),
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async => result = await ensureWebCrossAiConsent(context, ref, provider: current),
                  child: const Text('触发发送'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('触发发送'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ai-consent-allow')));
      await tester.pumpAndSettle();
      expect(result, isTrue);

      result = null;
      await tester.tap(find.text('触发发送'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
      expect(find.byKey(const ValueKey('ai-consent-allow')), findsNothing);

      current = _zhipu;
      result = null;
      await tester.tap(find.text('触发发送'));
      await tester.pumpAndSettle();
      expect(find.text('新 AI 服务商数据共享确认'), findsOneWidget);
      expect(find.text('智谱 GLM (open.bigmodel.cn)'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ai-consent-allow')));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });
  });

  testWidgets('隐私设置页展示授权开关并支持撤回和重新授权', (tester) async {
    await tester.pumpWidget(
      goldenApp(
        home: settingsPageForLink('privacy', sessionId: null)!,
        brightness: Brightness.light,
        overrides: [
          ...webCrossAppOverrides(),
          operatingSystemProvider.overrideWithValue('ios'),
        ],
      ),
    );
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(tester.element(find.byKey(const ValueKey('webcross-ai-consent-switch'))));
    expect(find.text('第三方 AI 数据共享'), findsNWidgets(2));
    expect(find.text('未授权（发送前将询问）'), findsOneWidget);

    // Toggle on opens the dialog.
    await tester.tap(find.byKey(const ValueKey('webcross-ai-consent-switch')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-consent-allow')));
    await tester.pumpAndSettle();
    expect(container.read(webCrossAiConsentProvider).consented, isTrue);

    // Pre-approve concrete provider to verify display and revoke.
    await container.read(webCrossAiConsentProvider.notifier).grant(_deepseek, fallbackLabel: 'Configured Provider');
    await tester.pumpAndSettle();
    expect(find.text('已授权：DeepSeek (api.deepseek.com)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('webcross-ai-consent-switch')));
    await tester.pumpAndSettle();
    expect(container.read(webCrossAiConsentProvider).consented, isFalse);
    expect(container.read(webCrossAiConsentProvider).approvedProviders, isEmpty);
    expect(find.text('未授权（发送前将询问）'), findsOneWidget);
  });
}
