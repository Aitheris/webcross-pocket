import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/theme/app_icons.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:dsh_app/webcross/account/account_models.dart';
import 'package:dsh_app/webcross/desktop/browser_models.dart';
import 'package:dsh_app/webcross/desktop/desktop_link.dart';
import 'package:dsh_app/webcross/desktop/desktop_repository.dart';
import 'package:dsh_app/webcross/desktop/desktop_snapshot.dart';
import 'package:dsh_app/webcross/protocol/wire.dart';
import 'package:dsh_app/webcross/state/browser/browser_preview_controller.dart';
import 'package:dsh_app/webcross/state/desktop_controller.dart';
import 'package:dsh_app/webcross/ui/browser/browser_list.dart';
import 'package:dsh_remote/dsh_remote.dart' show RemoteTransportMode;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('更新一个浏览器时，其他浏览器卡片无需重建', (tester) async {
    final controller = await _showBrowserList(tester);
    final existing = find.text('资料浏览器');
    final unchanged = tester.widget<Text>(existing);
    controller.renameFirstBrowser();
    await tester.pump();
    expect(find.text('已重命名'), findsOneWidget);
    expect(tester.widget<Text>(existing), same(unchanged));
  });

  testWidgets('可用卡片独立展开和收起，并提供对应的读屏状态', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.reset);
    await _showBrowserList(tester, brightness: Brightness.dark, textScale: 1.3);

    final collapsed = find.text('已打开  展开查看标签页');
    final expanded = find.text('已打开  收起标签页');
    final card = find.byKey(const ValueKey('regular'));
    final collapsedHeight = tester.getSize(card).height;
    expect(collapsed, findsNWidgets(2));
    expect(tester.widget<Text>(collapsed.first).maxLines, 1);
    expect(find.text('今日天气'), findsNothing);
    expect(find.text('已打开  暂无标签页'), findsOneWidget);
    expect(find.text('已关闭'), findsNWidgets(2));
    expect(tester.getSemantics(collapsed.first).label, contains('展开查看标签页'));
    expect(
      tester.getSemantics(collapsed.first),
      isSemantics(isButton: true, hasExpandedState: true, isExpanded: false, hasTapAction: true),
    );

    await tester.tap(find.byIcon(AppIcons.expand).first);
    await tester.pump();
    expect(tester.getSize(card).height, greaterThan(collapsedHeight));
    expect(find.text('今日天气'), findsOneWidget);
    expect(find.text('旅行指南'), findsNothing);
    expect(tester.getSemantics(expanded).label, contains('收起标签页'));
    expect(
      tester.getSemantics(expanded),
      isSemantics(isButton: true, hasExpandedState: true, isExpanded: true, hasTapAction: true),
    );

    await tester.tap(find.text('资料浏览器'));
    await tester.pumpAndSettle();
    expect(find.text('旅行指南'), findsOneWidget);
    await tester.tap(expanded.first);
    await tester.pumpAndSettle();
    expect(find.text('今日天气'), findsNothing);
    expect(find.text('旅行指南'), findsOneWidget);
  });

  testWidgets('标签列表展开和收起时平滑改变卡片高度', (tester) async {
    await _showBrowserList(tester, disableAnimations: false);

    final card = find.byKey(const ValueKey('regular'));
    final heading = find.text('常用浏览器');
    final tab = find.text('今日天气');
    final collapsedHeight = tester.getSize(card).height;

    await tester.tap(heading);
    await tester.pump();
    await tester.pump(AppMotion.standard ~/ 2);
    final openingHeight = tester.getSize(card).height;
    await tester.pumpAndSettle();
    final expandedHeight = tester.getSize(card).height;
    expect(openingHeight, greaterThan(collapsedHeight));
    expect(openingHeight, lessThan(expandedHeight));

    await tester.tap(heading);
    await tester.pump();
    await tester.pump(AppMotion.standard ~/ 2);
    final closingHeight = tester.getSize(card).height;
    expect(closingHeight, greaterThan(collapsedHeight));
    expect(closingHeight, lessThan(expandedHeight));
    expect(tab, findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.getSize(card).height, collapsedHeight);
    expect(tab, findsNothing);
  });

  testWidgets('搜索直接显示匹配标签，清空后恢复原来的展开状态', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(812, 375);
    addTearDown(tester.view.reset);
    await _showBrowserList(tester);

    await tester.tap(find.text('常用浏览器'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'travel.example');
    await tester.pumpAndSettle();
    expect(find.text('旅行指南'), findsOneWidget);
    expect(find.text('旅行预算'), findsNothing);
    expect(find.text('今日天气'), findsNothing);

    await tester.tap(find.text('资料浏览器'));
    await tester.pumpAndSettle();
    expect(find.text('旅行指南'), findsNothing);
    await tester.enterText(find.byType(TextField), '旅行预');
    await tester.pumpAndSettle();
    expect(find.text('旅行预算'), findsOneWidget);

    await tester.tap(find.byIcon(AppIcons.clear));
    await tester.pumpAndSettle();
    expect(find.text('今日天气'), findsOneWidget);
    expect(find.text('旅行指南'), findsNothing);
    expect(find.text('旅行预算'), findsNothing);
  });

  testWidgets('启动、关闭和打开标签页使用各自的入口', (tester) async {
    final controller = await _showBrowserList(tester);

    await tester.tap(find.byTooltip('打开浏览器').first);
    await tester.pumpAndSettle();
    expect(controller.opened, 'stopped');
    expect(find.text('今日天气'), findsNothing);

    await tester.tap(find.byTooltip('关闭浏览器'));
    await tester.pumpAndSettle();
    expect(find.text('关闭会中断这个浏览器内的操作。'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '关闭浏览器'));
    await tester.pumpAndSettle();
    expect(controller.closed, 'regular');
    expect(find.text('今日天气'), findsNothing);

    await tester.tap(find.text('常用浏览器'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('今日天气'));
    await tester.pumpAndSettle();
    expect(find.text('今日天气'), findsWidgets);
    expect(find.byType(BrowserList), findsNothing);
  });

  testWidgets('关闭标签页在原行确认，取消时不发请求', (tester) async {
    final controller = await _showBrowserList(tester);
    await tester.tap(find.text('常用浏览器'));
    await tester.pumpAndSettle();
    final close = find.byTooltip('关闭标签页');
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(find.text('关闭此标签页？'), findsOneWidget);
    expect(controller.closedTab, isNull);
    expect(find.byType(BrowserList), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('关闭此标签页？'), findsNothing);
    expect(controller.closedTab, isNull);

    await tester.tap(close);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '关闭标签页'));
    await tester.pumpAndSettle();
    expect(controller.closedTab, ('regular', 'weather'));
  });

  testWidgets('新建标签页提交网址和当前浏览器，地址无效时保留输入', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final controller = await _showBrowserList(tester);
    final card = find.byKey(const ValueKey('regular'));
    await tester.tap(find.descendant(of: card, matching: find.text('新建标签页')));
    await tester.pumpAndSettle();

    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    final input = find.widgetWithText(TextField, '网址');
    final open = find.widgetWithText(FilledButton, '打开');
    expect(tester.getRect(input).bottom, lessThanOrEqualTo(844 - 320));
    expect(tester.getRect(open).bottom, lessThanOrEqualTo(844 - 320));

    await tester.enterText(input, 'file:///tmp/test');
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(controller.createdTab, isNull);
    expect(find.text('请输入有效的网页地址'), findsOneWidget);
    await tester.enterText(input, 'example.org/path');
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(controller.createdTab, ('regular', Uri.https('example.org', '/path')));
    expect(find.byType(BrowserList), findsNothing);
  });

  testWidgets('服务器中转可管理浏览器和标签页，新建后留在列表且无法进入预览', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final controller = await _showBrowserList(tester, path: RemoteTransportMode.relay);
    final startBrowser = find.byTooltip('打开浏览器').first;
    await tester.ensureVisible(startBrowser);
    await tester.tap(startBrowser);
    await tester.pumpAndSettle();
    expect(controller.opened, 'stopped');

    final stopBrowser = find.byTooltip('关闭浏览器');
    await tester.ensureVisible(stopBrowser);
    await tester.tap(stopBrowser);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '关闭浏览器'));
    await tester.pumpAndSettle();
    expect(controller.closed, 'regular');

    final card = find.byKey(const ValueKey('regular'));
    await tester.tap(find.descendant(of: card, matching: find.text('新建标签页')));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '网址'), 'example.org');
    await tester.tap(find.widgetWithText(FilledButton, '打开'));
    await tester.pumpAndSettle();
    expect(controller.createdTab, ('regular', Uri.https('example.org')));
    expect(find.byType(BrowserList), findsOneWidget);

    await tester.tap(find.text('今日天气'));
    await tester.pumpAndSettle();
    expect(find.byType(BrowserList), findsOneWidget);

    await tester.tap(find.byTooltip('关闭标签页'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '关闭标签页'));
    await tester.pumpAndSettle();
    expect(controller.closedTab, ('regular', 'weather'));
  });
}

