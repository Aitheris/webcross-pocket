// Run in the prepared Pocket project, where URL and document types are injected.
import 'dart:convert';

import 'package:dsh_app/links/link_router.dart';
import 'package:dsh_app/share_code/conversation_share.dart';
import 'package:dsh_app/share_code/share_codec.dart';
import 'package:dsh_app/share_code/share_link.dart';
import 'package:dsh_app/share_code/share_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('新分享链接和文件使用独立标识，旧文件仍能读取', () {
    expect(appLinkScheme, 'webcross');
    expect(shareFileExtension, 'webcross');
    expect(shareFileMime, 'application/vnd.webcross+json');
    final profile = encodeShareFile(const ProfileShare(name: '配置'));
    expect(jsonDecode(profile), contains('webcross'));
    final code = readShareEnvelope(profile).code;
    final link = ShareLink.inline(ShareKind.profile, code).appLink;
    expect(link.scheme, 'webcross');
    expect(ShareLink.parse(link)?.code, code);
    expect(ShareLink.parse(link.replace(scheme: 'dshgo')), isNull);
    for (final file in [profile, profile.replaceFirst('"webcross"', '"dshgo"')]) {
      expect((decodeShareFile(file) as ProfileShare).name, '配置');
    }
  });

  test('对话文件按新版格式导出且支持旧版导入', () {
    final share = ConversationShare(
      title: '对话',
      start: DateTime.utc(2026),
      entries: const [UserEntry(t: 0, text: '测试')],
    );
    final file = encodeConversationFile(share, []);
    expect(jsonDecode(file), contains('webcross'));
    for (final text in [file, file.replaceFirst('"webcross"', '"dshgo"')]) {
      expect(decodeConversationFile(text).share.title, '对话');
    }
  });
}
