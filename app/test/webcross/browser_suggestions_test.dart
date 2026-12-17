import 'package:dsh_app/companion/companion_voice_source.dart';
import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/speech/speech_settings.dart';
import 'package:dsh_app/ui/chat/empty_actions.dart';
import 'package:dsh_app/ui/companion/companion_voice_page.dart';
import 'package:dsh_app/ui/theme/app_icons.dart';
import 'package:dsh_app/ui/theme/app_theme.dart';
import 'package:dsh_app/webcross/integration/app_overrides.dart';
import 'package:dsh_app/webcross/ui/browser_suggestions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final language in ['zh', 'en']) {
    testWidgets('浏览器场景仅在连接后响应点击（$language）', (tester) async {
      final l10n = lookupL10n(Locale(language));
      final cards = webCrossSuggestions(l10n);
      final prompts = <String>[];
      Widget view(bool enabled) => ProviderScope(
        child: MaterialApp(
          theme: buildDarkTheme(),
          locale: Locale(language),
          localizationsDelegates: const [L10n.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: L10n.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: 360,
              child: SuggestionCards(
                suggestions: cards,
                enabled: enabled,
                onSuggestion: (card) => prompts.add(card.prompt),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(view(false));
      await tester.pumpAndSettle();
      await tester.tap(find.text(cards.first.label), warnIfMissed: false);
      expect(prompts, isEmpty);
      await tester.pumpWidget(view(true));
      await tester.pumpAndSettle();
      expect(cards, hasLength(4));
      for (final card in cards) {
        expect(find.text(card.detail!), findsOneWidget);
        await tester.tap(find.text(card.label));
        await tester.pumpAndSettle();
      }
      expect(prompts, [
        l10n.webCrossSuggestResearchPrompt,
        l10n.webCrossSuggestComparePrompt,
        l10n.webCrossSuggestSummaryPrompt,
        l10n.webCrossSuggestCollectPrompt,
      ]);
    });
  }

  testWidgets('朗读设置首项为已选中的手机自带声音', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(overrides: webCrossAppOverrides());
    addTearDown(container.dispose);
    await container.read(speechVoiceSettingsProvider.notifier).ready();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildDarkTheme(),
          locale: const Locale('zh'),
          localizationsDelegates: const [L10n.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: L10n.supportedLocales,
          home: const CompanionVoicePage(shared: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final phone = find.byKey(const ValueKey('voice-source-system'));
    final cloud = find.byKey(const ValueKey('voice-source-deepseek'));
    expect(tester.getTopLeft(phone).dy, lessThan(tester.getTopLeft(cloud).dy));
    expect(find.descendant(of: phone, matching: find.byIcon(AppIcons.selected)), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final saved in [null, CompanionVoiceSource.deepseek, CompanionVoiceSource.openai]) {
    test('朗读默认使用手机自带并保留已有声音选择（$saved）', () async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({if (saved != null) speechVoiceKeys.plain: '{"source":"${saved.name}"}'});
      final container = ProviderContainer(overrides: webCrossAppOverrides());
      addTearDown(container.dispose);
      final voice = await container.read(speechVoiceSettingsProvider.notifier).ready();
      expect(voice.source, saved ?? CompanionVoiceSource.system);
    });
  }
}
