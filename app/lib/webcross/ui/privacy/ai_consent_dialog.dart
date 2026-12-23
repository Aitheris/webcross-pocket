import 'dart:async';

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

Future<bool> _ensureConsent(
  BuildContext context,
  ProviderReader read, {
  required AiProviderIdentity provider,
}) async {
  if (!read(aiDataConsentRequiredProvider)) return true;
  final state = await read(webCrossAiConsentProvider.notifier).ensureLoaded();
  if (!state.needsConsent(provider)) return true;
  if (!context.mounted) return false;
  final isNewProvider = state.consented && provider.isConcrete;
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

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final recipient = provider.displayLabel(copy.webCrossAiConsentConfiguredProvider);
    final dataText = provider.kind == AiDataUseKind.voice
        ? copy.webCrossAiConsentVoiceData
        : copy.webCrossAiConsentChatData;
    final labelStyle = theme.textTheme.labelMedium?.copyWith(
      color: colors.textTertiary,
      fontWeight: FontWeight.w600,
    );
    final bodyStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurface,
      height: 1.45,
    );

    return AlertDialog(
      scrollable: true,
      title: Text(
        isNewProvider ? copy.webCrossAiConsentNewProviderTitle : copy.webCrossAiConsentTitle,
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isNewProvider) ...[
            Text(copy.webCrossAiConsentNewProviderLead(recipient), style: bodyStyle),
            const SizedBox(height: 12),
          ],
          Text(copy.webCrossAiConsentRecipientLabel, style: labelStyle),
          const SizedBox(height: 2),
          Text(recipient, style: bodyStyle?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          Text(copy.webCrossAiConsentDataLabel, style: labelStyle),
          const SizedBox(height: 2),
          Text(dataText, style: bodyStyle),
          const SizedBox(height: 12),
          Text(copy.webCrossAiConsentPurposeLabel, style: labelStyle),
          const SizedBox(height: 2),
          Text(copy.webCrossAiConsentPurpose, style: bodyStyle),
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
                child: Text(copy.webCrossPrivacyPolicy),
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
