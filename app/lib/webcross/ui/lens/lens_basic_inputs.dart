import 'dart:async';
import 'dart:math' as math;

import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../feel/feel.dart';
import '../../../l10n/l10n.dart';
import '../../../ui/chat/dsh_ui/dsh_ui_style.dart';
import '../../../ui/common/pressable.dart';
import '../../../ui/theme/app_icons.dart';
import '../../../ui/theme/theme.dart';
import 'lens_theme.dart';

// ───────────────────────── Button ─────────────────────────

Widget buildLensButton(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final child = props.child('child');
  final label = child == null ? const SizedBox.shrink() : buildChild(child);
  final action = props.isValid ? props.action('action') : null;
  final VoidCallback? onPressed = action == null
      ? null
      : () {
          Feel.tap();
          action();
        };
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  final dsh = lensColors(context);
  final variant = props.string('variant');
  final well = lensWellColor(context);
  final buttonTextStyle = theme.textTheme.labelLarge?.copyWith(fontSize: 15);

  final Widget button = switch (variant) {
    'primary' => Pressable(
      enabled: onPressed != null,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 46),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          elevation: 0,
          backgroundColor: colors.primary,
          foregroundColor: colors.onPrimary,
          disabledBackgroundColor: well,
          disabledForegroundColor: dsh.textTertiary,
          splashFactory: NoSplash.splashFactory,
          shape: AppShape.card,
          textStyle: buttonTextStyle,
        ),
        child: label,
      ),
    ),
    'borderless' => Pressable(
      enabled: onPressed != null,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 42),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          foregroundColor: colors.primary,
          disabledForegroundColor: dsh.textTertiary,
          splashFactory: NoSplash.splashFactory,
          shape: Squircle.border(AppShape.sm),
          textStyle: theme.textTheme.labelLarge,
        ),
        child: label,
      ),
    ),
    _ => Pressable(
      enabled: onPressed != null,
      child: OutlinedButton(
        onPressed: onPressed,
        style:
            OutlinedButton.styleFrom(
              minimumSize: const Size(64, 46),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              backgroundColor: well,
              foregroundColor: colors.onSurface,
              disabledForegroundColor: dsh.textTertiary,
              splashFactory: NoSplash.splashFactory,
              shape: AppShape.card,
              textStyle: buttonTextStyle,
            ).copyWith(
              side: WidgetStatePropertyAll(
                BorderSide(
                  color: onPressed != null ? colors.outlineVariant : colors.outlineVariant.withValues(alpha: 0.45),
                  width: 0.8,
                ),
              ),
            ),
        child: label,
      ),
    ),
  };

  final reason = props.isValid ? null : props.validationErrors.firstOrNull;
  return reason == null ? button : Tooltip(message: reason, child: button);
}

// ───────────────────────── TextField ─────────────────────────

Widget buildLensTextField(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final surface = A2uiSurface.maybeOf(context);
  return lensLimitUnboundedWidth(
    context,
    _LensTextField(
      label: props.string('label'),
      placeholder: props.string('placeholder'),
      value: props.string('value') ?? '',
      variant: props.string('variant'),
      pattern: props.string('validationRegexp'),
      error: props.validationErrors.firstOrNull,
      hint: lensCheckHint(props),
      write: lensWriterFor(context, props, 'value'),
      reportError: surface == null
          ? null
          : (error) {
              unawaited(
                surface.dispatchError(
                  A2uiRendererError(code: error.code, surfaceId: surface.id, message: error.message),
                ),
              );
            },
    ),
  );
}

const _invalidFormatMessage = 'Invalid format';
final _partialNumber = RegExp(r'^-?\d*\.?\d*$');

final _numberFormatter = TextInputFormatter.withFunction(
  (oldValue, newValue) =>
      _partialNumber.hasMatch(newValue.text) || _onlyDeletes(oldValue.text, newValue.text) ? newValue : oldValue,
);

bool _onlyDeletes(String previous, String next) {
  if (next.length > previous.length) return false;
  var start = 0;
  while (start < next.length && next[start] == previous[start]) {
    start++;
  }
  return previous.endsWith(next.substring(start));
}

