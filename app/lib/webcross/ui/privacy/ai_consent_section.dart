import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../ui/settings/settings_widgets.dart';
import '../../state/ai_consent_state.dart';
import 'ai_consent_dialog.dart';

class WebCrossAiConsentSection extends ConsumerWidget {
  const WebCrossAiConsentSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(aiDataConsentRequiredProvider)) return const SizedBox.shrink();
    final copy = context.l10n;
    final consent = ref.watch(webCrossAiConsentProvider);
    final separator = Localizations.localeOf(context).languageCode == 'zh' ? '、' : ', ';
    final subtitle = !consent.consented
        ? copy.webCrossAiConsentStatusOff
        : consent.approvedProviders.isEmpty
        ? copy.webCrossAiConsentStatusOnGeneric
        : copy.webCrossAiConsentStatusOnProviders(consent.approvedProviders.values.join(separator));
    return SettingsSection(
      title: copy.webCrossAiConsentTitle,
      footer: Text(copy.webCrossAiConsentSettingsFooter),
      children: [
        SettingsSwitchTile(
          key: const ValueKey('webcross-ai-consent-switch'),
          spot: Spots.aiDataSharing,
          subtitle: subtitle,
          value: consent.consented,
          onChanged: (enabled) {
            if (!enabled) {
              unawaited(ref.read(webCrossAiConsentProvider.notifier).revokeAll());
              return;
            }
            unawaited(
              ensureWebCrossAiConsent(
                context,
                ref,
                provider: resolveActiveChatAiProvider(ref.read),
              ),
            );
          },
        ),
      ],
    );
  }
}
