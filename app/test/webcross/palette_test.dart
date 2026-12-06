import 'dart:async';

import 'package:dsh_app/app.dart';
import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/appearance_state.dart';
import 'package:dsh_app/state/locale_state.dart';
import 'package:dsh_app/ui/settings/appearance/appearance_page.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:dsh_app/webcross/integration/app_overrides.dart';
import 'package:dsh_app/webcross/theme/palette.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> waitForAppearance(ProviderContainer container) async {
  final loaded = Completer<void>();
  final subscription = container.listen(
    appearanceProvider,
    (_, settings) {
      if (settings.loaded && !loaded.isCompleted) loaded.complete();
    },
    fireImmediately: true,
  );
  try {
    await loaded.future;
  } finally {
    subscription.close();
  }
}

void main() {
  testWidgets('the default swatch and settings summary follow the app language', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(overrides: webCrossAppOverrides());
    addTearDown(container.dispose);
    addTearDown(() => AppLocale.use(AppLocale.zhCN));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const DshApp(
          home: Scaffold(body: Column(children: [AppearanceEntryTile(), PalettePicker()])),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('暖橙'), findsOneWidget);
    expect(find.text('暖橙 · 跟随系统'), findsOneWidget);

    await container.read(appLanguageProvider.notifier).set(AppLanguage.en);
    await tester.pumpAndSettle();
    expect(find.text('Orange'), findsOneWidget);
    expect(find.text('Orange · System'), findsOneWidget);
  });

  test('the stock theme builder applies the WebCross palette in both modes', () {
    final palette = webCrossDefaultPalette.sanitizeContrast().palette;
    final accent = AppAccent.fromThemePack(webCrossDefaultPalette);
    final light = buildLightTheme(accent: accent, themePack: webCrossDefaultPalette);
    final dark = buildDarkTheme(accent: accent, themePack: webCrossDefaultPalette);

    expect(light.colorScheme.primary, const Color(0xFFFF6B35));
    expect(light.colorScheme.onPrimary, const Color(0xFFFFFFFF));
    expect(light.scaffoldBackgroundColor, const Color(0xFFF7F7F8));
    expect(light.extension<DshColors>()!.danger, const Color(0xFFDC2626));
    expect(light.extension<DshThemeStyle>()!.sendButton, const Color(0xFFFF6B35));
    expect(light.extension<DshThemeStyle>()!.onSendButton, const Color(0xFFFFFFFF));
    expect(light.extension<DshThemeStyle>()!.pack, same(webCrossDefaultPalette));
    expect(light.textButtonTheme.style!.foregroundColor!.resolve({}), light.colorScheme.primary);
    expect(light.inputDecorationTheme.focusedBorder!.borderSide.color, light.colorScheme.primary);

    expect(dark.colorScheme.primary, const Color(0xFFFF8A4A));
    expect(dark.colorScheme.onPrimary, const Color(0xFFFFFFFF));
    expect(dark.extension<DshThemeStyle>()!.sendButton, const Color(0xFFFF8A4A));
    expect(dark.extension<DshThemeStyle>()!.onSendButton, const Color(0xFFFFFFFF));
    expect(palette.light.primary, 0xFFFF6B35);
    expect(palette.dark.primary, 0xFFFF8A4A);
    expect(palette.light.onPrimary, 0xFFFFFFFF);
    expect(palette.dark.onPrimary, 0xFFFFFFFF);
    expect(palette.light.sendButton, 0xFFFF6B35);
    expect(palette.dark.sendButton, 0xFFFF8A4A);
    expect(palette.light.onSendButton, 0xFFFFFFFF);
    expect(palette.dark.onSendButton, 0xFFFFFFFF);
    expect(dark.scaffoldBackgroundColor, const Color(0xFF101114));
    expect(dark.extension<DshColors>()!.success, const Color(0xFF34D399));
    expect(dark.extension<DshThemeStyle>()!.link, const Color(0xFFFED7AA));
  });

  test('persisted native choices take priority and WebCross can be reselected', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(overrides: webCrossAppOverrides());
    addTearDown(container.dispose);

    final appearance = container.read(appearanceProvider.notifier);
    expect(container.read(effectiveThemePackProvider), same(webCrossDefaultPalette));
    expect(container.read(activeThemePackProvider), isNull);
    expect(container.read(accentProvider).seed, Color(webCrossDefaultPalette.sanitizeContrast().palette.light.primary!));

    await appearance.selectPreset('mist');
    expect(container.read(effectiveThemePackProvider), isNull);
    expect(container.read(accentProvider), AppAccent.mist);
    final nativeRestart = ProviderContainer(overrides: webCrossAppOverrides());
    addTearDown(nativeRestart.dispose);
    await waitForAppearance(nativeRestart);
    expect(nativeRestart.read(effectiveThemePackProvider), isNull);
    expect(nativeRestart.read(accentProvider), AppAccent.mist);

    await appearance.selectCustom();
    expect(container.read(effectiveThemePackProvider), isNull);
    await appearance.selectWallpaper();
    expect(container.read(effectiveThemePackProvider), isNull);

    await appearance.selectPreset(webCrossDefaultPalette.id);
    expect(container.read(effectiveThemePackProvider), same(webCrossDefaultPalette));
    await appearance.selectThemePack(ThemePack.paper.id);
    expect(container.read(activeThemePackProvider), same(ThemePack.paper));
    expect(container.read(effectiveThemePackProvider), same(ThemePack.paper));
    await appearance.selectThemePack(null);
    expect(container.read(effectiveThemePackProvider), same(webCrossDefaultPalette));

    final restarted = ProviderContainer(overrides: webCrossAppOverrides());
    addTearDown(restarted.dispose);
    await waitForAppearance(restarted);
    expect(restarted.read(effectiveThemePackProvider), same(webCrossDefaultPalette));
  });
}
