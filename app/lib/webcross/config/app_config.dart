import 'dart:io' show InternetAddress;

enum WebCrossEnvironment { dev, prod }

final class WebCrossConfigException extends FormatException {
  const WebCrossConfigException(super.message);
}

final class WebCrossAppConfig {
  const WebCrossAppConfig._(this.environment, this.accountOrigin);

  static const productionAccountUrl = 'https://webcrossai.cn';
  static const repositoryUrl = 'https://github.com/Aitheris/webcross-pocket';

  factory WebCrossAppConfig.fromEnvironment() => WebCrossAppConfig.parse(
    environment: const String.fromEnvironment('environment', defaultValue: 'prod'),
    accountUrl: const bool.hasEnvironment('WEBCROSS_ACCOUNT_URL')
        ? const String.fromEnvironment('WEBCROSS_ACCOUNT_URL')
        : null,
    debug: !const bool.fromEnvironment('dart.vm.product') && !const bool.fromEnvironment('dart.vm.profile'),
  );

  factory WebCrossAppConfig.parse({required String environment, String? accountUrl, required bool debug}) {
    final parsedEnvironment = switch (environment) {
      'dev' => WebCrossEnvironment.dev,
      'prod' => WebCrossEnvironment.prod,
      _ => throw const WebCrossConfigException('environment must be dev or prod'),
    };
    final url = accountUrl ?? (parsedEnvironment == WebCrossEnvironment.prod ? productionAccountUrl : '');
    final origin = Uri.tryParse(url);
    if (origin == null ||
        !origin.hasAuthority ||
        origin.host.isEmpty ||
        origin.authority.contains('@') ||
        origin.hasQuery ||
        origin.hasFragment ||
        (origin.path.isNotEmpty && origin.path != '/')) {
      throw const WebCrossConfigException('WEBCROSS_ACCOUNT_URL must be an origin');
    }
    final localHttp =
        debug && parsedEnvironment == WebCrossEnvironment.dev && origin.scheme == 'http' && _isLocalHost(origin.host);
    if (origin.scheme != 'https' && !localHttp) {
      throw const WebCrossConfigException('WEBCROSS_ACCOUNT_URL must use HTTPS outside local development');
    }
    return WebCrossAppConfig._(parsedEnvironment, Uri.parse(origin.origin));
  }

  final WebCrossEnvironment environment;
  final Uri accountOrigin;
}

bool _isLocalHost(String host) {
  if (host == 'localhost' || host == '127.0.0.1') return true;
  final octets = InternetAddress.tryParse(host)?.rawAddress;
  if (octets == null || octets.length != 4) return false;
  return octets[0] == 10 ||
      (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31) ||
      (octets[0] == 192 && octets[1] == 168);
}
