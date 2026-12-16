import 'dart:math' as math;
import 'dart:typed_data';

import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:a2ui_flutter/basic_catalog.dart';
import 'package:flutter/material.dart';

import '../../../ui/chat/dsh_ui/dsh_ui_style.dart';
import '../../../ui/theme/app_icons.dart';
import '../../../ui/theme/theme.dart';
import 'lens_basic_inputs.dart';
import 'lens_basic_layout.dart';
import 'lens_theme.dart';

/// App-styled replacement for `a2ui_flutter`'s `basicCatalog()` so every A2UI
/// v1.0 basic component follows dsh-go's glass, squircle, typography, and
/// Phosphor icon specifications while keeping the official schemas and functions.
CatalogImplementation lensBasicCatalog({String locale = 'en-US', OpenUrlCallback? openUrl}) {
  final builders = <String, ComponentWidgetBuilder>{
    'AudioPlayer': _buildWrappedMedia(BasicComponents.audioPlayer.builder),
    'Button': buildLensButton,
    'Card': buildLensCard,
    'CheckBox': buildLensCheckBox,
    'ChoicePicker': buildLensChoicePicker,
    'Column': buildLensColumn,
    'DateTimeInput': buildLensDateTimeInput,
    'Divider': buildLensDivider,
    'Icon': _buildLensIcon,
    'Image': _buildLensImage,
    'List': buildLensList,
    'Modal': buildLensModal,
    'Row': buildLensRow,
    'Slider': buildLensSlider,
    'Tabs': buildLensTabs,
    'Text': _buildLensText,
    'TextField': buildLensTextField,
    'Video': _buildWrappedMedia(BasicComponents.video.builder),
  };

  return CatalogImplementation(
    id: BasicCatalog.v1_0Id,
    components: [for (final entry in builders.entries) _implement(entry.key, entry.value)],
    functions: BasicCatalog.v1_0(locale: locale, openUrl: openUrl).functions.values.toList(),
    schemaId: BasicComponents.api.schemaId,
    title: BasicComponents.api.title,
    description: BasicComponents.api.description,
    protocolVersion: BasicComponents.api.protocolVersion,
    instructions: BasicComponents.api.instructions,
    definitions: BasicComponents.api.definitions,
  );
}

ComponentImplementation _implement(String name, ComponentWidgetBuilder builder) {
  final definition = BasicComponents.api.components[name]!;
  return ComponentImplementation(
    name: name,
    schema: definition.schema,
    allowedParents: definition.allowedParents,
    allowedChildren: definition.allowedChildren,
    builder: builder,
  );
}

ComponentWidgetBuilder _buildWrappedMedia(ComponentWidgetBuilder inner) =>
    (context, node, props, buildChild) => DecoratedBox(
      decoration: ShapeDecoration(color: lensWellColor(context), shape: Squircle.border(DshUiMetrics.wellRadius)),
      child: Padding(padding: const EdgeInsets.all(12), child: inner(context, node, props, buildChild)),
    );

// ───────────────────────── Text ─────────────────────────

Widget _buildLensText(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final text = props.string('text') ?? '';
  final variant = props.string('variant');
  final theme = Theme.of(context);
  final textTheme = theme.textTheme;
  final dsh = lensColors(context);

  TextStyle? styleOf(String? v) => switch (v) {
    'h1' => textTheme.headlineLarge,
    'h2' => textTheme.headlineMedium,
    'h3' => textTheme.headlineSmall,
    'h4' => textTheme.titleLarge,
    'h5' => textTheme.titleMedium,
    'caption' => textTheme.bodySmall?.copyWith(color: dsh.textTertiary),
    _ => null,
  };

  TextStyle? fontOf(TextStyle? style) => style == null
      ? null
      : TextStyle(
          fontSize: style.fontSize,
          fontWeight: style.fontWeight,
          height: style.height,
          letterSpacing: style.letterSpacing,
          color: style.color,
        );

  final style = styleOf(variant);
  if (style == null) {
    if (A2uiMarkdown.maybeOf(context) case final markdown?) {
      return markdown(context, text, DefaultTextStyle.of(context).style);
    }
  }

  final inlineCode = AppType.mono(
    size: (style?.fontSize ?? DefaultTextStyle.of(context).style.fontSize ?? 14) * 0.88,
    color: dsh.codeWellFg,
  ).copyWith(backgroundColor: dsh.codeWellBg);

  final span = _simpleMarkdown(
    text,
    blocks: style == null,
    inlineCode: inlineCode,
    headingStyle: (level) => fontOf(styleOf('h${math.min(level, 5)}')),
  );

  final widget = span.children == null ? Text(span.text!, style: fontOf(style)) : Text.rich(span, style: fontOf(style));
  if (variant != null && variant.startsWith('h')) {
    return Semantics(header: true, child: widget);
  }
  return widget;
}

