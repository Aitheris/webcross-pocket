import '../../update/release.dart';
import '../../update/version.dart';
import '../config/app_config.dart';

ReleaseInfo parsePocketRelease(Object? json, String platform, WebCrossDistribution region) {
  if (json
      case {
        'region': String area,
        'platform': String target,
        'version': String name,
        'title': String title,
        'notes': String notes,
        'publishedAt': String date,
      }
      when area == region.name && target == platform && title.trim().isNotEmpty && notes.trim().isNotEmpty) {
    final version = AppVersion.tryParse(name);
    if (version == null || version.name != name || version.isPreRelease || version.build != null) {
      throw const FormatException('Invalid release version');
    }
    final published = DateTime.parse(date);
    if ((platform, json) case ('ios', {'appStoreUrl': String link})) {
      final page = Uri.parse(link);
      if (page.scheme != 'https' ||
          page.host != 'apps.apple.com' ||
          page.userInfo.isNotEmpty ||
          page.hasPort ||
          !RegExp(r'^/app/id[1-9]\d*$').hasMatch(page.path)) {
        throw const FormatException('Invalid App Store URL');
      }
      return ReleaseInfo(
        version: version,
        tag: name,
        apks: const {},
        pageUrl: page,
        title: title,
        notes: notes,
        publishedAt: published,
      );
    }
    if ((platform, json) case (
      'android',
      {
        'apk': {
          'name': String file,
          'abi': 'arm64',
          'versionCode': int build,
          'size': int size,
          'sha256': String digest,
          'sources': List<Object?> sources,
        },
      },
    )) {
      if (build <= 0 ||
          size <= 0 ||
          file != 'webcross-pocket-$name-$area.apk' ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) {
        throw const FormatException('Invalid APK');
      }
      final remaining = region == WebCrossDistribution.cn ? {'cos', 'r2'} : {'r2'};
      final urls = [for (final source in sources) _downloadUrl(source, remaining)];
      if (remaining.isNotEmpty) throw const FormatException('Missing APK source');
      return ReleaseInfo(
        version: version.withBuild(build),
        tag: name,
        title: title,
        notes: notes,
        publishedAt: published,
        apks: {
          ApkFlavor.arm64: ReleaseAsset(
            name: file,
            url: urls.first,
            alternatives: urls.skip(1).toList(),
            size: size,
            sha256: digest,
          ),
        },
      );
    }
  }
  throw const FormatException('Invalid Pocket release');
}

Uri _downloadUrl(Object? source, Set<String> remaining) {
  if (source case {'provider': String id, 'url': String value} when remaining.remove(id)) {
    final url = Uri.parse(value);
    if (url.scheme == 'https' && url.host.isNotEmpty && url.userInfo.isEmpty) return url;
  }
  throw const FormatException('Invalid APK source');
}
