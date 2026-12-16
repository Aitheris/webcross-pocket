import '../../../l10n/l10n.dart';

String accountError(L10n copy, String? code) => switch (code) {
  'deletion-unconfirmed' => copy.webCrossDeleteUnconfirmed,
  'config-invalid' => copy.webCrossConfigInvalid,
  'login-invalid' => copy.webCrossLoginInvalid,
  'pocket-phone-already-registered' => copy.webCrossPhoneAlreadyRegistered,
  'login-required' || 'session-invalid' => copy.webCrossSessionExpired,
  'rate-limited' => copy.webCrossRateLimited,
  'pocket-disabled' => copy.webCrossPocketDisabled,
  'lan-not-discovered' => copy.webCrossLanNotDiscovered,
  'lan-identity-required' => copy.webCrossLanIdentityRequired,
  'lan-unavailable' => copy.webCrossLanUnavailable,
  'claim-uncertain' => copy.webCrossPairUncertain,
  'permission-denied' => copy.webCrossVerifyFailed,
  'not-found' => copy.webCrossPairUnavailable,
  _ => copy.webCrossRequestFailed,
};
