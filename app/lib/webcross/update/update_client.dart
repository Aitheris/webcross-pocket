import 'dart:convert';

import '../../l10n/l10n.dart';
import '../config/client_headers.dart';
import '../../state/update_state.dart';
import '../../update/checker.dart';
import '../../update/update_config.dart';
import '../../update/update_http.dart';
import '../config/app_config.dart';
import 'update_release.dart';

class PocketUpdateClient implements ManagedUpdates {
  const PocketUpdateClient(this.config, this.platform);
  final WebCrossAppConfig? config;
  final String platform;

  @override
  String get productName => 'WebCross Pocket';

  @override
  bool get storeOnly => platform == 'ios';

  Map<String, String> get _headers => {
    ...pocketClientHeaders,
    'X-WebCross-Platform': platform,
    'Accept-Language': AppLocale.current.toLanguageTag(),
    'accept': 'application/json',
    'cache-control': 'no-cache',
  };

  @override
  Future<List<Uri>> downloadSources(UpdateHttp http, Uri endpoint) async {
    final response = await http.get(endpoint, headers: _headers);
    if (response.status != 200) {
      await response.discard();
      if (response.status == 409 || response.status == 404) return const [];
      throw const FormatException('Download authorization unavailable');
    }
    return parseDownloadSources(jsonDecode(await response.text()));
  }

  @override
  Future<CheckResult> check(UpdateHttp http) async {
    final region = config;
    if (region == null || (platform != 'android' && platform != 'ios')) {
      return const CheckFailed(CheckFailure.badResponse);
    }
    final url = region.accountOrigin.resolve('/api/v1/releases/latest');
    final endpoint = UpdateEndpoint(id: 'pocket', kind: EndpointKind.manifest, url: url, mirrorId: null);
    final String body;
    try {
      final response = await http.get(url, headers: _headers);
      if (response.status != 200) {
        await response.discard();
        if (response.status == 204) return const CheckEmpty();
        return const CheckFailed(CheckFailure.network);
      }
      body = await response.text();
    } on Exception {
      return const CheckFailed(CheckFailure.network);
    }
    try {
      return CheckFound(parsePocketRelease(jsonDecode(body), platform, region), endpoint);
    } on FormatException {
      return const CheckFailed(CheckFailure.badResponse);
    }
  }
}