final _headingLine = RegExp(r'^(#{1,6})\s+(.*)$');
final _bulletLine = RegExp(r'^[-*]\s+(.*)$');
final _inlineToken = RegExp(
  r'\*\*(.+?)\*\*|(?<!\w)__(.+?)__(?!\w)|\*([^\s*](?:[^*\n]*[^\s*])?)\*|(?<!\w)_([^\s_](?:[^_\n]*[^\s_])?)_(?!\w)|~~(.+?)~~|`([^`\n]+)`|!\[([^\]\n]*)\]\([^)\n]*\)|\[([^\]\n]+)\]\([^)\n]*\)',
);

TextSpan _simpleMarkdown(
  String source, {
  required bool blocks,
  required TextStyle inlineCode,
  required TextStyle? Function(int level) headingStyle,
}) {
  final lines = source.replaceAll('\r\n', '\n').split('\n');
  if (lines.length == 1 && !blocks) {
    return _inlineSpan(lines.first, inlineCode);
  }
  final children = <InlineSpan>[];
  for (var i = 0; i < lines.length; i++) {
    if (i > 0) children.add(const TextSpan(text: '\n'));
    final line = lines[i];
    if (blocks) {
      if (_headingLine.firstMatch(line) case final m?) {
        final level = m.group(1)!.length;
        children.add(TextSpan(style: headingStyle(level), children: [_inlineSpan(m.group(2)!, inlineCode)]));
        continue;
      }
      if (_bulletLine.firstMatch(line) case final m?) {
        children.add(
          TextSpan(
            children: [
              const TextSpan(text: '• '),
              _inlineSpan(m.group(1)!, inlineCode),
            ],
          ),
        );
        continue;
      }
    }
    children.add(_inlineSpan(line, inlineCode));
  }
  return TextSpan(children: children);
}

