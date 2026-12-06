import '../../../l10n/l10n.dart';

String accountError(L10n copy, String? code) => switch (code) {
  'config-invalid' => copy.webCrossConfigInvalid,
  'login-invalid' => copy.webCrossLoginInvalid,
  'pocket-phone-already-registered' => copy.webCrossPhoneAlreadyRegistered,
  'login-required' || 'session-invalid' => copy.webCrossSessionExpired,
  'rate-limited' => copy.webCrossRateLimited,
  'not-found' => copy.webCrossPairUnavailable,
  _ => copy.webCrossRequestFailed,
};
