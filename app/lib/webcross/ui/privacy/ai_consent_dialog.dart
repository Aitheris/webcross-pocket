import 'dart:async';

import 'package:dsh_client/dsh_client.dart' show ModelSelection;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../ui/common/app_dialog.dart';
import '../../../ui/theme/theme.dart';
import '../../config/app_config.dart';
import '../../state/ai_consent_state.dart';
import '../external_link.dart';

Future<bool> ensureWebCrossAiConsent(
  BuildContext context,
  WidgetRef ref, {
  required AiProviderIdentity provider,
}) => _ensureConsent(context, ref.read, provider: provider);

Future<bool> ensureWebCrossAiConsentForContainer(
  BuildContext context,
  ProviderContainer container, {
  required AiProviderIdentity provider,
}) => _ensureConsent(context, container.read, provider: provider);

Future<bool> ensureWebCrossChatAiConsent(
  BuildContext context,
  WidgetRef ref, {
  String? sessionId,
  ModelSelection? selection,
}) => _ensureChatConsent(context, ref.read, sessionId: sessionId, selection: selection);

Future<bool> ensureWebCrossChatAiConsentForContainer(
  BuildContext context,
  ProviderContainer container, {
  String? sessionId,
  ModelSelection? selection,
}) => _ensureChatConsent(context, container.read, sessionId: sessionId, selection: selection);

Future<bool> _ensureChatConsent(
  BuildContext context,
  ProviderReader read, {
  String? sessionId,
  ModelSelection? selection,
}) async {
  if (!read(aiDataConsentRequiredProvider)) return true;
  final provider = await loadActiveChatAiProvider(read, sessionId: sessionId, selectionOverride: selection);
  if (!context.mounted) return false;
  return _ensureConsent(context, read, provider: provider);
}

Future<bool> _ensureConsent(
  BuildContext context,
  ProviderReader read, {
  required AiProviderIdentity provider,
}) async {
  if (!read(aiDataConsentRequiredProvider)) return true;
  final state = await read(webCrossAiConsentProvider.notifier).ensureLoaded();
  if (!state.needsConsent(provider)) return true;
  if (!context.mounted) return false;
  // Only treat as a switch once at least one concrete provider has been approved.
  final isNewProvider = state.consented && state.approvedProviders.isNotEmpty && provider.isConcrete;
  final fallbackRecipient = context.l10n.webCrossAiConsentConfiguredProvider;
  final approved = await showAppDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialog) => _AiConsentDialog(
      provider: provider,
      isNewProvider: isNewProvider,
    ),
  );
  if (approved != true) return false;
  await read(webCrossAiConsentProvider.notifier).grant(
    provider,
    fallbackLabel: fallbackRecipient,
  );
  return true;
}

class _AiConsentDialog extends StatelessWidget {
  const _AiConsentDialog({
    required this.provider,
    required this.isNewProvider,
  });

  final AiProviderIdentity provider;
  final bool isNewProvider;

  Widget _bodyText(String text, String highlight, TextStyle? style) {
    final index = text.indexOf(highlight);
    if (index < 0 || highlight.isEmpty) return Text(text, style: style);
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          if (index > 0) TextSpan(text: text.substring(0, index)),
          TextSpan(
            text: highlight,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (index + highlight.length < text.length) TextSpan(text: text.substring(index + highlight.length)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final recipient = provider.displayLabel(copy.webCrossAiConsentConfiguredProvider);
    final isVoice = provider.kind == AiDataUseKind.voice;
    final bodyText = switch ((isVoice, isNewProvider)) {
      (true, true) => copy.webCrossAiConsentVoiceSwitchBody(recipient),
      (true, false) => copy.webCrossAiConsentVoiceBody(recipient),
      (false, true) => copy.webCrossAiConsentChatSwitchBody(recipient),
      (false, false) => copy.webCrossAiConsentChatBody(recipient),
    };
    final noteText = isVoice ? copy.webCrossAiConsentVoiceNote : copy.webCrossAiConsentChatNote;
    final bodyStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurface,
      height: 1.45,
    );
    final noteStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.textTertiary,
      height: 1.4,
    );

    return AlertDialog(
      scrollable: true,
      title: Text(
        isNewProvider ? copy.webCrossAiConsentNewProviderTitle : copy.webCrossAiConsentDialogTitle,
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _bodyText(bodyText, recipient, bodyStyle),
          const SizedBox(height: 8),
          Text(noteText, style: noteStyle),
          const SizedBox(height: 8),
          Consumer(
            builder: (linkContext, ref, _) => Semantics(
              link: true,
              child: TextButton(
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => unawaited(
                  openWebCrossExternalLink(
                    linkContext,
                    ref,
                    WebCrossAppConfig.privacyPolicyUri(Localizations.localeOf(linkContext)),
                  ),
                ),
                child: Text(copy.webCrossAiConsentViewPrivacy),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('ai-consent-decline'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(copy.webCrossAiConsentDecline),
        ),
        FilledButton(
          key: const ValueKey('ai-consent-allow'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(copy.webCrossAiConsentAllow),
        ),
      ],
    );
  }
}
