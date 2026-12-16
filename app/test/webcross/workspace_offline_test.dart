import 'dart:async';

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/common/empty_view.dart';
import 'package:dsh_app/ui/common/segmented_pill.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:dsh_app/webcross/account/account_models.dart';
import 'package:dsh_app/webcross/desktop/browser_models.dart';
import 'package:dsh_app/webcross/desktop/desktop_link.dart';
import 'package:dsh_app/webcross/desktop/desktop_repository.dart';
import 'package:dsh_app/webcross/desktop/desktop_snapshot.dart';
import 'package:dsh_app/webcross/desktop/task_models.dart';
import 'package:dsh_app/webcross/protocol/wire.dart';
import 'package:dsh_app/webcross/state/account_state.dart';
import 'package:dsh_app/webcross/state/browser/browser_preview_controller.dart';
import 'package:dsh_app/webcross/state/desktop_controller.dart';
import 'package:dsh_app/webcross/ui/browser/browser_list.dart';
import 'package:dsh_app/webcross/ui/browser/browser_page.dart';
import 'package:dsh_app/webcross/ui/common/widgets.dart';
import 'package:dsh_app/webcross/ui/tasks/task_list.dart';
import 'package:dsh_app/webcross/ui/tasks/task_page.dart';
import 'package:dsh_app/webcross/ui/workspace/workspace.dart';
import 'package:dsh_remote/dsh_remote.dart' show RemoteTransportMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

const _computer = Computer(id: 'desktop', name: '测试电脑', platform: 'macos');

DesktopSnapshot _emptySnapshot() => const DesktopSnapshot(
  locked: false,
  hasHarness: true,
  tasks: [],
  browsers: [],
  attentions: [],
  sessionAttentions: [],
);

