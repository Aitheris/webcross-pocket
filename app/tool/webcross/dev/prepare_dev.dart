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
  final configUri = Platform.script.resolve('../config/config_dev.json');
  final link = Link.fromUri(configUri);
  final file = await link.exists()
      ? File.fromUri(configUri.resolveUri(Uri.file(await link.target())))
      : File.fromUri(configUri);
  final defaults = jsonDecode(
    await File.fromUri(Platform.script.resolve('../config/config_dev.example.json')).readAsString(),
  ) as Map<String, dynamic>;
  final settings = await file.exists() ? jsonDecode(await file.readAsString()) as Map<String, dynamic> : defaults;
  settings['environment'] = defaults['environment'];
  final accountUrl = defaults['WEBCROSS_ACCOUNT_URL'] as String;
  settings['WEBCROSS_ACCOUNT_URL'] = accountUrl;
  final temporary = File('${file.path}.$pid.tmp');
  await temporary.writeAsString('${const JsonEncoder.withIndent('  ').convert(settings)}\n');
  await temporary.rename(file.path);
  stdout.writeln('Pocket 开发服务地址为 $accountUrl');
}
