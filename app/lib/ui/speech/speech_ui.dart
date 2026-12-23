// What the speech features say when something goes wrong, and the one way
// every 朗读 button starts reading.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../speech/call/voice_call.dart';
import '../../speech/deepseek_speech.dart';
import '../../speech/read_aloud.dart';
import '../../speech/speech_settings.dart';
import '../../webcross/state/ai_consent_state.dart' show resolveVoiceAiProvider;
import '../../webcross/ui/privacy/ai_consent_dialog.dart' show ensureWebCrossAiConsentForContainer;
import '../chat/secret_mask.dart';
import '../common/brief_notice.dart';

/// Why speech failed, in a sentence. [listening] for 语音输入 / 通话 (a
/// refused recording means it heard nothing), else 朗读.
String speechErrorText(L10n l10n, Object error, {bool listening = false}) => switch (error) {
  ReadAloudNotSetUp() => l10n.speechNotSetUp,
  CallSendFailed() => l10n.speechCallSendFailed,
  CallNotHeard() => l10n.speechNotHeard,
  DeepSeekSpeechError(:final failure) => switch (failure) {
    // Pocket cannot resolve a speech failure by signing in to DeepSeek.
    /*
    DeepSeekSpeechFailure.noCredential => l10n.speechNoCredential,
    DeepSeekSpeechFailure.accountUnusable => l10n.speechAccountUnusable,
    DeepSeekSpeechFailure.signIn => l10n.speechSignIn,
    */
    DeepSeekSpeechFailure.noCredential ||
    DeepSeekSpeechFailure.accountUnusable ||
    DeepSeekSpeechFailure.signIn => l10n.webCrossSpeechUnavailable,
    DeepSeekSpeechFailure.unauthorized => l10n.speechUnauthorized,
    DeepSeekSpeechFailure.insufficientBalance => l10n.speechBalance,
    DeepSeekSpeechFailure.rateLimited => l10n.speechRateLimited,
    DeepSeekSpeechFailure.rejected => listening ? l10n.speechNotHeard : l10n.speechNothingToRead,
    DeepSeekSpeechFailure.tooLarge => l10n.speechTooLong,
    DeepSeekSpeechFailure.busy => l10n.speechBusy,
    DeepSeekSpeechFailure.network => l10n.speechNetwork,
    DeepSeekSpeechFailure.protocol => listening ? l10n.speechListenFailed : l10n.speechReadFailed,
    DeepSeekSpeechFailure.insecure => l10n.speechInsecure,
  },
  _ => listening ? l10n.speechListenFailed : l10n.speechReadFailed,
};

/// Reads the reply [id] ([markdown]) aloud, or stops it; failures as a brief notice.
void readAloudReply(BuildContext context, String id, String markdown, {bool pausable = false, Object? automaticOwner}) {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final container = ProviderScope.containerOf(context, listen: false);
  unawaited(() async {
    if (container.read(readAloudProvider).id != id) {
      final settings = await container.read(speechVoiceSettingsProvider.notifier).ready();
      final voiceProvider = resolveVoiceAiProvider(settings);
      if (voiceProvider != null) {
        if (!context.mounted) return;
        final approved = await ensureWebCrossAiConsentForContainer(
          context,
          container,
          provider: voiceProvider,
        );
        if (!approved) return;
      }
    }
    await container
        .read(readAloudProvider.notifier)
        .toggle(
          id,
          // Keys and tokens in a reply are neither sent to a voice nor spoken.
          maskSecrets(markdown, mark: ''),
          pausable: pausable,
          automaticOwner: automaticOwner,
          onError: (error) => messenger?.showBriefNotice(speechErrorText(l10n, error)),
        );
  }());
}