TextSpan _inlineSpan(String text, TextStyle inlineCode) {
  final spans = <InlineSpan>[];
  var at = 0;
  for (final m in _inlineToken.allMatches(text)) {
    if (m.start > at) spans.add(TextSpan(text: text.substring(at, m.start)));
    if (m.group(1) ?? m.group(2) case final bold?) {
      spans.add(
        TextSpan(
          text: bold,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      );
    } else if (m.group(3) ?? m.group(4) case final italic?) {
      spans.add(
        TextSpan(
          text: italic,
          style: const TextStyle(fontStyle: FontStyle.italic),
        ),
      );
    } else if (m.group(5) case final strike?) {
      spans.add(
        TextSpan(
          text: strike,
          style: const TextStyle(decoration: TextDecoration.lineThrough),
        ),
      );
    } else if (m.group(6) case final code?) {
      spans.add(TextSpan(text: code, style: inlineCode));
    } else {
      spans.add(TextSpan(text: m.group(7) ?? m.group(8) ?? ''));
    }
    at = m.end;
  }
  if (at == 0) return TextSpan(text: text);
  if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
  return TextSpan(children: spans);
}

// ───────────────────────── Icon ─────────────────────────

const _icons = <String, IconData>{
  'accountCircle': AppIcons.account,
  'add': AppIcons.add,
  'arrowBack': AppIcons.back,
  'arrowForward': AppIcons.forward,
  'attachFile': AppIcons.link,
  'calendarToday': AppIcons.today,
  'call': AppIcons.call,
  'camera': AppIcons.camera,
  'check': AppIcons.done,
  'close': AppIcons.close,
  'delete': AppIcons.delete,
  'download': AppIcons.download,
  'edit': AppIcons.edit,
  'event': AppIcons.calendar,
  'error': AppIcons.error,
  'fastForward': AppIcons.skipForward,
  'favorite': AppIcons.postLikeActive,
  'favoriteOff': AppIcons.postLike,
  'folder': AppIcons.folder,
  'help': AppIcons.question,
  'home': AppIcons.home,
  'info': AppIcons.info,
  'locationOn': AppIcons.plan,
  'lock': AppIcons.lock,
  'lockOpen': AppIcons.unlock,
  'mail': AppIcons.mail,
  'menu': AppIcons.menu,
  'moreVert': AppIcons.moreVertical,
  'moreHoriz': AppIcons.more,
  'notificationsOff': AppIcons.notificationsOff,
  'notifications': AppIcons.notifications,
  'pause': AppIcons.pause,
  'payment': AppIcons.balance,
  'person': AppIcons.profile,
  'phone': AppIcons.call,
  'photo': AppIcons.image,
  'play': AppIcons.play,
  'print': AppIcons.document,
  'refresh': AppIcons.refresh,
  'rewind': AppIcons.skipBack,
  'search': AppIcons.search,
  'send': AppIcons.send,
  'settings': AppIcons.settings,
  'share': AppIcons.share,
  'shoppingCart': AppIcons.workshop,
  'skipNext': AppIcons.pageNext,
  'skipPrevious': AppIcons.pagePrevious,
  'star': AppIcons.favoriteActive,
  'starHalf': AppIcons.favoriteActive,
  'starOff': AppIcons.favorite,
  'stop': AppIcons.stop,
  'upload': AppIcons.uploadToHost,
  'visibility': AppIcons.showSecret,
  'visibilityOff': AppIcons.hideSecret,
  'volumeDown': AppIcons.readAloud,
  'volumeMute': AppIcons.notificationsOff,
  'volumeOff': AppIcons.notificationsOff,
  'volumeUp': AppIcons.readAloud,
  'warning': AppIcons.warning,
};

Widget _buildLensIcon(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  if (props.value('name') case {'svgPath': final String _}) {
    return BasicComponents.icon.builder(context, node, props, buildChild);
  }
  return Icon(_icons[props.string('name')] ?? AppIcons.question);
}

// ───────────────────────── Image ─────────────────────────

Widget _buildLensImage(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final url = props.string('url') ?? '';
  if (url.isEmpty) return const SizedBox.shrink();
  final description = props.string('description') ?? '';
  final variant = props.string('variant');
  final dsh = lensColors(context);
  final brokenIcon = DecoratedBox(
    decoration: ShapeDecoration(color: lensWellColor(context), shape: Squircle.border(DshUiMetrics.wellRadius)),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Icon(AppIcons.imageBroken, size: 18, color: dsh.textTertiary),
    ),
  );
  final broken = description.isEmpty ? brokenIcon : Semantics(image: true, label: description, child: brokenIcon);
  final ImageProvider? provider = url.startsWith('http://') || url.startsWith('https://')
      ? NetworkImage(url)
      : _DataUrlImage.tryParse(url);
  final image = provider == null
      ? broken
      : Image(
          image: provider,
          fit: BoxFit.values.asNameMap()[props.string('fit')] ?? (variant == 'header' ? BoxFit.cover : BoxFit.fill),
          semanticLabel: description,
          excludeFromSemantics: description.isEmpty,
          errorBuilder: (context, error, stackTrace) => broken,
        );
  return switch (variant) {
    'icon' => _atStart(SizedBox.square(dimension: 24, child: image)),
    'avatar' => _atStart(SizedBox.square(dimension: 40, child: ClipOval(child: image))),
    'smallFeature' => _atStart(
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 100),
        child: Squircle.clip(radius: DshUiMetrics.wellRadius, child: image),
      ),
    ),
    'largeFeature' => ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 400),
      child: Squircle.clip(radius: DshUiMetrics.wellRadius, child: image),
    ),
    'header' => SizedBox(
      height: 200,
      child: Squircle.clip(radius: DshUiMetrics.wellRadius, child: image),
    ),
    _ => Squircle.clip(radius: DshUiMetrics.wellRadius, child: image),
  };
}

Widget _atStart(Widget child) =>
    Align(alignment: AlignmentDirectional.topStart, widthFactor: 1, heightFactor: 1, child: child);

class _DataUrlImage extends MemoryImage {
  const _DataUrlImage._(this._url, super.bytes);

  static _DataUrlImage? tryParse(String url) {
    final data = Uri.tryParse(url)?.data;
    if (data == null || !data.mimeType.toLowerCase().startsWith('image/')) return null;
    final Uint8List bytes;
    try {
      bytes = data.contentAsBytes();
    } on FormatException {
      return null;
    }
    return _DataUrlImage._(url, bytes);
  }

  final String _url;

  @override
  bool operator ==(Object other) => other is _DataUrlImage && other._url == _url && other.scale == scale;

  @override
  int get hashCode => Object.hash(_url, scale);
}
