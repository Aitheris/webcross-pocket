import 'dart:io';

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

  test('all WebCross actions have localized task labels', () {
    final actions = <String>{
      'bookmark_folder',
      'bookmark_list',
      'bookmark_remove',
      'bookmark_rename',
      'bookmark_upsert',
      'dom_get_ax_tree',
      'dom_get_details',
      'dom_get_img',
      'dom_inspect_select',
      'download_control',
      'download_list',
      'download_remove',
      'download_start',
      'file_handle_chooser',
      'file_list_presets',
      'file_write',
      'fleet_close',
      'fleet_create',
      'fleet_list',
      'fleet_set_fpp_policy',
      'fleet_set_proxy',
      'fleet_status',
      'history_list',
      'history_remove',
      'hitl_request_pause',
      'hitl_resolve_pause',
      'input_click',
      'input_drag',
      'input_move',
      'input_press',
      'input_scroll',
      'input_select',
      'input_type',
      'memory_delete',
      'memory_get',
      'memory_list',
      'memory_save',
      'network_clear_cache',
      'network_get_cookies',
      'network_read_api',
      'network_read_body',
      'network_set_cookies',
      'network_set_interception',
      'page_click',
      'page_close',
      'page_configure',
      'page_create',
      'page_get_state',
      'page_go',
      'page_handle_dialog',
      'page_list',
      'page_navigate',
      'page_reload',
      'page_screenshot',
      'page_switch_to',
      'runtime_evaluate',
      'system_describe_action',
      'system_describe_event',
      'system_get_capabilities',
      'system_list_events',
      'system_register',
      'workflow_cancel',
      'workflow_execute',
      'workflow_get_guide',
      'workflow_list',
      'workflow_pause',
      'workflow_remove',
      'workflow_resume',
      'workflow_status',
      'workflow_upsert',
    };
    final domains = Directory('../../abcp-platform/packages/actions/src/domains');
    if (domains.existsSync()) {
      for (final file in domains.listSync(recursive: true).whereType<File>()) {
        final parts = file.uri.pathSegments;
        if (parts.last != 'def.ts') continue;
        actions.add(parts.sublist(parts.length - 3, parts.length - 1).join('.'));
      }
    }

    for (final locale in [AppLocale.zhCN, AppLocale.en]) {
      final copy = lookupL10n(locale);
      for (final action in actions) {
        final label = taskActionLabel(copy, action);
        expect(label.trim(), isNotEmpty, reason: '$locale $action');
        expect(label, isNot(action), reason: '$locale $action');
      }
    }
    expect(taskActionLabel(lookupL10n(AppLocale.zhCN), 'Memory.list'), '查看记忆列表');
  });
}