void main() {
  testWidgets('任务和浏览器空状态居中于筛选栏下方的可用区域', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final link = _Link();
    addTearDown(link.close);
    final desktop = _Desktop(
      DesktopRepository(link),
      DesktopState(
        status: LinkStatus.online,
        snapshot: _emptySnapshot().copyWith(
          browsers: const [
            BrowserInstance(
              fleetId: 'stopped',
              name: '测试浏览器',
              state: 'offline',
              runtimePhase: BrowserRuntimePhase.stopped,
              pages: [],
              pagesReady: false,
            ),
          ],
        ),
      ),
    );
    await _pumpApp(
      tester,
      desktop: desktop,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => openWebCrossWorkspace(context, WebCrossDestination.tasks),
          child: const Text('打开工作台'),
        ),
      ),
    );
    await tester.tap(find.text('打开工作台'));
    await tester.pumpAndSettle();

    void expectCentered(Finder filter, String title) {
      final empty = find.widgetWithText(EmptyView, title);
      final viewport = tester.getRect(find.byType(CustomScrollView));
      final top = tester.getBottomLeft(filter).dy + 16;
      expect(tester.getCenter(empty).dy, closeTo((top + viewport.bottom) / 2, 1));
      expect(tester.getCenter(empty).dx, closeTo(viewport.center.dx, 1));
    }

    expectCentered(find.byType(SegmentedPill<TaskFilter>), appL10n.webCrossNoTasks);
    await tester.tap(find.text(appL10n.webCrossBrowser));
    await tester.pumpAndSettle();
    await tester.tap(find.text(appL10n.webCrossStatusOpen));
    await tester.pumpAndSettle();
    expectCentered(find.byType(SegmentedPill<BrowserFilter>), appL10n.webCrossNoMatchingBrowsers);

    desktop.update(DesktopState(status: LinkStatus.online, snapshot: _emptySnapshot()));
    await tester.pumpAndSettle();
    expectCentered(find.byType(SegmentedPill<WebCrossDestination>), appL10n.webCrossNoBrowsers);

    desktop.update(
      DesktopState(status: LinkStatus.retrying, failure: DesktopLinkFailure.signaling, snapshot: _emptySnapshot()),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expectCentered(find.byType(SegmentedPill<WebCrossDestination>), appL10n.webCrossLinkUnavailable);
  });

  testWidgets('工作台未连上电脑时只展示单一连接状态，不夹在筛选栏和空列表中间', (tester) async {
    final refresh = Completer<void>();
    final link = _Link();
    addTearDown(link.close);
    final desktop = _Desktop(
      DesktopRepository(link),
      DesktopState(status: LinkStatus.connecting, failure: DesktopLinkFailure.signaling, snapshot: _emptySnapshot()),
    );
    await _pumpApp(
      tester,
      desktop: desktop,
      refresh: refresh.future,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => openWebCrossWorkspace(context, WebCrossDestination.tasks),
          child: const Text('打开工作台'),
        ),
      ),
    );
    await tester.tap(find.text('打开工作台'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byType(DesktopConnectionView), findsOneWidget);
    refresh.complete();
    expect(find.byType(TaskList), findsNothing);
    expect(find.byType(BrowserList), findsNothing);
    expect(find.text(appL10n.webCrossLinkUnavailable), findsNothing);
    expect(find.text(appL10n.commonRetry), findsNothing);
    expect(find.text(appL10n.webCrossNoTasks), findsNothing);

    desktop.update(
      DesktopState(status: LinkStatus.retrying, failure: DesktopLinkFailure.signaling, snapshot: _emptySnapshot()),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(DesktopConnectionView), findsOneWidget);
    expect(find.text(appL10n.webCrossLinkUnavailable), findsOneWidget);
    expect(find.text(appL10n.remoteReconnecting), findsOneWidget);
    expect(find.byType(TaskList), findsNothing);

    await tester.tap(find.text(appL10n.shellRetryNow));
    expect(desktop.connects, 1);

    desktop.update(
      DesktopState(
        status: LinkStatus.disconnected,
        failure: DesktopLinkFailure.verification,
        snapshot: _emptySnapshot(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(appL10n.webCrossVerifyFailed), findsOneWidget);
    expect(find.text(appL10n.commonRetry), findsOneWidget);
    expect(find.byType(TaskList), findsNothing);

    desktop.update(DesktopState(status: LinkStatus.online, snapshot: _emptySnapshot()));
    await tester.pumpAndSettle();
    expect(find.byType(DesktopConnectionView), findsNothing);
    expect(find.byType(TaskList), findsOneWidget);
    expect(find.text(appL10n.webCrossNoTasks), findsOneWidget);
  });

  testWidgets('工作台两个标签都显示当前桌面路径，统计缺失或重连时移除路径', (tester) async {
    final link = _Link();
    addTearDown(link.close);
    final desktop = _Desktop(
      DesktopRepository(link),
      DesktopState(status: LinkStatus.online, snapshot: _emptySnapshot()),
    );
    await _pumpApp(
      tester,
      desktop: desktop,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => openWebCrossWorkspace(context, WebCrossDestination.tasks),
          child: const Text('打开工作台'),
        ),
      ),
    );
    await tester.tap(find.text('打开工作台'));
    await tester.pumpAndSettle();
    final computerName = find.text('测试电脑');
    final subtitle = find.ancestor(of: computerName, matching: find.byType(Wrap));
    Finder statusLabel(String text) => find.descendant(of: subtitle, matching: find.text(text));

    expect(computerName, findsOneWidget);
    expect(statusLabel('已连接'), findsOneWidget);

    desktop.update(desktop.state.copyWith(path: RemoteTransportMode.lan));
    await tester.pumpAndSettle();
    final lan = statusLabel('局域网');
    expect(lan, findsOneWidget);
    expect(find.textContaining('测试电脑 ·'), findsNothing);
    expect(tester.getTopRight(lan).dx, lessThan(tester.getTopLeft(computerName).dx));

    await tester.tap(find.text(appL10n.webCrossBrowser));
    await tester.pumpAndSettle();
    expect(find.byType(BrowserList), findsOneWidget);
    expect(lan, findsOneWidget);
    await tester.tap(find.byTooltip('同步浏览器信息'));
    await tester.pumpAndSettle();
    expect(desktop.browserRefreshes, 1);

    desktop.update(desktop.state.copyWith(snapshot: _emptySnapshot().copyWith(locked: true)));
    await tester.pumpAndSettle();
    expect(lan, findsOneWidget);
    final locked = statusLabel('电脑已锁定');
    expect(locked, findsOneWidget);
    expect(tester.getTopRight(locked).dx, lessThan(tester.getTopLeft(lan).dx));
    expect(tester.getTopRight(lan).dx, lessThan(tester.getTopLeft(computerName).dx));

    desktop.update(desktop.state.copyWith(path: RemoteTransportMode.p2p, snapshot: _emptySnapshot()));
    await tester.pumpAndSettle();
    expect(statusLabel('直连'), findsOneWidget);

    desktop.update(desktop.state.copyWith(path: null));
    await tester.pumpAndSettle();
    expect(statusLabel('已连接'), findsOneWidget);

    desktop.update(desktop.state.copyWith(status: LinkStatus.retrying, path: RemoteTransportMode.lan));
    await tester.pump(const Duration(milliseconds: 400));
    expect(statusLabel('连接中'), findsOneWidget);
    expect(lan, findsNothing);
  });

  testWidgets('任务详情断线时按是否有缓存数据切换整页提示与紧凑横幅', (tester) async {
    final link = _Link();
    addTearDown(link.close);
    final desktop = _Desktop(
      DesktopRepository(link),
      const DesktopState(status: LinkStatus.disconnected, failure: DesktopLinkFailure.offline),
    );
    await _pumpApp(
      tester,
      desktop: desktop,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => openTaskPage(context, _computer, 't1', onOpenPage: (_, _) {}),
          child: const Text('打开任务'),
        ),
      ),
    );
    await tester.tap(find.text('打开任务'));
    await tester.pumpAndSettle();

    expect(find.byType(DesktopConnectionView), findsOneWidget);
    expect(find.byType(DesktopConnectionBanner), findsNothing);

    desktop.update(
      DesktopState(
        status: LinkStatus.online,
        snapshot: DesktopSnapshot(
          locked: false,
          hasHarness: true,
          tasks: [TaskSummary('t1', '示例任务', TaskStatus.succeeded, 1700000000000)],
          browsers: const [],
          attentions: const [],
          sessionAttentions: const [],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('任务总结'), findsOneWidget);
    expect(find.byType(DesktopConnectionView), findsNothing);
    expect(find.byType(DesktopConnectionBanner), findsNothing);

    desktop.update(
      DesktopState(
        status: LinkStatus.disconnected,
        failure: DesktopLinkFailure.offline,
        snapshot: desktop.state.snapshot,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DesktopConnectionView), findsNothing);
    expect(find.byType(DesktopConnectionBanner), findsOneWidget);
    expect(find.byType(EmptyView), findsNothing);
    expect(find.text('任务总结'), findsOneWidget);

    await tester.tap(find.text(appL10n.commonRetry));
    expect(desktop.connects, 1);
  });

  testWidgets('标签页详情断线时展示紧凑重连卡片，不再插入居中空状态', (tester) async {
    final link = _Link();
    addTearDown(link.close);
    final desktop = _Desktop(
      DesktopRepository(link),
      const DesktopState(status: LinkStatus.retrying, failure: DesktopLinkFailure.signaling),
    );
    await _pumpApp(
      tester,
      desktop: desktop,
      extra: [liveBrowserPreviewProvider.overrideWith((_, _) => null)],
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => openBrowserPage(context, _computer, const PageTarget('browser', 'p1')),
          child: const Text('打开网页'),
        ),
      ),
    );
    await tester.tap(find.text('打开网页'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(DesktopConnectionBanner), findsOneWidget);
    expect(find.byType(EmptyView), findsNothing);
    expect(find.text(appL10n.webCrossLinkUnavailable), findsOneWidget);

    await tester.tap(find.text(appL10n.shellRetryNow));
    expect(desktop.connects, 1);
  });
}

