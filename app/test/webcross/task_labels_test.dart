import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/webcross/ui/tasks/task_labels.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('task actions render in the current app language with raw-name fallback', () {
    final zh = lookupL10n(AppLocale.zhCN);
    final en = lookupL10n(AppLocale.en);
    expect(taskActionLabel(zh, 'Page.getState'), '读取页面状态');
    expect(taskActionLabel(en, 'page_get_state'), 'Read the page state');
    expect(taskActionLabel(en, 'DOM.getAXTree'), 'Analyze the page structure');
    expect(taskActionLabel(zh, 'Extension.customAction'), 'Extension.customAction');
  });
}
