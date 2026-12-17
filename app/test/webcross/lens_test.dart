import 'dart:convert';
import 'dart:io';

import 'package:dsh_app/ui/chat/dsh_ui/dsh_ui_chart.dart';
import 'package:dsh_app/ui/chat/dsh_ui/dsh_ui_model.dart';
import 'package:dsh_app/ui/chat/dsh_ui/dsh_ui_rolling.dart';
import 'package:dsh_app/webcross/ui/lens/lens_chart.dart';
import 'package:dsh_app/ui/chat/dsh_ui/dsh_ui_widgets.dart';
import 'package:dsh_app/ui/theme/app_icons.dart';
import 'package:dsh_app/ui/theme/app_theme.dart';
import 'package:dsh_app/ui/theme/glass.dart';
import 'package:dsh_app/webcross/lens/lens_log.dart';
import 'package:dsh_app/webcross/ui/lens/lens_reply.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dsh_app/ui/chat/render/markdown_image.dart';

import '../media/support.dart' show FakeMediaReader, drawPicture;

Map<String, dynamic> snapshot() => jsonDecode(File('test/webcross/lens_orders.json').readAsStringSync());

SessionLogEvent record(int seq, String type, Map<String, dynamic> data) =>
    SessionLogEvent.fromJson({'seq': seq, 'time': 1, 'type': 'plugin:dsh-lens/$type', 'data': data});

Map<String, dynamic> allComponentsSnapshot() => {
  'version': '1.0',
  'createSurface': {
    'surfaceId': 'kitchen_sink',
    'catalogId': 'https://a2ui.org/specification/v1_0/catalogs/basic/catalog.json',
    'components': [
      {'id': 'root', 'component': 'Card', 'child': 'root_col'},
      {
        'id': 'root_col',
        'component': 'Column',
        'children': [
          'header',
          'badge_row',
          'styled_muted',
          'div',
          'nested_card',
          'text_input',
          'agree',
          'chips',
          'radio_list',
          'slider_field',
          'date_field',
          'tabs_field',
          'actions_row',
        ],
      },
      {
        'id': 'header',
        'component': 'CardHeader',
        '@catalogId': 'https://github.com/pye52/dsh-lens/catalogs/data/v1',
        'title': '报名表单',
        'subtitle': '仅收集必要信息。',
      },
      {
        'id': 'badge_row',
        'component': 'Row',
        'children': ['badge_ok', 'icon_check'],
      },
      {
        'id': 'badge_ok',
        'component': 'Badge',
        '@catalogId': 'https://github.com/pye52/dsh-lens/catalogs/data/v1',
        'label': '已校验',
        'tone': 'success',
      },
      {'id': 'icon_check', 'component': 'Icon', 'name': 'check'},
      {
        'id': 'styled_muted',
        'component': 'StyledText',
        '@catalogId': 'https://github.com/pye52/dsh-lens/catalogs/data/v1',
        'text': '辅助说明文本',
        'variant': 'muted',
      },
      {'id': 'div', 'component': 'Divider'},
      {'id': 'nested_card', 'component': 'Card', 'child': 'nested_text'},
      {'id': 'nested_text', 'component': 'Text', 'text': '嵌套卡片内容', 'variant': 'body'},
      {
        'id': 'text_input',
        'component': 'TextField',
        'label': '邮箱',
        'placeholder': 'name@example.com',
        'value': {'@path': '/email'},
      },
      {
        'id': 'agree',
        'component': 'CheckBox',
        'label': '同意协议',
        'value': {'@path': '/agree'},
      },
      {
        'id': 'chips',
        'component': 'ChoicePicker',
        'label': '标签',
        'displayStyle': 'chips',
        'variant': 'multipleSelection',
        'value': {'@path': '/tags'},
        'options': [
          {'value': 'a', 'label': '前端'},
          {'value': 'b', 'label': '设计'},
        ],
      },
      {
        'id': 'radio_list',
        'component': 'ChoicePicker',
        'label': '场次',
        'value': {'@path': '/slot'},
        'options': [
          {'value': 'am', 'label': '上午场'},
          {'value': 'pm', 'label': '下午场'},
        ],
      },
      {
        'id': 'slider_field',
        'component': 'Slider',
        'label': '人数',
        'min': 1,
        'max': 10,
        'value': {'@path': '/count'},
      },
      {
        'id': 'date_field',
        'component': 'DateTimeInput',
        'label': '日期',
        'enableDate': true,
        'value': {'@path': '/date'},
      },
      {
        'id': 'tabs_field',
        'component': 'Tabs',
        'tabs': [
          {'title': '概览', 'child': 'tab_one'},
          {'title': '明细', 'child': 'tab_two'},
        ],
      },
      {'id': 'tab_one', 'component': 'Text', 'text': '概览内容'},
      {'id': 'tab_two', 'component': 'Text', 'text': '明细内容'},
      {
        'id': 'actions_row',
        'component': 'Row',
        'children': ['btn_secondary', 'btn_primary'],
      },
      {'id': 'btn_secondary_label', 'component': 'Text', 'text': '重置'},
      {
        'id': 'btn_secondary',
        'component': 'Button',
        'child': 'btn_secondary_label',
        'action': {
          'event': {'name': 'reset', 'context': {}},
        },
      },
      {'id': 'btn_primary_label', 'component': 'Text', 'text': '提交报名'},
      {
        'id': 'btn_primary',
        'component': 'Button',
        'child': 'btn_primary_label',
        'variant': 'primary',
        'action': {
          'event': {
            'name': 'submit',
            'context': {
              'email': {'@path': '/email'},
              'slot': {'@path': '/slot'},
            },
          },
        },
      },
    ],
    'dataModel': {
      'email': '',
      'agree': false,
      'tags': ['a'],
      'slot': ['am'],
      'count': 2,
      'date': '2026-12-17',
    },
  },
};

