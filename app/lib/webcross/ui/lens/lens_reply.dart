import 'dart:convert';

import 'package:a2ui_core/a2ui_core.dart';
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' as ui;

import '../../../feel/feel.dart';
import '../../../l10n/l10n.dart';
import '../../../state/chat_state.dart';
import '../../../ui/theme/app_icons.dart';
import '../../../ui/theme/theme.dart';
import '../../lens/lens_log.dart';
import '../privacy/ai_consent_dialog.dart' show ensureWebCrossChatAiConsent;
import 'lens_basic_catalog.dart';
import 'lens_catalog.dart';
import 'lens_theme.dart';

final _hint = RegExp(r'^\s*<!--\s*ui:(table|chart|form|cards|checklist|auto)\s*-->\s*', caseSensitive: false);
final _fenceStart = RegExp(r'^(?:`{3,}|~{3,})');
final _fenceEnd = RegExp(r'^(?:`+|~+)$');
final _line = RegExp(r'[^\n]+');

String lensReplyText(String text) {
  if (!text.contains('<!--')) return text;
  final prefix = _hint.firstMatch(text);
  if (prefix != null) return text.substring(prefix.end);

  var fence = '';
  for (final line in _line.allMatches(text)) {
    final value = line[0]!.trim();
    if (fence.isNotEmpty) {
      if (value.startsWith(fence) && _fenceEnd.hasMatch(value)) fence = '';
      continue;
    }
    fence = _fenceStart.firstMatch(value)?[0] ?? '';
    if (fence.isNotEmpty) continue;

    final marker = _hint.firstMatch(value);
    if (marker != null && marker.end == value.length) {
      final end = line.end < text.length ? line.end + 1 : line.end;
      return text.replaceRange(line.start, end, '');
    }
  }
  return text;
}

class LensReply extends ConsumerWidget {
  const LensReply({super.key, required this.session, required this.seq, required this.child});
  final String session;
  final int seq;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = chatProvider(session);
    final controller = ref.watch(provider.notifier);
    final card = ref.watch(provider.select((_) => LensLog.read(controller.events).cards[seq]));
    if (card == null) return child;
    return LensSurface(
      key: ValueKey((session, card.seq)),
      card: card,
      send: (text) async {
        if (!await ensureWebCrossChatAiConsent(context, ref, sessionId: session)) return false;
        return controller.send(text, mode: SendMode.queue, verbatim: true);
      },
      original: child,
    );
  }
}

class LensSurface extends StatefulWidget {
  const LensSurface({super.key, required this.card, required this.send, required this.original});
  final LensCard card;
  final Future<bool> Function(String) send;
  final Widget original;

  @override
  State<LensSurface> createState() => _LensSurfaceState();
}

class _LensSurfaceState extends State<LensSurface> {
  final processor = MessageProcessor<ComponentImplementation>(catalogs: [lensBasicCatalog(), lensCatalog]);
  SurfaceModel<ComponentImplementation>? surface;
  bool locked = false;
  bool expanded = false;

  @override
  void initState() {
    super.initState();
    processor.model.onAction.subscribe(_submit);
    processor.model.onError.subscribe((_) {
      if (mounted && surface != null) setState(() => surface = null);
    });
    try {
      processor.processMessages(widget.card.message);
      surface = processor.model.getSurface(widget.card.id);
    } on A2uiError catch (error) {
      debugPrint('Lens: ${error.code}');
    }
  }

  Future<void> _submit(A2uiRendererAction action) async {
    if (locked) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => locked = true);
    final values = {...action.context};
    final button = widget.card.actions[action.sourceComponentId];
    final summary = button?.label ?? action.name;
    // ChoicePicker writes lists even for a single selection.
    for (final key in button?.choices ?? const <String>{}) {
      if (values[key] case final List selected) values[key] = selected.firstOrNull;
    }
    final payload = jsonEncode({
      'surfaceId': action.surfaceId,
      'action': action.name,
      'sourceComponentId': action.sourceComponentId,
      'timestamp': action.timestamp.toUtc().toIso8601String(),
      'summary': summary,
      'context': values,
    });
    final ok = await widget.send('[A2UI Action] $summary\n```json\n$payload\n```');
    if (!ok && mounted) setState(() => locked = false);
  }

  @override
  void dispose() {
    processor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final model = surface;
    if (model == null) return widget.original;
    final card = widget.card;
    final theme = Theme.of(context);
    final dsh = lensColors(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!card.collapse || expanded) widget.original,
        if (card.collapse) ...[
          if (expanded) const SizedBox(height: AppSpace.inTurn),
          Row(
            children: [
              if (card.lead.isNotEmpty)
                Expanded(
                  child: Text(card.lead, style: AppType.chatBody(context, color: theme.colorScheme.onSurface)),
                )
              else
                const Spacer(),
              const SizedBox(width: AppSpace.sm),
              IconButton(
                tooltip: expanded ? context.l10n.commonCollapse : context.l10n.chatViewOriginal,
                onPressed: () {
                  Feel.tap();
                  setState(() => expanded = !expanded);
                },
                icon: Icon(expanded ? AppIcons.collapse : AppIcons.expand, size: 20, color: dsh.textTertiary),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.inTurn),
        ],
        Localizations.override(
          context: context,
          delegates: const [ui.GlobalMaterialLocalizations.delegate],
          child: ui.Theme(
            data: bridgeMaterialUiTheme(theme),
            child: ui.Material(
              type: ui.MaterialType.transparency,
              child: AnimatedOpacity(
                opacity: locked ? 0.65 : 1,
                duration: AppMotion.of(context, AppMotion.quick),
                child: AbsorbPointer(
                  absorbing: locked,
                  child: A2uiSurface(surface: model),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