class _LensTextField extends StatefulWidget {
  const _LensTextField({
    required this.label,
    required this.placeholder,
    required this.value,
    required this.variant,
    required this.pattern,
    required this.error,
    required this.hint,
    required this.write,
    required this.reportError,
  });

  final String? label;
  final String? placeholder;
  final String value;
  final String? variant;
  final String? pattern;
  final String? error;
  final String? hint;
  final bool Function(String)? write;
  final void Function(A2uiExpressionError)? reportError;

  @override
  State<_LensTextField> createState() => _LensTextFieldState();
}

class _LensTextFieldState extends State<_LensTextField> {
  late final TextEditingController _controller;
  RegExp? _regExp;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
    _regExp = _compile(widget.pattern);
  }

  @override
  void didUpdateWidget(_LensTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bound = widget.write != null;
    if ((bound || widget.value != oldWidget.value) && widget.value != _controller.text) {
      _showValue();
    }
    if (widget.pattern != oldWidget.pattern) {
      _regExp = _compile(widget.pattern);
    }
  }

  void _showValue() {
    _controller.value = TextEditingValue(
      text: widget.value,
      selection: TextSelection.collapsed(offset: widget.value.length),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  RegExp? _compile(String? pattern) {
    if (pattern == null) return null;
    try {
      compileGuarded(pattern);
      final anchored = '^(?:$pattern)\$';
      return anchored.runes.length <= maxRegexPatternCodePoints
          ? compileGuarded(anchored)
          : RegExp(anchored, unicode: true);
    } on A2uiExpressionError catch (error) {
      widget.reportError?.call(error);
      return null;
    }
  }

  String? get _errorText {
    if (widget.error != null) return widget.error;
    final text = _controller.text;
    final regExp = _regExp;
    if (regExp == null || text.isEmpty) return null;
    if (text.runes.length <= maxRegexValueCodePoints && regExp.hasMatch(text)) {
      return null;
    }
    return _invalidFormatMessage;
  }

  void _onChanged(String text) {
    if (widget.write?.call(text) == false) _showValue();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final variant = widget.variant;
    final obscured = variant == 'obscured';
    final number = variant == 'number';
    final long = variant == 'longText';
    final label = widget.label?.trim();
    final placeholder = widget.placeholder;
    final hasPlaceholder = placeholder != null && placeholder.isNotEmpty;

    final field = TextField(
      controller: _controller,
      style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurface),
      cursorColor: colors.primary,
      // Clear the composer's bottom feather band when scrolled into view.
      scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 36),
      decoration: lensInputDecoration(
        context,
        hintText: hasPlaceholder ? placeholder : null,
        helperText: widget.hint,
        errorText: _errorText,
      ),
      obscureText: obscured,
      autocorrect: !obscured && !number,
      enableSuggestions: !obscured && !number,
      minLines: long ? 3 : null,
      maxLines: long ? null : 1,
      keyboardType: number
          ? const TextInputType.numberWithOptions(signed: true, decimal: true)
          : long
          ? TextInputType.multiline
          : TextInputType.text,
      inputFormatters: number ? [_numberFormatter] : null,
      onChanged: _onChanged,
    );

    if (label == null || label.isEmpty) return field;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(child: lensFieldLabel(context, label)),
        const SizedBox(height: 6),
        Semantics(label: label, child: field),
      ],
    );
  }
}

// ───────────────────────── CheckBox ─────────────────────────