void main() {
  test('回复只移除前缀或代码围栏外独占一行的标记', () {
    expect(lensReplyText('<!--ui:table-->正文'), '正文');
    expect(lensReplyText('说明\n\n<!--ui:table-->\n正文'), '说明\n\n正文');
    expect(lensReplyText('说明\n<!--ui:table-->正文'), '说明\n<!--ui:table-->正文');
    for (final fence in ['```', '~~~']) {
      final opening = fence + fence[0];
      final sample = '$opening md\r\n$fence\r\n<!--ui:form-->\r\n';
      expect(lensReplyText(sample), sample);
      final intro = '$sample$opening\r\n';
      expect(lensReplyText('$intro  <!--UI:chart-->  \r\n正文'), '${intro}正文');
    }
  });

  testWidgets('历史画廊从分批事件恢复并通过聊天图片读取器加载远端截图', (tester) async {
    const path = '/Users/test/Application Support/weather.png';
    final log = LensLog.read([
      record(158, 'surface', {
        'surfaceId': 'weather',
        'final': false,
        'messages': [
          {
            'createSurface': {
              'surfaceId': 'weather',
              'components': [
                {
                  'id': 'root',
                  'component': 'ImageGallery',
                  'props': {
                    'items': [
                      {'path': path, 'title': '天气预报', 'description': '七天预报'},
                      {'path': './rain.png', 'title': '降雨概率'},
                    ],
                  },
                },
              ],
            },
          },
        ],
      }),
      record(160, 'surface', {
        'surfaceId': 'weather',
        'targetMessageSeq': 150,
        'final': true,
        'messages': [],
        'snapshot': {
          'version': '1.0',
          'createSurface': {
            'surfaceId': 'weather',
            'catalogId': 'https://a2ui.org/specification/v1_0/catalogs/basic/catalog.json',
            'components': [
              {'id': 'root', 'component': 'Text', 'text': '天气预报 · $path'},
            ],
            'dataModel': <String, dynamic>{},
          },
        },
      }),
    ]);
    final bytes = (await tester.runAsync(() => drawPicture(160, 90)))!;
    final reader = FakeMediaReader({'weather.png': bytes, 'rain.png': bytes});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [workspaceImageReaderProvider.overrideWithValue(CachedImageReader(reader))],
        child: MaterialApp(
          theme: buildLightTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: MarkdownImageScope(
                sessionId: 'test',
                baseDir: '/work',
                child: LensSurface(card: log.cards[150]!, send: (_) async => true, original: const Text('原文')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(MarkdownImage), findsNWidgets(2));
    expect(find.text('天气预报'), findsOneWidget);
    expect(find.textContaining('/Users/'), findsNothing);
    expect(reader.reads, [path, '/work/rain.png']);
  });

  test('updates stay attached to the original assistant message', () {
    final events = [
      record(3, 'display-override', {'targetMessageSeq': 2, 'mode': 'collapse', 'leadText': '摘要'}),
      record(4, 'surface', {'targetMessageSeq': 2, 'surfaceId': 'orders', 'final': true, 'snapshot': snapshot()}),
      record(7, 'surface', {'targetMessageSeq': 6, 'surfaceId': 'orders', 'final': false}),
      record(8, 'surface', {'targetMessageSeq': 6, 'surfaceId': 'orders', 'final': true, 'snapshot': snapshot()}),
      record(9, 'surface', {'surfaceId': 'orders', 'final': true, 'snapshot': snapshot()}),
    ];
    final log = LensLog.read(events);
    expect(log.cards.keys, [2]);
    expect(log.cards[2]!.seq, 9);
    expect(log.cards[2]!.lead, '摘要');
    log.addAll([
      record(10, 'surface', {
        'surfaceId': 'orders',
        'final': false,
        'messages': [
          {
            'deleteSurface': {'surfaceId': 'orders'},
          },
        ],
      }),
      record(11, 'surface', {'surfaceId': 'orders', 'final': true, 'messages': []}),
    ]);
    expect(log.cards, isEmpty);
  });

  testWidgets('窄屏指标自动分列，滑动折线图可查看最后一个数据点', (tester) async {
    final card = snapshot();
    final nodes = card['createSurface']['components'] as List;
    final stat = nodes.firstWhere((node) => node['id'] == 'stat') as Map;
    final chart = nodes.firstWhere((node) => node['id'] == 'chart') as Map;
    chart['kind'] = 'line';
    chart['data'] = [
      for (var i = 1; i <= 30; i++) {'label': '12-$i', 'value': i},
    ];
    nodes.addAll([
      for (var i = 0; i < 4; i++) <String, dynamic>{...stat, 'label': '降雨天数$i', 'id': 's$i'},
      {
        'id': 'stats',
        'component': 'Row',
        'children': ['s0', 's1', 's2', 's3'],
      },
    ]);
    nodes.firstWhere((node) => node['id'] == 'root_body')['children'] = ['stats', 'chart'];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(
                children: [
                  LensSurface(
                    card: LensCard('orders', 4, card, true, '摘要'),
                    send: (_) async => true,
                    original: const Text('原文'),
                  ),
                  const SizedBox(height: 700),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final first = tester.getTopLeft(find.text('降雨天数0'));
    expect(tester.getTopLeft(find.text('降雨天数1')).dy, first.dy);
    expect(tester.getTopLeft(find.text('降雨天数2')).dy, greaterThan(first.dy));
    final chartView = find.byType(DshUiChartView);
    final scroll = tester.widget<DshUiChartView>(chartView).pinned!;
    expect(scroll.position.maxScrollExtent, greaterThan(0));
    final center = tester.getCenter(find.byType(LensChart));
    await tester.dragFrom(center, const Offset(-650, 0));
    await tester.pumpAndSettle();
    expect(scroll.offset, closeTo(scroll.position.maxScrollExtent, 0.1));
    await tester.tapAt(tester.getRect(chartView).centerRight - const Offset(12, 0));
    await tester.pumpAndSettle();
    expect(find.text('12-30'), findsOneWidget);
    await tester.dragFrom(center, const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.byType(LensChart)).dy, lessThan(center.dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏可以滑动到最后一个标签和表格末列', (tester) async {
    final card = snapshot();
    final nodes = card['createSurface']['components'] as List;
    final table = nodes.firstWhere((node) => node['id'] == 'table') as Map;
    table['columns'] = [
      for (var i = 1; i <= 8; i++) {'key': 'c$i', 'label': '天气指标$i'},
    ];
    table['rows'] = [
      {for (var i = 1; i <= 8; i++) 'c$i': '第$i列记录'},
    ];
    nodes.addAll([
      for (var i = 1; i <= 5; i++) {'id': 'tab$i', 'component': 'Text', 'text': '内容$i'},
      {
        'id': 'tabs',
        'component': 'Tabs',
        'tabs': [
          for (var i = 1; i <= 5; i++) {'title': '天气概览$i', 'child': 'tab$i'},
          {'title': '每日明细', 'child': 'table'},
        ],
      },
    ]);
    nodes.firstWhere((node) => node['id'] == 'root_body')['children'] = ['tabs'];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: SingleChildScrollView(
              child: LensSurface(
                card: LensCard('orders', 4, card, true, '摘要'),
                send: (_) async => true,
                original: const Text('原文'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(TabBar), const Offset(-560, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('每日明细'));
    await tester.pumpAndSettle();
    expect(find.text('第8列记录').hitTestable(), findsNothing);
    await tester.drag(find.text('第1列记录'), const Offset(-780, 0));
    await tester.pumpAndSettle();
    expect(find.text('第8列记录').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders a Lens runtime snapshot, validates inputs and submits once', (tester) async {
    final sent = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: LensSurface(
              card: LensCard('orders', 4, snapshot(), true, '摘要'),
              send: (text) async {
                sent.add(text);
                return true;
              },
              original: const Text('原文'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('原文'), findsNothing);
    expect(find.text('订单'), findsOneWidget);
    expect(find.byType(GlassSurface), findsOneWidget);
    expect(find.byIcon(AppIcons.expand), findsOneWidget);
    final textField = tester.widget<TextField>(find.byType(TextField));
    expect(textField.decoration?.border, isA<OutlineInputBorder>());

    final nodes = tester.widgetList<DshUiNodeView>(find.byType(DshUiNodeView)).map((w) => w.node);
    expect(nodes.whereType<DshUiChart>().single.series.single.values, [1, 2]);
    expect(nodes.whereType<DshUiTable>().single.rows.single, ['上海']);
    expect(tester.widget<DshUiRollingValue>(find.byType(DshUiRollingValue)).text, '12');

    await tester.ensureVisible(find.text('提交'));
    await tester.tap(find.text('提交'));
    expect(sent, isEmpty);
    await tester.enterText(find.byType(EditableText), '小李');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('提交'));
    await tester.tap(find.text('提交'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('提交'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(sent.single, startsWith('[A2UI Action] 提交'));
    expect(sent.single, contains('"name":"小李"'));
  });

  testWidgets('renders styled basic and Lens extension components across themes', (tester) async {
    final sent = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: LensSurface(
              card: LensCard('kitchen_sink', 1, allComponentsSnapshot(), false, ''),
              send: (text) async {
                sent.add(text);
                return true;
              },
              original: const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Only the outer Card uses GlassSurface; the nested Card uses a recessed well.
    expect(find.byType(GlassSurface), findsOneWidget);
    expect(find.text('报名表单'), findsOneWidget);
    expect(find.text('已校验'), findsOneWidget);
    expect(find.text('嵌套卡片内容'), findsOneWidget);
    expect(
      find.byWidgetPredicate((widget) => widget is Icon && widget.icon == AppIcons.done && widget.size == 14),
      findsOneWidget,
    );
    expect(find.byIcon(AppIcons.checkboxOff), findsOneWidget);
    expect(find.byIcon(AppIcons.radioOn), findsOneWidget);
    expect(find.byIcon(AppIcons.calendar), findsOneWidget);
    expect(find.text('概览内容'), findsOneWidget);

    await tester.ensureVisible(find.text('明细'));
    await tester.tap(find.text('明细'));
    await tester.pumpAndSettle();
    expect(find.text('明细内容'), findsOneWidget);

    await tester.ensureVisible(find.text('同意协议'));
    await tester.tap(find.text('同意协议'));
    await tester.pumpAndSettle();
    expect(find.byIcon(AppIcons.checkboxOn), findsOneWidget);

    await tester.ensureVisible(find.text('下午场'));
    await tester.tap(find.text('下午场'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('提交报名'));
    await tester.tap(find.text('提交报名'));
    await tester.pumpAndSettle();
    expect(sent.single, contains('"slot":"pm"'));
  });
}