const _computer = Computer(id: 'desktop', name: '电脑', platform: 'macos');

final _snapshot = DesktopSnapshot(
  locked: false,
  hasHarness: true,
  tasks: const [],
  attentions: const [],
  sessionAttentions: const [],
  browsers: [
    BrowserInstance(
      fleetId: 'regular',
      name: '常用浏览器',
      state: 'online',
      canClose: true,
      pagesReady: true,
      pages: [BrowserTab('weather', '今日天气', Uri.parse('https://weather.example'), true, BrowserPageLifecycle.ready)],
    ),
    BrowserInstance(
      fleetId: 'reference',
      name: '资料浏览器',
      state: 'online',
      pagesReady: true,
      pages: [
        BrowserTab('travel', '旅行指南', Uri.parse('https://travel.example'), true, BrowserPageLifecycle.ready),
        BrowserTab('budget', '旅行预算', Uri.parse('https://budget.example'), false, BrowserPageLifecycle.ready),
      ],
    ),
    const BrowserInstance(fleetId: 'empty', name: '空浏览器', state: 'online', pagesReady: true, pages: []),
    const BrowserInstance(
      fleetId: 'stopped',
      name: '离线浏览器',
      state: 'offline',
      runtimePhase: BrowserRuntimePhase.stopped,
      canOpen: true,
      pagesReady: false,
      pages: [],
    ),
    const BrowserInstance(
      fleetId: 'waiting',
      name: '正在同步的浏览器',
      state: 'online',
      runtimePhase: BrowserRuntimePhase.running,
      pagesReady: false,
      pages: [],
    ),
  ],
);