Future<void> _pumpApp(
  WidgetTester tester, {
  required _Desktop desktop,
  required Widget home,
  Future<void>? refresh,
  List<Override> extra = const [],
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        webCrossAccountProvider.overrideWith(() => _Account(refresh)),
        desktopControllerProvider(_computer).overrideWith(() => desktop),
        ...extra,
      ],
      child: MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        theme: buildLightTheme(),
        home: Scaffold(body: home),
      ),
    ),
  );
}

class _Account extends WebCrossAccountController {
  _Account(this.refresh);

  final Future<void>? refresh;

  @override
  WebCrossAccountState build() => const WebCrossAccountState(
    ready: true,
    signedIn: true,
    computersLoaded: true,
    computers: [_computer],
    selected: _computer,
  );

  @override
  Future<void> refreshComputers() async => refresh;
}

class _Desktop extends DesktopController {
  _Desktop(this.repo, this.initial) : super(_computer);

  final DesktopRepository repo;
  final DesktopState initial;
  int connects = 0;
  int browserRefreshes = 0;

  @override
  DesktopState build() => initial;

  @override
  DesktopRepository get repository {
    if (state.status != LinkStatus.online) throw const RemoteError('desktop-disconnected');
    return repo;
  }

  @override
  Future<void> connect() async {
    connects++;
  }

  @override
  Future<void> refreshBrowsers() async {
    browserRefreshes++;
  }

  void update(DesktopState next) => state = next;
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
    if (method == 'tasks.detail') {
      return {
        'currentTask': {
          'taskId': 't1',
          'title': '示例任务',
          'status': 'succeeded',
          'updatedAt': 1700000000000,
          'progress': <String, Object?>{},
        },
        'items': [],
        'result': {'summary': '任务总结', 'artifacts': []},
      };
    }
    if (method == 'browser.timeline') {
      return {'actions': []};
    }
    return {};
  }
}
