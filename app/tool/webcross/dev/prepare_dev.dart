import 'dart:convert';
import 'dart:io';

Future<void> main() async {
  try {
    await prepareDevConfig();
  } on Exception catch (error) {
    stderr.writeln('生成 Pocket 开发配置失败。$error');
    exitCode = 1;
  }
}

Future<void> prepareDevConfig() async {
  final env = Platform.environment;
  final port = int.tryParse(env['WEBCROSS_DEV_ACCOUNT_PORT'] ?? '9310');
  if (port == null || port < 1 || port > 65535) {
    throw const FormatException('WEBCROSS_DEV_ACCOUNT_PORT 必须是有效端口。');
  }
  final host = await localAddress(env['WEBCROSS_DEV_LAN_IP']);
  final origin = Uri(scheme: 'http', host: host, port: port);
  await checkServer(origin);

  final configUri = Platform.script.resolve('../config/config_dev.json');
  final link = Link.fromUri(configUri);
  final file = await link.exists()
      ? File.fromUri(configUri.resolveUri(Uri.file(await link.target())))
      : File.fromUri(configUri);
  final source = await file.exists()
      ? file
      : File.fromUri(Platform.script.resolve('../config/config_dev.example.json'));
  final settings =
      jsonDecode(await source.readAsString()) as Map<String, dynamic>;
  settings['environment'] = 'dev';
  settings['WEBCROSS_ACCOUNT_URL'] = origin.origin;
  final temporary = File('${file.path}.$pid.tmp');
  await temporary.writeAsString(
    '${const JsonEncoder.withIndent('  ').convert(settings)}\n',
  );
  await temporary.rename(file.path);
  stdout.writeln('Pocket 开发服务地址为 ${origin.origin}');
}

Future<String> localAddress(String? preferred) async {
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  );
  final privateIpv4 = RegExp(
    r'^(?:10\.|192\.168\.|172\.(?:1[6-9]|2\d|3[01])\.)',
  );
  final candidates = [
    for (final interface in interfaces)
      for (final address in interface.addresses)
        if (privateIpv4.hasMatch(address.address))
          (interface.name, address.address),
  ];
  if (preferred != null && preferred.isNotEmpty) {
    for (final (_, address) in candidates) {
      if (address == preferred) return address;
    }
    throw const FormatException('WEBCROSS_DEV_LAN_IP 必须是本机网卡上的私有 IPv4 地址。');
  }
  if (candidates.isEmpty) {
    throw const FormatException('未找到本机局域网 IPv4 地址。');
  }
  if (Platform.isMacOS && candidates.length > 1) {
    final route = await Process.run('/sbin/route', ['-n', 'get', 'default']);
    final active = RegExp(
      r'^\s*interface:\s+(\S+)',
      multiLine: true,
    ).firstMatch(route.stdout as String)?.group(1);
    for (final (name, address) in candidates) {
      if (name == active) return address;
    }
  }
  return candidates.first.$2;
}

Future<void> checkServer(Uri origin) async {
  final client = HttpClient();
  try {
    await (() async {
      final request = await client.getUrl(
        origin.replace(path: '/api/v1/health'),
      );
      request.followRedirects = false;
      final response = await request.close();
      if (response.statusCode == HttpStatus.ok) {
        final body = await utf8.decoder.bind(response).join();
        if (jsonDecode(body) case {
          'status': 'ok',
          'contractVersion': String(),
        }) {
          return;
        }
      }
      throw const FormatException('账号服务健康检查响应异常。');
    })().timeout(const Duration(seconds: 3));
  } on Exception {
    throw HttpException('无法访问 ${origin.origin} 上的 abcp-server，请先启动服务并确认网卡和端口。');
  } finally {
    client.close(force: true);
  }
}
