import '../../update/release.dart';
import '../../update/version.dart';
import '../config/app_config.dart';

ReleaseInfo parsePocketRelease(Object? json, String platform, WebCrossAppConfig config) {
  if (json case {'version': String name, 'title': String title, 'notes': String notes, 'publishedAt': String date}
      when title.trim().isNotEmpty && notes.trim().isNotEmpty) {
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
    if ((platform, json) case ('android', {'versionCode': int build, 'size': int size, 'sha256': String digest})) {
      if (build <= 0 || size <= 0 || !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) {
        throw const FormatException('Invalid APK');
      }
      return ReleaseInfo(
        version: version.withBuild(build),
        tag: name,
        title: title,
        notes: notes,
        publishedAt: published,
        apks: {
          ApkFlavor.arm64: ReleaseAsset(
            name: 'webcross-pocket-$name-${config.distribution.name}.apk',
            url: config.accountOrigin.resolve('/api/v1/assets/android/$name/installer'),
            size: size,
            sha256: digest,
          ),
        },
      );
    }
  }
  throw const FormatException('Invalid Pocket release');
}

List<Uri> parseDownloadSources(Object? json) {
  if (json case {'sources': List<Object?> sources} when sources.isNotEmpty) {
    final urls = <Uri>[];
    for (final source in sources) {
      if (source case {'url': String value}) {
        final url = Uri.parse(value);
        if (url.scheme == 'https' && url.host.isNotEmpty && url.userInfo.isEmpty && !urls.contains(url)) {
          urls.add(url);
          continue;
        }
      }
      throw const FormatException('Invalid APK source');
    }
    return urls;
  }
  throw const FormatException('Missing APK source');
}
