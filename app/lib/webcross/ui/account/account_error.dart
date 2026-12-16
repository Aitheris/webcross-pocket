import '../../../l10n/l10n.dart';

String accountError(L10n copy, String? code) => switch (code) {
  'deletion-unconfirmed' => copy.webCrossDeleteUnconfirmed,
  'device-limit' => copy.webCrossPhoneAlreadyRegistered,
  'replaced' => copy.webCrossTaken,
  'userDisconnected' => copy.webCrossDisconnected,
  'config-invalid' => copy.webCrossConfigInvalid,
  'login-invalid' => copy.webCrossLoginInvalid,
  'login-required' || 'session-invalid' => copy.webCrossSessionExpired,
  'rate-limited' => copy.webCrossRateLimited,
  'pocket-disabled' => copy.webCrossPocketDisabled,
  'permission-denied' => copy.webCrossVerifyFailed,
  _ => copy.webCrossRequestFailed,
};
