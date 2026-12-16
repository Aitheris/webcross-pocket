import 'dart:async';

import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:flutter/material.dart';
import 'package:material_ui/material_ui.dart' as ui;

import '../../../ui/chat/dsh_ui/dsh_ui_style.dart';
import '../../../ui/theme/theme.dart';

/// Tracks card nesting depth inside an A2UI surface so outer `Card`s use
/// `GlassSurface(tier: GlassTier.card)` while nested `Card`s become recessed
/// wells instead of glass-inside-glass boxes.
class LensCardScope extends InheritedWidget {
  const LensCardScope({super.key, required this.depth, required super.child});

  final int depth;

  static int depthOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<LensCardScope>()?.depth ?? 0;

  @override
  bool updateShouldNotify(LensCardScope oldWidget) => oldWidget.depth != depth;
}

DshColors lensColors(BuildContext context) =>
    Theme.of(context).extension<DshColors>() ??
    (Theme.of(context).brightness == Brightness.dark ? DshColors.dark : DshColors.light);

DshSurfaces? lensSurfaces(BuildContext context) => Theme.of(context).extension<DshSurfaces>();

/// Subtle recessed fill inside a card, matching `DshUiColors.dshUiWell`.
Color lensWellColor(BuildContext context) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return dark ? Colors.white.withValues(alpha: 0.05) : NeutralTones.current(context).shadowInk.withValues(alpha: 0.04);
}

Color lensFieldBorderColor(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  final dark = Theme.of(context).brightness == Brightness.dark;
  return colors.onSurface.withValues(alpha: dark ? 0.16 : 0.13);
}

Color lensHairlineColor(BuildContext context) => Theme.of(context).colorScheme.outlineVariant;

Widget lensFieldLabel(BuildContext context, String text) {
  final theme = Theme.of(context);
  return Text(
    text,
    style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w500),
  );
}

InputDecoration lensInputDecoration(
  BuildContext context, {
  String? hintText,
  String? helperText,
  String? errorText,
  Widget? prefixIcon,
  Widget? suffixIcon,
  bool isDense = false,
}) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  final dsh = lensColors(context);
  const radius = BorderRadius.all(Radius.circular(DshUiMetrics.wellRadius));
  final resting = OutlineInputBorder(
    borderRadius: radius,
    borderSide: BorderSide(color: lensFieldBorderColor(context), width: 0.8),
  );
  final disabled = OutlineInputBorder(
    borderRadius: radius,
    borderSide: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.5), width: 0.8),
  );
  final focused = OutlineInputBorder(
    borderRadius: radius,
    borderSide: BorderSide(color: colors.primary, width: 1.5),
  );
  final error = OutlineInputBorder(
    borderRadius: radius,
    borderSide: BorderSide(color: colors.error, width: 1),
  );
  final focusedError = OutlineInputBorder(
    borderRadius: radius,
    borderSide: BorderSide(color: colors.error, width: 1.5),
  );
  return InputDecoration(
    filled: true,
    fillColor: lensWellColor(context),
    hoverColor: Colors.transparent,
    focusColor: Colors.transparent,
    isDense: isDense,
    hintText: hintText,
    hintMaxLines: 1,
    hintStyle: theme.textTheme.bodyMedium?.copyWith(color: dsh.textTertiary),
    helperText: helperText,
    helperMaxLines: 2,
    helperStyle: theme.textTheme.bodySmall?.copyWith(color: dsh.textTertiary),
    errorText: errorText,
    errorMaxLines: 3,
    errorStyle: theme.textTheme.bodySmall?.copyWith(color: colors.error),
    prefixIcon: prefixIcon,
    suffixIcon: suffixIcon,
    prefixIconColor: dsh.textTertiary,
    suffixIconColor: dsh.textTertiary,
    contentPadding: isDense
        ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10)
        : const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    constraints: BoxConstraints(minHeight: isDense ? 40 : 46),
    border: resting,
    enabledBorder: resting,
    disabledBorder: disabled,
    focusedBorder: focused,
    errorBorder: error,
    focusedErrorBorder: focusedError,
  );
}

String? lensCheckHint(ComponentProps props) => [
  for (final result in props.validationResults)
    if (result.severity == 'warning' || result.severity == 'info') ?result.message,
].firstOrNull;

bool Function(Object? value)? lensWriterFor(BuildContext context, ComponentProps props, String key) {
  final binding = props.writable(key);
  if (binding == null) return null;
  final surface = A2uiSurface.of(context);
  return (value) {
    try {
      binding.set(value);
      return true;
    } on A2uiDataError catch (error) {
      unawaited(
        surface.dispatchError(
          A2uiRendererError(code: error.code, surfaceId: surface.id, message: error.message, path: error.path),
        ),
      );
      return false;
    }
  };
}

/// Limits [child] to the screen's width when the incoming width is unbounded.
Widget lensLimitUnboundedWidth(BuildContext context, Widget child) =>
    LimitedBox(maxWidth: MediaQuery.maybeSizeOf(context)?.width ?? 400, child: child);

/// Mirrors the app's [ThemeData] onto `package:material_ui` for any basic
/// catalog widget that still delegates to `a2ui_flutter` (AudioPlayer/Video).
ui.ThemeData bridgeMaterialUiTheme(ThemeData theme) {
  final c = theme.colorScheme;
  return ui.ThemeData(
    useMaterial3: true,
    brightness: theme.brightness,
    colorScheme: ui.ColorScheme(
      brightness: c.brightness,
      primary: c.primary,
      onPrimary: c.onPrimary,
      primaryContainer: c.primaryContainer,
      onPrimaryContainer: c.onPrimaryContainer,
      secondary: c.secondary,
      onSecondary: c.onSecondary,
      secondaryContainer: c.secondaryContainer,
      onSecondaryContainer: c.onSecondaryContainer,
      tertiary: c.tertiary,
      onTertiary: c.onTertiary,
      tertiaryContainer: c.tertiaryContainer,
      onTertiaryContainer: c.onTertiaryContainer,
      error: c.error,
      onError: c.onError,
      errorContainer: c.errorContainer,
      onErrorContainer: c.onErrorContainer,
      surface: c.surface,
      onSurface: c.onSurface,
      onSurfaceVariant: c.onSurfaceVariant,
      surfaceDim: c.surfaceDim,
      surfaceBright: c.surfaceBright,
      surfaceContainerLowest: c.surfaceContainerLowest,
      surfaceContainerLow: c.surfaceContainerLow,
      surfaceContainer: c.surfaceContainer,
      surfaceContainerHigh: c.surfaceContainerHigh,
      surfaceContainerHighest: c.surfaceContainerHighest,
      surfaceTint: Colors.transparent,
      inverseSurface: c.inverseSurface,
      onInverseSurface: c.onInverseSurface,
      inversePrimary: c.inversePrimary,
      outline: c.outline,
      outlineVariant: c.outlineVariant,
      shadow: c.shadow,
      scrim: c.scrim,
    ),
  );
}
