import 'package:dsh_app/webcross/config/app_config.dart';
import 'package:dsh_app/webcross/state/account_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('uses the production origin by default', () {
    final config = WebCrossAppConfig.parse(environment: 'prod', debug: true);
    expect(config.accountOrigin, Uri.parse('https://webcrossai.cn'));
  });

  test('uses a local development server only in debug', () {
    const url = 'http://192.168.10.9:9310/';
    final config = WebCrossAppConfig.parse(environment: 'dev', accountUrl: url, debug: true);
    expect(config.accountOrigin, Uri.parse('http://192.168.10.9:9310'));
    expect(() => WebCrossAppConfig.parse(environment: 'dev', accountUrl: url, debug: false), throwsFormatException);
    expect(() => WebCrossAppConfig.parse(environment: 'prod', accountUrl: url, debug: true), throwsFormatException);
  });

  test('rejects a missing or invalid development origin', () {
    for (final url in [null, '', 'http://example.com', 'https://example.com/api/v1', 'https://u@example.com']) {
      expect(() => WebCrossAppConfig.parse(environment: 'dev', accountUrl: url, debug: true), throwsFormatException);
    }
  });

  test('reports configuration errors through the account state', () async {
    final container = ProviderContainer(
      overrides: [
        webCrossAccountRepositoryProvider.overrideWith((_) {
          WebCrossAppConfig.parse(environment: 'dev', debug: true);
          throw StateError('Missing development configuration was accepted');
        }),
      ],
    );
    addTearDown(container.dispose);
    await container.read(webCrossAccountProvider.notifier).initialize();
    expect(container.read(webCrossAccountProvider).error, 'config-invalid');
  });
}