Widget buildLensCheckBox(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final label = props.string('label') ?? '';
  final checked = props.boolean('value') ?? false;
  final error = props.validationErrors.firstOrNull;
  final hint = lensCheckHint(props);
  final write = lensWriterFor(context, props, 'value');
  final VoidCallback? toggle = write == null
      ? null
      : () {
          Feel.tick();
          write(!checked);
        };
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  final dsh = lensColors(context);
  final dark = theme.brightness == Brightness.dark;
  final enabled = toggle != null;
  final duration = AppMotion.of(context, AppMotion.quick);
  final fill = checked
      ? Color.alphaBlend(colors.primary.withValues(alpha: dark ? 0.18 : 0.10), lensWellColor(context))
      : lensWellColor(context);

  return lensLimitUnboundedWidth(
    context,
    Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          checked: checked,
          enabled: enabled,
          label: label,
          child: Pressable(
            enabled: enabled,
            child: Material(
              color: Colors.transparent,
              child: Ink(
                decoration: ShapeDecoration(
                  color: fill,
                  shape: Squircle.border(
                    DshUiMetrics.wellRadius,
                    side: error != null
                        ? BorderSide(color: colors.error, width: 1)
                        : checked
                        ? BorderSide(color: colors.primary.withValues(alpha: 0.35), width: 0.8)
                        : BorderSide.none,
                  ),
                ),
                child: InkWell(
                  customBorder: Squircle.border(DshUiMetrics.wellRadius),
                  splashFactory: NoSplash.splashFactory,
                  onTap: toggle,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: ExcludeSemantics(
                        child: Row(
                          children: [
                            AnimatedSwitcher(
                              duration: duration,
                              child: Icon(
                                checked ? AppIcons.checkboxOn : AppIcons.checkboxOff,
                                key: ValueKey(checked),
                                size: 20,
                                color: error != null
                                    ? colors.error
                                    : checked
                                    ? colors.primary
                                    : (enabled ? colors.onSurfaceVariant : dsh.textDisabled),
                              ),
                            ),
                            if (label.isNotEmpty) ...[
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  label,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: error != null
                                        ? colors.error
                                        : (enabled ? colors.onSurface : colors.onSurfaceVariant),
                                    fontWeight: checked ? FontWeight.w500 : FontWeight.w400,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: 4),
          Text(error, style: theme.textTheme.bodySmall?.copyWith(color: colors.error)),
        ] else if (hint != null) ...[
          const SizedBox(height: 4),
          Text(hint, style: theme.textTheme.bodySmall?.copyWith(color: dsh.textTertiary)),
        ],
      ],
    ),
  );
}

// ───────────────────────── ChoicePicker ─────────────────────────

typedef _LensOption = ({String value, String label});

Widget buildLensChoicePicker(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  return _LensChoicePicker(
    label: props.string('label'),
    options: [
      for (final item in props.list('options'))
        if (item case final Map<Object?, Object?> option)
          if (option['value'] case final String value)
            (value: value, label: ComponentProps.asString(option['label']) ?? value),
    ],
    selected: switch (props.value('value')) {
      final List<Object?> values => values.whereType<String>().toList(),
      final String value => [value],
      _ => const [],
    },
    multiple: props.string('variant') == 'multipleSelection',
    chips: props.string('displayStyle') == 'chips',
    filterable: props.boolean('filterable') ?? false,
    onChanged: lensWriterFor(context, props, 'value'),
    error: props.validationErrors.firstOrNull,
    hint: lensCheckHint(props),
  );
}

class _LensChoicePicker extends StatefulWidget {
  const _LensChoicePicker({
    required this.label,
    required this.options,
    required this.selected,
    required this.multiple,
    required this.chips,
    required this.filterable,
    required this.onChanged,
    required this.error,
    required this.hint,
  });

  final String? label;
  final List<_LensOption> options;
  final List<String> selected;
  final bool multiple;
  final bool chips;
  final bool filterable;
  final void Function(Object? value)? onChanged;
  final String? error;
  final String? hint;

  @override
  State<_LensChoicePicker> createState() => _LensChoicePickerState();
}

class _LensChoicePickerState extends State<_LensChoicePicker> {
  late final TextEditingController _filter;

  @override
  void initState() {
    super.initState();
    _filter = TextEditingController();
  }

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  bool get _enabled => widget.onChanged != null;

  void _toggle(String value) {
    Feel.tick();
    final current = widget.selected;
    widget.onChanged?.call(
      !widget.multiple
          ? [value]
          : current.contains(value)
          ? [
              for (final v in current)
                if (v != value) v,
            ]
          : [...current, value],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dsh = lensColors(context);
    final query = widget.filterable ? _filter.text.toLowerCase() : '';
    final visible = [
      for (final (i, option) in widget.options.indexed)
        if (option.label.toLowerCase().contains(query)) (i, option),
    ];
    final selected = widget.selected;
    final label = widget.label?.trim();
    final error = widget.error;
    final hint = widget.hint;

    return lensLimitUnboundedWidth(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (label != null && label.isNotEmpty) ...[lensFieldLabel(context, label), const SizedBox(height: 8)],
          if (widget.filterable) ...[
            TextField(
              controller: _filter,
              style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurface),
              cursorColor: colors.primary,
              scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 36),
              onChanged: (_) => setState(() {}),
              decoration: lensInputDecoration(
                context,
                hintText: MaterialLocalizations.of(context).searchFieldLabel,
                prefixIcon: const Icon(AppIcons.search, size: 18),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (widget.chips) _chips(context, visible, selected) else _rows(context, visible, selected),
          if (error != null) ...[
            const SizedBox(height: 4),
            Text(error, style: theme.textTheme.bodySmall?.copyWith(color: colors.error)),
          ] else if (hint != null) ...[
            const SizedBox(height: 4),
            Text(hint, style: theme.textTheme.bodySmall?.copyWith(color: dsh.textTertiary)),
          ],
        ],
      ),
    );
  }

  Widget _chips(BuildContext context, List<(int, _LensOption)> visible, List<String> selected) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final duration = AppMotion.of(context, AppMotion.quick);
    final well = lensWellColor(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (i, option) in visible)
          Builder(
            key: ValueKey<int>(i),
            builder: (context) {
              final on = selected.contains(option.value);
              return Semantics(
                button: true,
                selected: on,
                enabled: _enabled,
                child: Pressable(
                  enabled: _enabled,
                  onTap: _enabled ? () => _toggle(option.value) : null,
                  haptic: false,
                  child: AnimatedContainer(
                    duration: duration,
                    curve: AppMotion.std,
                    constraints: const BoxConstraints(minHeight: 36),
                    padding: EdgeInsets.only(left: on ? 10 : 14, right: 14, top: 8, bottom: 8),
                    decoration: ShapeDecoration(
                      color: on ? Color.alphaBlend(colors.primary.withValues(alpha: dark ? 0.24 : 0.12), well) : well,
                      shape: Squircle.border(
                        AppShape.sm,
                        side: BorderSide(
                          color: on
                              ? colors.primary.withValues(alpha: 0.45)
                              : colors.outlineVariant.withValues(alpha: 0.4),
                          width: 0.8,
                        ),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedSize(
                          duration: duration,
                          curve: AppMotion.std,
                          child: on
                              ? Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: Icon(AppIcons.selected, size: 14, color: colors.primary),
                                )
                              : const SizedBox.shrink(),
                        ),
                        Flexible(
                          child: Text(
                            option.label,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: on ? colors.primary : colors.onSurface,
                              fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _rows(BuildContext context, List<(int, _LensOption)> visible, List<String> selected) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dsh = lensColors(context);
    final dark = theme.brightness == Brightness.dark;
    final duration = AppMotion.of(context, AppMotion.quick);
    final well = lensWellColor(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var idx = 0; idx < visible.length; idx++) ...[
          if (idx > 0) const SizedBox(height: 8),
          Builder(
            key: ValueKey<int>(visible[idx].$1),
            builder: (context) {
              final option = visible[idx].$2;
              final on = selected.contains(option.value);
              final icon = on
                  ? (widget.multiple ? AppIcons.checkboxOn : AppIcons.radioOn)
                  : (widget.multiple ? AppIcons.checkboxOff : AppIcons.radioOff);
              final fill = on ? Color.alphaBlend(colors.primary.withValues(alpha: dark ? 0.18 : 0.10), well) : well;
              return Semantics(
                button: true,
                selected: on,
                enabled: _enabled,
                inMutuallyExclusiveGroup: !widget.multiple,
                child: Pressable(
                  enabled: _enabled,
                  child: Material(
                    color: Colors.transparent,
                    child: Ink(
                      decoration: ShapeDecoration(
                        color: fill,
                        shape: Squircle.border(
                          DshUiMetrics.wellRadius,
                          side: on
                              ? BorderSide(color: colors.primary.withValues(alpha: 0.35), width: 0.8)
                              : BorderSide.none,
                        ),
                      ),
                      child: InkWell(
                        customBorder: Squircle.border(DshUiMetrics.wellRadius),
                        splashFactory: NoSplash.splashFactory,
                        onTap: _enabled ? () => _toggle(option.value) : null,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 44),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            child: Row(
                              children: [
                                AnimatedSwitcher(
                                  duration: duration,
                                  child: Icon(
                                    icon,
                                    key: ValueKey(icon),
                                    size: 20,
                                    color: on
                                        ? colors.primary
                                        : (_enabled ? colors.onSurfaceVariant : dsh.textDisabled),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    option.label,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: _enabled ? colors.onSurface : colors.onSurfaceVariant,
                                      fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}

// ───────────────────────── DateTimeInput ─────────────────────────

Widget buildLensDateTimeInput(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final time = props.boolean('enableTime') ?? false;
  final date = (props.boolean('enableDate') ?? false) || !time;
  DateTime? bound(String key) {
    final text = props.string(key) ?? '';
    return (date ? DateTime.tryParse(text) : _parseTimeOnly(text))?.toLocal();
  }

  return _LensDateTimeInput(
    date: date,
    time: time,
    value: props.string('value') ?? '',
    min: bound('min'),
    max: bound('max'),
    label: props.string('label'),
    onChanged: lensWriterFor(context, props, 'value'),
    error: props.validationErrors.firstOrNull,
    hint: lensCheckHint(props),
  );
}

DateTime? _parseMoment(String text) => (DateTime.tryParse(text) ?? _parseTimeOnly(text))?.toLocal();
DateTime? _parseTimeOnly(String text) => text.contains(':') ? DateTime.tryParse('1970-01-01T$text') : null;
String _twoDigits(int n) => n.toString().padLeft(2, '0');

class _LensDateTimeInput extends StatefulWidget {
  const _LensDateTimeInput({
    required this.date,
    required this.time,
    required this.value,
    required this.min,
    required this.max,
    required this.label,
    required this.onChanged,
    required this.error,
    required this.hint,
  });

  final bool date;
  final bool time;
  final String value;
  final DateTime? min;
  final DateTime? max;
  final String? label;
  final void Function(Object? value)? onChanged;
  final String? error;
  final String? hint;

  @override
  State<_LensDateTimeInput> createState() => _LensDateTimeInputState();
}

class _LensDateTimeInputState extends State<_LensDateTimeInput> {
  Future<void> _pick() async {
    Feel.tap();
    final current = _parseMoment(widget.value) ?? DateTime.now();
    var picked = current;

    if (widget.date) {
      var first = DateUtils.dateOnly(widget.min ?? DateTime(1));
      var last = DateUtils.dateOnly(widget.max ?? DateTime(9999, 12, 31));
      if (first.isAfter(last)) {
        (first, last) = (DateTime(1), DateTime(9999, 12, 31));
      }
      final day = await showDatePicker(
        context: context,
        initialDate: current.isBefore(first)
            ? first
            : current.isAfter(last)
            ? last
            : current,
        firstDate: first,
        lastDate: last,
      );
      if (!mounted || day == null) return;
      picked = day;
    }

    if (widget.time) {
      final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(current));
      if (!mounted || time == null) return;
      final day = widget.date ? picked : DateTime(1970);
      picked = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    }

    final min = widget.min;
    final max = widget.max;
    if (min == null || max == null || !min.isAfter(max)) {
      if (min != null && picked.isBefore(min)) picked = min;
      if (max != null && picked.isAfter(max)) picked = max;
    }
    widget.onChanged?.call(switch ((widget.date, widget.time)) {
      (true, true) when DateTime.tryParse(widget.value)?.isUtc ?? false => picked.toUtc().toIso8601String(),
      (true, true) => picked.toIso8601String(),
      (true, false) => picked.toIso8601String().substring(0, 10),
      _ => [picked.hour, picked.minute, picked.second].map(_twoDigits).join(':'),
    });
  }

  String _display(BuildContext context) {
    final moment = _parseMoment(widget.value);
    if (moment == null) return widget.value;
    final localizations = MaterialLocalizations.of(context);
    return [
      if (widget.date) localizations.formatShortDate(moment),
      if (widget.time)
        localizations.formatTimeOfDay(
          TimeOfDay.fromDateTime(moment),
          alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
        ),
    ].join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dsh = lensColors(context);
    final display = _display(context);
    final label = widget.label?.trim();
    final enabled = widget.onChanged != null;
    final empty = display.isEmpty;
    final borderColor = widget.error != null ? colors.error : lensFieldBorderColor(context);

    final picker = Semantics(
      button: true,
      enabled: enabled,
      label: label != null && label.isNotEmpty ? '$label: ${empty ? context.l10n.plugInputChoose : display}' : null,
      child: Pressable(
        enabled: enabled,
        child: Material(
          color: Colors.transparent,
          child: Ink(
            decoration: ShapeDecoration(
              color: lensWellColor(context),
              shape: Squircle.border(
                DshUiMetrics.wellRadius,
                side: BorderSide(color: borderColor, width: widget.error != null ? 1 : 0.8),
              ),
            ),
            child: InkWell(
              customBorder: Squircle.border(DshUiMetrics.wellRadius),
              splashFactory: NoSplash.splashFactory,
              onTap: enabled ? _pick : null,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 46),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: ExcludeSemantics(
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            empty ? context.l10n.plugInputChoose : display,
                            style: empty
                                ? theme.textTheme.bodyMedium?.copyWith(color: dsh.textTertiary)
                                : AppType.tabular(theme.textTheme.bodyMedium!.copyWith(color: colors.onSurface)),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Icon(
                          widget.date ? AppIcons.calendar : AppIcons.time,
                          size: 18,
                          color: enabled ? dsh.textTertiary : dsh.textDisabled,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return lensLimitUnboundedWidth(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (label != null && label.isNotEmpty) ...[lensFieldLabel(context, label), const SizedBox(height: 6)],
          picker,
          if (widget.error != null) ...[
            const SizedBox(height: 4),
            Text(widget.error!, style: theme.textTheme.bodySmall?.copyWith(color: colors.error)),
          ] else if (widget.hint != null) ...[
            const SizedBox(height: 4),
            Text(widget.hint!, style: theme.textTheme.bodySmall?.copyWith(color: dsh.textTertiary)),
          ],
        ],
      ),
    );
  }
}

// ───────────────────────── Slider ─────────────────────────

const double _twoTo53 = 9007199254740992;

Widget buildLensSlider(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  double? finite(String key) => switch (props.number(key)) {
    final double n when n.isFinite => n,
    _ => null,
  };
  final min = finite('min') ?? 0;
  final max = math.max(min, finite('max') ?? 100);
  final range = max - min;
  final steps = switch (props.number('steps')) {
    final double n when n.isFinite && n >= 1 && range > 0 && range.isFinite => n.floor(),
    _ => null,
  };
  final divisions =
      steps ?? (range > 1 && range <= 1000 && (range - range.round()).abs() < 1e-9 ? range.round() : null);
  final raw = props.number('value') ?? min;
  final value = raw.isFinite ? raw.clamp(min, max) : min;

  num snap(double position) {
    final stepped = steps != null
        ? min + range * ((position - min) / range * steps).round() / steps
        : divisions != null
        ? min + (position - min).round()
        : position;
    final snapped = stepped.clamp(min, max);
    return snapped == snapped.roundToDouble() && snapped.abs() < _twoTo53 ? snapped.toInt() : snapped;
  }

  return _LensSlider(
    label: props.string('label') ?? '',
    value: value,
    valueText: ComponentProps.asString(value)!,
    min: min,
    max: max,
    minText: ComponentProps.asString(min)!,
    maxText: ComponentProps.asString(max)!,
    divisions: divisions,
    snap: snap,
    write: range.isFinite ? lensWriterFor(context, props, 'value') : null,
    error: props.validationErrors.firstOrNull,
    hint: lensCheckHint(props),
  );
}

class _LensSlider extends StatefulWidget {
  const _LensSlider({
    required this.label,
    required this.value,
    required this.valueText,
    required this.min,
    required this.max,
    required this.minText,
    required this.maxText,
    required this.divisions,
    required this.snap,
    required this.write,
    required this.error,
    required this.hint,
  });

  final String label;
  final double value;
  final String valueText;
  final double min;
  final double max;
  final String minText;
  final String maxText;
  final int? divisions;
  final num Function(double position) snap;
  final bool Function(Object? value)? write;
  final String? error;
  final String? hint;

  @override
  State<_LensSlider> createState() => _LensSliderState();
}

class _LensSliderState extends State<_LensSlider> {
  bool _held = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dsh = lensColors(context);
    final dark = theme.brightness == Brightness.dark;
    final duration = AppMotion.of(context, AppMotion.quick);
    final edge = theme.textTheme.labelSmall!.copyWith(color: dsh.textTertiary, fontSize: 11);

    return lensLimitUnboundedWidth(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: Row(
              children: [
                Expanded(child: lensFieldLabel(context, widget.label)),
                const SizedBox(width: 12),
                AnimatedContainer(
                  duration: duration,
                  curve: AppMotion.std,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: ShapeDecoration(
                    color: _held
                        ? colors.primary.withValues(alpha: dark ? 0.2 : 0.1)
                        : colors.primary.withValues(alpha: 0),
                    shape: const StadiumBorder(),
                  ),
                  child: Text(
                    widget.valueText,
                    style: AppType.tabular(
                      theme.textTheme.titleSmall!.copyWith(
                        color: _held ? colors.primary : colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          MergeSemantics(
            child: Semantics(
              label: widget.label,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 6,
                  activeTrackColor: colors.primary,
                  inactiveTrackColor: colors.onSurface.withValues(alpha: dark ? 0.12 : 0.08),
                  disabledActiveTrackColor: colors.onSurface.withValues(alpha: 0.24),
                  disabledInactiveTrackColor: colors.onSurface.withValues(alpha: 0.06),
                  thumbColor: dark ? colors.onSurface : Colors.white,
                  disabledThumbColor: colors.surfaceContainerHighest,
                  overlayColor: colors.primary.withValues(alpha: 0.12),
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 20),
                  thumbShape: _LensSoftThumb(
                    ring: colors.primary.withValues(alpha: dark ? 0.55 : 0.35),
                    shadowColor: colors.shadow,
                  ),
                  tickMarkShape: SliderTickMarkShape.noTickMark,
                  trackShape: const RoundedRectSliderTrackShape(),
                  showValueIndicator: ShowValueIndicator.never,
                ),
                child: Slider(
                  value: widget.value,
                  min: widget.min,
                  max: widget.max,
                  divisions: widget.divisions,
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 12),
                  semanticFormatterCallback: (v) => ComponentProps.asString(widget.snap(v))!,
                  onChangeStart: (_) => setState(() => _held = true),
                  onChangeEnd: (_) => setState(() => _held = false),
                  onChanged: widget.write == null
                      ? null
                      : (moved) {
                          if (moved != widget.value) Feel.detent();
                          widget.write!(widget.snap(moved));
                        },
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                Text(widget.minText, style: AppType.tabular(edge)),
                const Spacer(),
                Text(widget.maxText, style: AppType.tabular(edge)),
              ],
            ),
          ),
          if (widget.error != null) ...[
            const SizedBox(height: 4),
            Text(widget.error!, style: theme.textTheme.bodySmall?.copyWith(color: colors.error)),
          ] else if (widget.hint != null) ...[
            const SizedBox(height: 4),
            Text(widget.hint!, style: theme.textTheme.bodySmall?.copyWith(color: dsh.textTertiary)),
          ],
        ],
      ),
    );
  }
}

class _LensSoftThumb extends SliderComponentShape {
  const _LensSoftThumb({required this.ring, required this.shadowColor});

  final Color ring;
  final Color shadowColor;
  static const _radius = 11.0;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size.fromRadius(_radius);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final r = _radius + 2 * activationAnimation.value;
    final shadow = Path()..addOval(Rect.fromCircle(center: center.translate(0, 1), radius: r));
    canvas.drawShadow(shadow, shadowColor.withValues(alpha: 0.35), 2.5, false);
    canvas.drawCircle(center, r, Paint()..color = sliderTheme.thumbColor ?? Colors.white);
    canvas.drawCircle(
      center,
      r - 0.5,
      Paint()
        ..color = ring.withValues(alpha: ring.a * enableAnimation.value)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }
}
