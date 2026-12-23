import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/connection_state.dart';
import '../../state/hosts_state.dart';
import '../../ui/common/app_sheet.dart' show groupTitleStyle;
import '../../ui/common/brief_notice.dart';
import '../../ui/common/list_page_row.dart';
import '../../ui/common/session_navigation.dart';
import '../../ui/features/feature_kit.dart' show QuietSpinner;
import '../../ui/plugins/plugin_widgets.dart' show PluginBadge, PluginBadgeTone, pluginRowTitle;
import '../../ui/shell/page_frame.dart';
import '../../ui/theme/app_icons.dart';
import '../../ui/theme/theme.dart';
import '../account/automation_templates.dart';
import '../state/account_state.dart';
import '../state/ai_consent_state.dart' show resolveActiveChatAiProvider;
import '../state/desktop_controller.dart';
import '../state/session_handoff_state.dart';
import 'account/account_page.dart';
import 'privacy/ai_consent_dialog.dart' show ensureWebCrossAiConsent;
import 'workspace/computer_picker.dart';

final _templates = FutureProvider.autoDispose.family<TemplatePage, (int, String)>(
  (ref, key) => ref.watch(webCrossAccountRepositoryProvider).automationTemplates(key.$1, key.$2),
  retry: (_, _) => null,
);

class AutomationTemplates extends ConsumerStatefulWidget {
  const AutomationTemplates({super.key});

  @override
  ConsumerState<AutomationTemplates> createState() => _AutomationTemplatesState();
}

class _AutomationTemplatesState extends ConsumerState<AutomationTemplates> {
  int _page = 1;
  int _totalPages = 1;
  String? _loadingId;
  bool _loadingSend = false;

  Future<void> _select(TemplateSummary item, String language, {required bool send}) async {
    setState(() {
      _loadingId = item.id;
      _loadingSend = send;
    });
    final copy = context.l10n;
    try {
      final template = await ref.read(webCrossAccountRepositoryProvider).automationTemplate(item.id, language);
      if (!mounted) return;
      if (send) {
        await _send(context, ref, template, language);
      } else {
        await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => _Detail(template, language)));
      }
    } on Object {
      if (mounted) showBriefNotice(context, copy.webCrossTemplateError);
    } finally {
      if (mounted) {
        setState(() {
          _loadingId = null;
          _loadingSend = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final colors = DshColors.of(context);
    final language = Localizations.localeOf(context).languageCode;
    final provider = _templates((_page, language));
    final catalog = ref.watch(provider);
    final data = catalog.value;
    if (data != null) {
      _totalPages = data.pageSize > 0 ? math.max(1, (data.total / data.pageSize).ceil()) : 1;
    }
    final showPager = _page > 1 || _totalPages > 1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(header: true, child: Text(copy.webCrossTemplates, style: groupTitleStyle(context))),
                ),
                if (showPager)
                  _TemplatePager(
                    page: _page,
                    totalPages: _totalPages,
                    busy: _loadingId != null,
                    onPrevious: () => setState(() => _page--),
                    onNext: () => setState(() => _page++),
                  ),
              ],
            ),
          ),
          const ListPageCard(margin: EdgeInsets.zero, children: [_Target()]),
          const SizedBox(height: 12),
          if (catalog.isLoading && data == null)
            const ListPageCard(
              margin: EdgeInsets.zero,
              children: [QuietSpinner(padding: EdgeInsets.symmetric(vertical: 32))],
            )
          else if (catalog.hasError && data == null)
            ListPageCard(
              margin: EdgeInsets.zero,
              children: [
                ListPageRow(
                  icon: AppIcons.error,
                  title: copy.webCrossTemplateError,
                  meta: copy.commonRetry,
                  chevron: false,
                  onTap: () => ref.invalidate(provider),
                ),
              ],
            )
          else if (data != null && data.items.isEmpty)
            ListPageCard(
              margin: EdgeInsets.zero,
              children: [
                ListPageRow(icon: AppIcons.automation, iconColor: colors.textTertiary, title: copy.webCrossTemplateEmpty),
              ],
            )
          else if (data != null)
            for (var i = 0; i < data.items.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              _TemplateCard(
                item: data.items[i],
                busy: _loadingId != null,
                sending: _loadingId == data.items[i].id && _loadingSend,
                onOpen: () => _select(data.items[i], language, send: false),
                onSend: () => _select(data.items[i], language, send: true),
              ),
            ],
        ],
      ),
    );
  }
}

