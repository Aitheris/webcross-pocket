import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:flutter/material.dart';
import 'package:json_schema_builder/json_schema_builder.dart';

import '../../../ui/chat/dsh_ui/dsh_ui_model.dart';
import '../../../ui/chat/dsh_ui/dsh_ui_rolling.dart';
import '../../../ui/chat/dsh_ui/dsh_ui_style.dart';
import '../../../ui/chat/dsh_ui/dsh_ui_widgets.dart';
import '../../../ui/chat/render/markdown_image.dart';
import '../../../ui/theme/theme.dart';
import '../../lens/lens_log.dart';
import 'lens_chart.dart';
import 'lens_theme.dart';

final lensCatalog = CatalogImplementation(
  id: lensCatalogId,
  protocolVersion: A2uiProtocolVersion.v1_0,
  components: [
    for (final entry in const {
      'CardHeader': ['title', 'subtitle', 'nested'],
      'StyledText': ['text', 'variant'],
      'Badge': ['label', 'tone'],
      'Stat': ['label', 'value', 'delta'],
      'ImageGallery': ['items'],
      'Chart': ['kind', 'data'],
      'Table': ['columns', 'rows'],
    }.entries)
      ComponentImplementation(
        name: entry.key,
        schema: Schema.object(properties: {for (final key in entry.value) key: CommonSchemasV1.dynamicValue}),
        builder: (context, node, props, _) => _extension(context, entry.key, node.instanceId, props),
      ),
  ],
);

Widget _extension(BuildContext context, String type, String id, ComponentProps props) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  final dsh = lensColors(context);

  switch (type) {
    case 'ImageGallery':
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          for (final item in props.list('items').whereType<Map>())
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                MarkdownImage(url: item['path'] as String, width: 480, height: 200),
                if (item['title'] case final String title) Text(title, style: theme.textTheme.titleSmall),
                if (item['description'] case final String description)
                  Text(description, style: theme.textTheme.bodySmall?.copyWith(color: dsh.textTertiary)),
              ],
            ),
        ],
      );

    case 'CardHeader':
      final title = props.string('title');
      final subtitle = props.string('subtitle');
      final nested = (props.boolean('nested') ?? false) || LensCardScope.depthOf(context) > 1;
      final titleStyle = (nested ? theme.textTheme.titleSmall : theme.textTheme.titleMedium)?.copyWith(
        color: colors.onSurface,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null && title.isNotEmpty) Semantics(header: true, child: Text(title, style: titleStyle)),
          if (subtitle != null && subtitle.isNotEmpty) ...[
            if (title != null && title.isNotEmpty) const SizedBox(height: 4),
            Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: dsh.textTertiary)),
          ],
        ],
      );

    case 'StyledText':
      final variant = props.string('variant');
      final style = switch (variant) {
        'h1' => theme.textTheme.headlineSmall?.copyWith(color: colors.onSurface),
        'h2' => theme.textTheme.titleLarge?.copyWith(color: colors.onSurface),
        'h3' => theme.textTheme.titleMedium?.copyWith(color: colors.onSurface),
        'muted' => theme.textTheme.bodyMedium?.copyWith(color: dsh.textTertiary),
        'body' => theme.textTheme.bodyMedium?.copyWith(color: colors.onSurface),
        _ => theme.textTheme.bodySmall?.copyWith(color: dsh.textTertiary),
      };
      final text = Text(props.string('text') ?? '', style: style);
      return variant == 'h1' || variant == 'h2' || variant == 'h3' ? Semantics(header: true, child: text) : text;

    case 'Badge':
      final (bg, fg) = switch (props.string('tone')) {
        'danger' || 'error' => (dsh.dangerContainer, dsh.onDangerContainer),
        'warn' || 'warning' => (dsh.warningContainer, dsh.onWarningContainer),
        'success' || 'good' => (dsh.successContainer, dsh.onSuccessContainer),
        'info' => (dsh.infoContainer, dsh.onInfoContainer),
        _ => (colors.primaryContainer, colors.onPrimaryContainer),
      };
      return Align(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: 1,
        heightFactor: 1,
        child: DecoratedBox(
          decoration: ShapeDecoration(color: bg, shape: Squircle.border(DshUiMetrics.tagRadius)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            child: Text(
              props.string('label') ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(color: fg, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      );

    case 'Stat':
      final label = props.string('label') ?? '';
      final value = props.string('value') ?? '';
      final caption = props.string('delta');
      return Semantics(
        container: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Text(label, style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: DshUiRollingValue(
                value,
                number: theme.textTheme.headlineMedium!.copyWith(color: colors.onSurface),
                unit: theme.textTheme.titleSmall!.copyWith(color: colors.onSurfaceVariant, fontWeight: FontWeight.w400),
              ),
            ),
            if (caption != null) Text(caption, style: theme.textTheme.bodySmall?.copyWith(color: dsh.textTertiary)),
          ],
        ),
      );

    case 'Chart':
      final points = props.list('data').whereType<Map>().toList();
      final kind = switch (props.string('kind')) {
        'line' => DshUiChartKind.line,
        'pie' => DshUiChartKind.donut,
        _ => DshUiChartKind.bar,
      };
      return LensChart(
        chart: DshUiChart(
          path: id,
          kind: kind,
          categories: [for (final point in points) ComponentProps.asString(point['label']) ?? ''],
          series: [
            DshUiSeries(values: [for (final point in points) ComponentProps.asNumber(point['value'])]),
          ],
        ),
      );

    default:
      final columns = props.list('columns').whereType<Map>().toList();
      return DshUiNodeView(
        node: DshUiTable(
          path: id,
          columns: [
            for (final c in columns)
              DshUiColumn(
                ComponentProps.asString(c['label']) ?? '',
                c['align'] == 'end' || c['align'] == 'right' ? DshUiAlign.end : DshUiAlign.start,
              ),
          ],
          rows: [
            for (final row in props.list('rows').whereType<Map>())
              [for (final c in columns) ComponentProps.asString(row[c['key']]) ?? ''],
          ],
        ),
      );
  }
}
