import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../state/composer_insert.dart';
import '../../../state/connection_state.dart';
import '../../../state/hosts_state.dart';
import '../../../ui/common/brief_notice.dart';
import '../../../ui/common/list_page_row.dart';
import '../../../ui/features/feature_widgets.dart' show openSessionInChat;
import '../../../ui/theme/app_icons.dart';
import '../../account/account_models.dart';
import '../../desktop/browser_models.dart';
import '../../state/account_state.dart';
import '../../state/desktop_controller.dart';
import '../../state/session_handoff_state.dart';

class WebCrossChatLink extends ConsumerWidget {
  const WebCrossChatLink({
    super.key,
    required this.computer,
    required this.sessionId,
    this.title,
    this.showUnavailable = false,
  });

  final Computer computer;
  final String sessionId;
  final String? title;
  final bool showUnavailable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final copy = context.l10n;
    final host = HostRef.webrtc(computer.id, name: computer.name);
    final active = ref.watch(activeHostProvider) == host;
    final target = ref.watch(webCrossChatTargetProvider((computer, sessionId)));
    final bound = ref.watch(webCrossAccountProvider.select((state) => state.computers.contains(computer)));
    final canSwitch =
        !active &&
        bound &&
        ref.watch(
          desktopControllerProvider(computer)
              .select((state) => state.status == LinkStatus.online && state.snapshot?.assistantReady == true),
        );
    final canOpen = target.asData?.value == host || canSwitch;
    if (!canOpen && !showUnavailable) return const SizedBox.shrink();
    return ListPageRow(
      icon: AppIcons.chat,
      title: title ?? copy.webCrossOpenChat,
      subtitle: canOpen ? (title == null ? null : copy.webCrossOpenChat) : copy.webCrossAssistantUnavailable,
      onTap: canOpen ? () => _open(context, ref, host) : null,
    );
  }

  Future<void> _open(BuildContext context, WidgetRef ref, HostRef host) async {
    final request = webCrossChatTargetProvider((computer, sessionId));
    try {
      if (ref.read(activeHostProvider) != host) {
        await ref.read(webCrossAccountProvider.notifier).chooseComputer(computer);
        if (!context.mounted || ref.read(activeHostProvider) != host) return;
        await ref.read(remoteConnectionProvider(host).future);
      }
      if (!context.mounted || ref.read(activeHostProvider) != host) return;
      final target = await ref.read(request.future);
      if (!context.mounted || ref.read(activeHostProvider) != host) return;
      if (target == host) {
        openSessionInChat(context, ref, sessionId);
      } else {
        showBriefNotice(context, context.l10n.webCrossChatOnDesktop);
      }
    } on Object {
      if (context.mounted) showBriefNotice(context, context.l10n.webCrossAssistantUnavailable);
    }
  }
}

class WebCrossBrowserChatButton extends ConsumerStatefulWidget {
  const WebCrossBrowserChatButton({
    super.key,
    required this.computer,
    required this.fleetId,
    this.tab,
    this.labelled = false,
  });

  final Computer computer;
  final String fleetId;
  final BrowserTab? tab;
  final bool labelled;

  @override
  ConsumerState<WebCrossBrowserChatButton> createState() => _WebCrossBrowserChatButtonState();
}

class _WebCrossBrowserChatButtonState extends ConsumerState<WebCrossBrowserChatButton> {
  bool _opening = false;

  Future<void> _open(String prompt) async {
    setState(() => _opening = true);
    try {
      final id = await ref.read(webCrossBrowserSessionProvider)(widget.computer, () => mounted);
      if (!mounted) return;
      if (id == null) {
        showBriefNotice(context, context.l10n.webCrossAssistantUnavailable);
        return;
      }
      ref.read(composerInsertProvider.notifier).request(ComposerInsert(token: prompt, sessionId: id));
      openSessionInChat(context, ref, id);
    } on Object {
      if (mounted) showBriefNotice(context, context.l10n.webCrossAssistantUnavailable);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final available = ref.watch(
      desktopControllerProvider(widget.computer).select(
        (state) =>
            state.status == LinkStatus.online &&
            state.snapshot?.assistantReady == true &&
            state.snapshot?.locked == false,
      ),
    );
    final tab = widget.tab;
    final label = tab == null ? copy.webCrossStartBrowserChat : copy.webCrossStartTabChat;
    final prompt = tab == null
        ? copy.webCrossBrowserChatPrompt(widget.fleetId)
        : copy.webCrossTabChatPrompt(widget.fleetId, tab.pageId);
    final onPressed = available && !_opening ? () => _open(prompt) : null;
    if (widget.labelled) {
      return TextButton.icon(onPressed: onPressed, icon: const Icon(AppIcons.chat), label: Text(label));
    }
    return IconButton(tooltip: label, icon: const Icon(AppIcons.chat), onPressed: onPressed);
  }
}