class _TemplatePager extends StatelessWidget {
  const _TemplatePager({
    required this.page,
    required this.totalPages,
    required this.busy,
    required this.onPrevious,
    required this.onNext,
  });

  final int page;
  final int totalPages;
  final bool busy;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: copy.webCrossTemplatePrevious,
          icon: const Icon(AppIcons.pagePrevious, size: 16),
          style: IconButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(32, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          visualDensity: VisualDensity.compact,
          onPressed: page <= 1 || busy ? null : onPrevious,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            '$page / $totalPages',
            style: AppType.tabular(theme.textTheme.bodySmall!.copyWith(color: colors.textTertiary)),
          ),
        ),
        IconButton(
          tooltip: copy.webCrossTemplateNext,
          icon: const Icon(AppIcons.pageNext, size: 16),
          style: IconButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(32, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          visualDensity: VisualDensity.compact,
          onPressed: page >= totalPages || busy ? null : onNext,
        ),
      ],
    );
  }
}

class _TemplateCard extends StatelessWidget {
  const _TemplateCard({
    required this.item,
    required this.busy,
    required this.sending,
    required this.onOpen,
    required this.onSend,
  });

  final TemplateSummary item;
  final bool busy;
  final bool sending;
  final VoidCallback onOpen;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = DshColors.of(context);
    final platformText = item.platforms.join(' / ');
    final badgeLabel = {
      ?item.category,
      if (platformText.isNotEmpty) platformText,
    }.join(' · ');
    final metaStyle = theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary, height: 1.35);

    return ListPageCard(
      margin: EdgeInsets.zero,
      children: [
        InkWell(
          onTap: busy ? null : onOpen,
          splashFactory: rowSplash(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: pluginRowTitle(context)),
                    ),
                    const SizedBox(width: 12),
                    _TemplateSendButton(
                      tooltip: copy.webCrossTemplateSend,
                      label: copy.commonSend,
                      sending: sending,
                      onPressed: busy ? null : onSend,
                    ),
                  ],
                ),
                if (item.description.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    item.description,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.45),
                  ),
                ],
                if (badgeLabel.isNotEmpty || item.schedule.isNotEmpty || item.scope.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (badgeLabel.isNotEmpty) PluginBadge(badgeLabel, tone: PluginBadgeTone.official),
                      if (item.schedule.isNotEmpty) Text(item.schedule, style: metaStyle),
                      if (item.scope.isNotEmpty) Text(item.scope, style: metaStyle),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _TemplateSendButton extends StatelessWidget {
  const _TemplateSendButton({
    required this.tooltip,
    required this.label,
    required this.sending,
    required this.onPressed,
  });

  final String tooltip;
  final String label;
  final bool sending;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final track = dark ? Colors.white.withValues(alpha: 0.09) : scheme.onSurface.withValues(alpha: 0.06);
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: FilledButton.tonal(
          style: FilledButton.styleFrom(
            backgroundColor: track,
            foregroundColor: scheme.primary,
            minimumSize: const Size(56, 30),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
            shape: const StadiumBorder(),
            elevation: 0,
            textStyle: theme.textTheme.labelLarge?.copyWith(fontSize: 13.5),
          ),
          onPressed: onPressed,
          child: sending
              ? SizedBox.square(
                  dimension: 12,
                  child: CircularProgressIndicator(strokeWidth: 1.8, strokeCap: StrokeCap.round, color: scheme.primary),
                )
              : Text(label),
        ),
      ),
    );
  }
}