Future<_Desktop> _showBrowserList(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
  bool disableAnimations = true,
  RemoteTransportMode? path,
}) async {
  final controller = _Desktop(path);
  addTearDown(controller.repository.link.close);
  final search = TextEditingController();
  addTearDown(search.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        desktopControllerProvider(_computer).overrideWith(() => controller),
        liveBrowserPreviewProvider.overrideWith((ref, target) => null),
      ],
      child: MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: const [L10n.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: L10n.supportedLocales,
        theme: brightness == Brightness.dark ? buildDarkTheme() : buildLightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale), disableAnimations: disableAnimations),
          child: child!,
        ),
        home: Scaffold(
          body: CustomScrollView(
            slivers: [BrowserList(computer: _computer, search: search, filter: BrowserFilter.all, onFilter: (_) {})],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

class _Desktop extends DesktopController {
  _Desktop(this.path) : super(_computer);

  final RemoteTransportMode? path;

  void renameFirstBrowser() {
    final snapshot = state.snapshot!;
    final (first, others) = (snapshot.browsers.first, snapshot.browsers.skip(1));
    state = state.copyWith(
      snapshot: snapshot.copyWith(
        browsers: [
          BrowserInstance(
            fleetId: first.fleetId,
            name: '已重命名',
            state: first.state,
            pagesReady: first.pagesReady,
            pages: first.pages,
            canClose: first.canClose,
          ),
          ...others,
        ],
      ),
    );
  }

  @override
  final repository = DesktopRepository(_Link());

  String? opened;
  String? closed;
  (String, String)? closedTab;
  (String, Uri)? createdTab;

  @override
  DesktopState build() => DesktopState(status: LinkStatus.online, snapshot: _snapshot, path: path);

  @override
  Future<void> openBrowser(String fleetId) async => opened = fleetId;

  @override
  Future<void> closeBrowser(String fleetId) async => closed = fleetId;

  @override
  Future<String> createBrowserTab(String fleetId, Uri url) async {
    createdTab = (fleetId, url);
    return 'new-tab';
  }

  @override
  Future<BrowserTabCloseOutcome> closeBrowserTab(String fleetId, String pageId) async {
    closedTab = (fleetId, pageId);
    return BrowserTabCloseOutcome.closed;
  }
}

class _Link extends DesktopLink {
  _Link()
    : super(
        computer: _computer,
        origin: Uri.https('example.org'),
        phoneKey: 'fixture-key',
        authorize: () async => '',
        sign: (_) async => '',
        verify: (_, _, _) async => true,
      );

  @override
  Future<Json> call(String method, [Json input = const {}]) async {
    expect(method, 'browser.timeline');
    return {'actions': <Object>[]};
  }
}