class _Target extends ConsumerWidget {
  const _Target();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(webCrossAccountProvider);
    return ListPageRow(
      icon: AppIcons.computer,
      title: context.l10n.featuresScheduleRunLocation,
      value: account.selected?.name ?? context.l10n.webCrossComputers,
      onTap: () => account.signedIn ? showWebCrossComputers(context) : openWebCrossAccount(context),
    );
  }
}

class _Detail extends ConsumerStatefulWidget {
  const _Detail(this.template, this.language);
  final String language;
  final AutomationTemplate template;

  @override
  ConsumerState<_Detail> createState() => _DetailState();
}

class _DetailState extends ConsumerState<_Detail> {
  bool _sending = false;

  Future<void> _submit() async {
    setState(() => _sending = true);
    await _send(context, ref, widget.template, widget.language);
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final item = widget.template;
    return AppPage.list(
      title: item.name,
      subtitle: Text(item.summary),
      children: [
        ListPageCard(
          children: [
            const _Target(),
            ListPageRow(title: copy.webCrossTemplateOutput, subtitle: item.outputs.join('\n'), subtitleMaxLines: 8),
            ListPageRow(title: copy.webCrossTemplateSteps, subtitle: item.steps.join('\n'), subtitleMaxLines: 30),
            ListPageRow(
              title: copy.webCrossTemplatePrepare,
              subtitle: item.prerequisites.join('\n'),
              subtitleMaxLines: 8,
            ),
            ListPageRow(title: copy.webCrossTemplateFields),
            for (final section in [...item.presets, ...item.groups])
              ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text(section.label),
                expandedAlignment: Alignment.centerLeft,
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                children: [Text(section.items.join('\n'))],
              ),
            for (final section in item.instruction.split(RegExp(r'^## ', multiLine: true)))
              if (section.trim().isNotEmpty)
                ExpansionTile(
                  shape: const Border(),
                  collapsedShape: const Border(),
                  title: Text(section.split('\n').first),
                  expandedAlignment: Alignment.centerLeft,
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  children: [Text(section.split('\n').skip(1).join('\n').trim())],
                ),
            ListPageRow(icon: AppIcons.send, title: copy.webCrossTemplateSend, onTap: _sending ? null : _submit),
          ],
        ),
      ],
    );
  }
}

Future<void> _send(BuildContext context, WidgetRef ref, AutomationTemplate template, String language) async {
  final account = ref.read(webCrossAccountProvider);
  final computer = account.selected;
  if (!account.signedIn) return openWebCrossAccount(context);
  if (computer == null) return showWebCrossComputers(context);

  final copy = context.l10n;
  final host = HostRef.webrtc(computer.id, name: computer.name);
  try {
    final id = await ref.read(webCrossBrowserSessionProvider)(computer, () => context.mounted);
    if (!context.mounted) return;
    final connection = ref.read(remoteConnectionProvider(host)).value;
    if (id == null || connection == null || ref.read(activeHostProvider) != host) {
      showBriefNotice(context, copy.webCrossAssistantUnavailable);
      return;
    }
    final desktop = ref.read(desktopControllerProvider(computer));
    final snapshot = desktop.snapshot;
    final available = desktop.status == LinkStatus.online && snapshot != null && !snapshot.locked;
    final browsers = available ? snapshot.browsers.map((browser) => browser.toTemplateChoice()).toList() : null;
    final aiProvider = resolveActiveChatAiProvider(ref.read, sessionId: id);
    if (!await ensureWebCrossAiConsent(context, ref, provider: aiProvider)) return;
    if (!context.mounted || ref.read(activeHostProvider) != host) return;
    await connection.client.prompt(id, template.prompt(language, browsers: browsers));
    if (context.mounted && ref.read(activeHostProvider) == host) openSessionInChat(context, ref, id);
  } on Object {
    if (context.mounted) showBriefNotice(context, copy.webCrossTemplateSendError);
  }
}
