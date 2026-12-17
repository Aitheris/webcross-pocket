import 'dart:async';
import 'dart:convert';

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_remote/dsh_remote.dart' show RemoteTransportMode;
import 'package:dsh_app/ui/common/empty_view.dart';
import 'package:dsh_app/ui/common/list_page_row.dart';
import 'package:dsh_app/ui/common/segmented_pill.dart';
import 'package:dsh_app/ui/shell/page_frame.dart';
import 'package:dsh_app/ui/theme/app_icons.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:dsh_app/webcross/account/account_models.dart';
import 'package:dsh_app/webcross/desktop/browser_models.dart';
import 'package:dsh_app/webcross/desktop/desktop_link.dart';
import 'package:dsh_app/webcross/desktop/desktop_repository.dart';
import 'package:dsh_app/webcross/desktop/desktop_snapshot.dart';
import 'package:dsh_app/webcross/protocol/wire.dart';
import 'package:dsh_app/webcross/state/browser/browser_preview_controller.dart';
import 'package:dsh_app/webcross/state/browser/preview_media.dart';
import 'package:dsh_app/webcross/state/desktop_controller.dart';
import 'package:dsh_app/webcross/theme/palette.dart' show webCrossPrimaryDark;
import 'package:dsh_app/webcross/ui/browser/browser_fullscreen_bar.dart';
import 'package:dsh_app/webcross/ui/browser/browser_page.dart';
import 'package:dsh_app/webcross/ui/browser/browser_keyboard_bar.dart';
import 'package:dsh_app/webcross/ui/browser/browser_keyboard_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _computer = Computer(id: 'desktop', name: '测试电脑', platform: 'macos');
const _previous = '上一个标签页';
const _next = '下一个标签页';

void main() {
  testWidgets('全屏滑动、长按拖拽和第二指取消保持原手势语义', (tester) async {
    final link = await _openPage(tester, ['first'], live: true);
    await tester.tap(find.text('全屏操控'));
    tester.view.physicalSize = const Size(844, 390);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final preview = link.previewInstances['first']!;
    preview.approval.complete(true);
    await tester.pumpAndSettle();
    final center = tester.getCenter(find.byType(InteractiveViewer));
    final scroll = await tester.startGesture(center);
    await scroll.moveBy(const Offset(0, -25));
    await scroll.up();
    expect(preview.inputs, isNotEmpty);
    expect(preview.inputs.every((event) => event['type'] == 'scroll'), isTrue);
    expect(preview.inputs.first['dy'], greaterThan(0));

    preview.inputs.clear();
    final drag = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 460));
    await drag.moveBy(const Offset(20, 0));
    expect(preview.inputs.map((event) => event['type']), ['down', 'move']);
    final second = await tester.startGesture(center + const Offset(45, 10));
    await second.up();
    await drag.up();
    expect(preview.inputs.map((event) => event['type']), ['down', 'move', 'cancel']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('横屏画面卡顿只提醒，用户可手动切到截图并切回实时，实时模式下隐藏刷新按钮', (tester) async {
    final link = await _openPage(tester, ['first'], live: true);
    final row = tester.widget<ListPageRow>(find.widgetWithText(ListPageRow, '全屏操控'));
    expect(row.icon, AppIcons.operate);
    expect(row.subtitle, isNull);

    await tester.tap(find.text('全屏操控'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final preview = link.previewInstances['first']!;
    expect(preview.changingControl, isTrue);
    preview.approval.complete(true);
    await tester.pumpAndSettle();
    expect(preview.controlling, isTrue);

    final topBar = find.byType(BrowserFullscreenBar);
    final refreshLabel = MaterialLocalizations.of(tester.element(topBar)).refreshIndicatorSemanticLabel;
    final refreshInBar = find.descendant(of: topBar, matching: find.byTooltip(refreshLabel));
    final modePill = find.descendant(of: topBar, matching: find.byType(SegmentedPill<PreviewMode>));
    expect(find.byType(AppBar), findsNothing);
    expect(refreshInBar, findsNothing);
    expect(find.text('— 帧/秒'), findsNothing);
    await tester.tap(find.byTooltip('显示帧率'));
    await tester.pumpAndSettle();
    expect(find.text('— 帧/秒'), findsOneWidget);
    preview.reportVideoStatus((receivedFrameRate: 24, targetFrameRate: 30));
    await tester.pump();
    final rate = find.text('24 帧/秒');
    final picture = tester.getRect(find.byType(InteractiveViewer));
    expect(tester.getBottomLeft(rate), picture.bottomLeft + const Offset(16, -12));
    await tester.tap(find.byTooltip('隐藏帧率'));
    await tester.pumpAndSettle();
    expect(rate, findsNothing);

    preview.reportStall();
    await tester.pumpAndSettle();
    expect(preview.mode, PreviewMode.live);
    expect(find.text('实时画面卡顿'), findsOneWidget);
    expect(link.requests.where((request) => request.$1 == 'preview.frames.open'), isEmpty);

    await tester.tap(find.text('切到截图'));
    await tester.pumpAndSettle();
    expect(find.text(appL10n.webCrossPreviewEndControlHint), findsOneWidget);

    await tester.tap(find.text('切到截图').last);
    await tester.pumpAndSettle();
    expect(preview.mode, PreviewMode.lowFrequency);
    expect(rate, findsNothing);
    expect(find.byTooltip('显示帧率'), findsNothing);
    expect(preview.controlling, isFalse);
    expect(link.requests.where((request) => request.$1 == 'preview.frames.open'), hasLength(1));
    expect(refreshInBar, findsOneWidget);
    final pillRectLowFreq = tester.getRect(modePill);
    expect(tester.getRect(refreshInBar).right, lessThanOrEqualTo(pillRectLowFreq.left - 4 + 0.01));

    await tester.tap(refreshInBar);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(preview.refreshes, 1);
    expect(link.requests.where((request) => request.$1.startsWith('preview.frames.')).map((request) => request.$1), [
      'preview.frames.open',
      'preview.frames.close',
      'preview.frames.open',
    ]);
    expect(
      tester
          .widget<RotationTransition>(find.descendant(of: refreshInBar, matching: find.byType(RotationTransition)))
          .turns
          .value,
      greaterThan(0),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('实时'));
    await tester.pumpAndSettle();
    expect(preview.mode, PreviewMode.live);
    expect(rate, findsNothing);
    await tester.tap(find.byTooltip('显示帧率'));
    await tester.pumpAndSettle();
    expect(rate, findsOneWidget);
    expect(link.requests.where((request) => request.$1 == 'preview.frames.close'), hasLength(2));
    expect(refreshInBar, findsNothing);
    expect(tester.getRect(modePill).right, moreOrLessEquals(pillRectLowFreq.right, epsilon: 0.5));
  });

  testWidgets('电脑锁屏时仍提交人工确认并展示桌面拒绝原因', (tester) async {
    final link = await _openPage(tester, ['first'], lockedPause: true);
    await tester.tap(find.text('确认已处理'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认已处理').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(link.requests, contains(('attention.respond', 'first')));
    expect(find.text('请解锁桌面后重试'), findsOneWidget);
  });

  testWidgets('操作记录统一显示执行时间，单标签隐藏切换控件', (tester) async {
    final link = await _openPage(tester, ['first']);
    await tester.tap(find.byTooltip('同步浏览器信息'));
    await tester.pumpAndSettle();
    expect(link.requests, contains(('browser.refresh', null)));

    final historyCard = find.widgetWithText(ListPageCard, '操作记录');
    expect(historyCard, findsOneWidget);
    expect(find.descendant(of: historyCard, matching: find.widgetWithText(ListPageRow, 'first 成功动作')), findsOneWidget);
    expect(find.descendant(of: historyCard, matching: find.widgetWithText(ListPageRow, 'first 失败动作')), findsOneWidget);

    final failed = tester.widget<ListPageRow>(find.widgetWithText(ListPageRow, 'first 失败动作'));
    expect(failed.subtitle, '2026年12月1日 13:26');
    expect(failed.meta, '失败');
    expect(failed.danger, isTrue);
    final succeeded = tester.widget<ListPageRow>(find.widgetWithText(ListPageRow, 'first 成功动作'));
    expect(succeeded.subtitle, '2026年12月1日 13:25');
    expect(succeeded.meta, '已完成');
    expect(find.text('打开截图失败'), findsNothing);
    expect(find.text('已返回截图'), findsNothing);
    expect(find.text('切到此标签页'), findsNothing);
    expect(find.byTooltip(_previous), findsNothing);
    expect(find.byTooltip(_next), findsNothing);
  });

  testWidgets('详情内通过箭头和横滑切换标签，记录和全屏入口同步更新', (tester) async {
    final chrome = _captureSystemChrome();
    final link = await _openPage(tester, ['first', 'second', 'third']);
    GlassIconButton button(String tooltip) => tester.widget<GlassIconButton>(
      find.ancestor(of: find.byTooltip(tooltip), matching: find.byType(GlassIconButton)),
    );
    Future<void> swipe(double dx) async {
      await tester.drag(find.byType(AspectRatio), Offset(dx, 0));
      await tester.pumpAndSettle();
    }

    expect(button(_previous).onPressed, isNull);
    expect(find.text('切到此标签页'), findsNothing);
    await swipe(130);
    expect(find.text('first.example'), findsOneWidget);

    await tester.tap(find.byTooltip(_next));
    await tester.pumpAndSettle();
    expect(find.text('second.example'), findsOneWidget);
    expect(find.text('first 失败动作'), findsNothing);
    expect(find.text('second 失败动作'), findsOneWidget);

    await swipe(-130);
    expect(find.text('third.example'), findsOneWidget);
    expect(find.text('third 失败动作'), findsOneWidget);
    expect(button(_next).onPressed, isNull);
    await swipe(-130);
    expect(find.text('third.example'), findsOneWidget);

    await swipe(130);
    expect(find.text('second.example'), findsOneWidget);
    await tester.tap(find.text('全屏操控'));
    await tester.pumpAndSettle();
    expect(link.previews.last, ('second', PreviewProfile.fullscreen));
    expect(chrome.orientations, [
      ['DeviceOrientation.landscapeLeft', 'DeviceOrientation.landscapeRight'],
    ]);
    expect(chrome.uiModes, ['SystemUiMode.immersiveSticky']);
    expect(link.requests, [
      ('browser.timeline', 'first'),
      ('browser.timeline', 'second'),
      ('browser.timeline', 'third'),
      ('browser.timeline', 'second'),
    ]);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(chrome.orientations.last, isEmpty);
    expect(chrome.uiModes.last, 'SystemUiMode.edgeToEdge');
    expect(find.text('second.example'), findsOneWidget);
    await tester.dragFrom(Offset(2, tester.getCenter(find.byType(AspectRatio)).dy), const Offset(280, 0));
    await tester.pumpAndSettle();
    expect(find.text('进入详情'), findsOneWidget);
  });

  testWidgets('窄视口中缓慢拖动键盘可越过主操控按钮', (tester) async {
    const dock = Rect.fromLTWH(0, 154, 84, 40);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: const [L10n.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              key: const ValueKey('keyboard-viewport'),
              width: 320,
              height: 350,
              child: BrowserKeyboardOverlay(
                visible: true,
                showVideoStatus: false,
                dockBounds: dock,
                onKey: (_) => fail('Dragging must not send a key'),
                onText: () => fail('Dragging must not open text entry'),
              ),
            ),
          ),
        ),
      ),
    );
    final area = tester.getRect(find.byKey(const ValueKey('keyboard-viewport')));
    final bar = find.byType(BrowserKeyboardBar);
    expect(tester.getRect(bar).top, greaterThan(area.top + dock.bottom));
    final drag = await tester.startGesture(tester.getCenter(find.byTooltip('拖动键盘')));
    for (var step = 0; step < 23; step++) {
      await drag.moveBy(const Offset(0, -10));
      await tester.pump();
    }
    await drag.up();
    expect(tester.getRect(bar).bottom, lessThan(area.top + dock.top));
  });

  testWidgets('全屏操控工具可拖动、展开，未覆盖的画面仍可操作', (tester) async {
    final chrome = _captureSystemChrome();
    final link = await _openPage(tester, ['first'], live: true, theme: buildDarkTheme());
    await tester.tap(find.text('全屏操控'));
    tester.view.physicalSize = const Size(844, 390);
    tester.view.padding = const FakeViewPadding(left: 44, right: 44, bottom: 21);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(chrome.uiModes, ['SystemUiMode.immersiveSticky']);

    final preview = link.previewInstances['first']!;
    final start = find.byTooltip('开始操控');
    final more = find.byTooltip('更多');
    final collapse = find.byTooltip('收起');
    final stop = find.byTooltip('结束操控');
    final keyboard = find.byTooltip('常用键');
    final selection = find.byTooltip('选择文字');
    final enterText = find.byIcon(AppIcons.keyboard);
    final showToolbar = find.byTooltip('展开顶部工具栏');
    IconButton startButton() => tester.widget(find.byWidgetPredicate((w) => w is IconButton && w.tooltip == '开始操控'));
    expect(preview.changingControl, isTrue);
    expect(keyboard, findsNothing);
    expect(startButton().onPressed, isNull);
    expect(startButton().style!.backgroundColor!.resolve({WidgetState.disabled}), const Color(webCrossPrimaryDark));
    expect(tester.widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator)).color, Colors.white);
    await tester.pump(AppMotion.quick);
    preview.approval.complete(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byIcon(AppIcons.more), findsOneWidget);
    expect(tester.getRect(stop).width, lessThan(44));
    await tester.pumpAndSettle();
    expect(start, findsNothing);
    expect(more, findsOneWidget);
    expect(stop, findsOneWidget);
    expect(keyboard, findsNothing);
    expect(enterText.hitTestable(), findsOneWidget);
    expect(find.text('实时画面'), findsNothing);

    await tester.tap(more);
    await tester.pump();
    expect(selection, findsNothing);
    await tester.pump(const Duration(milliseconds: 60));
    final revealing = tester.getCenter(selection);
    await tester.pumpAndSettle();
    expect(tester.getCenter(selection).dx, lessThan(tester.getCenter(stop).dx));
    expect(tester.getCenter(selection).dx, lessThan(revealing.dx));

    await tester.tap(collapse);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(selection, findsOneWidget);
    expect(selection.hitTestable(), findsNothing);
    await tester.pumpAndSettle();
    expect(selection, findsNothing);

    await tester.tap(more);
    await tester.pumpAndSettle();

    final drag = await tester.startGesture(tester.getCenter(collapse));
    await drag.moveBy(const Offset(-40, 0));
    await tester.pump();
    await drag.moveBy(const Offset(-560, -50));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(more).left, closeTo(52, 1));
    expect(tester.getCenter(stop).dx, greaterThan(tester.getCenter(more).dx));
    expect(selection, findsNothing);

    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(selection, findsOneWidget);
    expect(tester.getCenter(selection).dx, greaterThan(tester.getCenter(stop).dx));
    expect(tester.getCenter(selection).dy, tester.getCenter(stop).dy);
    expect(find.byTooltip('复制'), findsOneWidget);

    final viewport = find.byType(InteractiveViewer);
    final viewportRect = tester.getRect(viewport);
    expect(viewportRect, const Rect.fromLTWH(0, 0, 844, 390));
    final displaySize = preview.displaySize;

    final gap = (tester.getRect(collapse).right + tester.getRect(stop).left) / 2;
    await tester.tapAt(Offset(gap, tester.getCenter(stop).dy));
    expect(preview.inputs.single['type'], 'tap');
    await tester.pumpAndSettle();
    expect(keyboard.hitTestable(), findsOneWidget);
    expect(showToolbar.hitTestable(), findsOneWidget);
    expect(tester.getRect(viewport), viewportRect);
    expect(preview.displaySize, displaySize);

    await tester.tap(showToolbar);
    await tester.pumpAndSettle();
    expect(keyboard.hitTestable(), findsOneWidget);
    expect(tester.getRect(viewport), viewportRect);
    expect(preview.displaySize, displaySize);

    await tester.tap(keyboard);
    await tester.pumpAndSettle();
    expect(enterText.hitTestable(), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(tester.getRect(viewport), viewportRect);
    expect(preview.displaySize, displaySize);
    final bar = find.byType(BrowserKeyboardBar);
    expect(tester.getSize(bar).height, 40);
    expect(tester.getRect(bar).bottom, viewportRect.bottom - 21 - 8);
    expect(find.descendant(of: bar, matching: find.byType(IconButton)), findsNWidgets(9));
    expect(find.descendant(of: bar, matching: find.byType(BrowserKeyboardIcon)), findsNWidgets(10));
    expect(find.descendant(of: bar, matching: find.byType(TextButton)), findsNothing);
    final beforeDrag = tester.getRect(bar);
    final beforeInput = preview.inputs.length;
    await tester.drag(find.byTooltip('拖动键盘'), const Offset(40, -82));
    await tester.pumpAndSettle();
    final movedBar = tester.getRect(bar);
    expect(movedBar.top, lessThan(beforeDrag.top - 30));
    expect(movedBar.left, greaterThan(beforeDrag.left + 15));
    expect(preview.inputs.length, beforeInput);
    expect(tester.getRect(viewport), viewportRect);
    expect(preview.displaySize, displaySize);
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(keyboard);
    await tester.pumpAndSettle();
    expect(bar, findsNothing);
    expect(tester.getRect(viewport), viewportRect);
    expect(preview.displaySize, displaySize);
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(keyboard);
    await tester.pumpAndSettle();
    expect(tester.getRect(bar), movedBar);
    await tester.tapAt(const Offset(420, 155));
    expect(preview.inputs.last['type'], 'tap');
    await tester.pumpAndSettle();

    final buttons = [
      (find.byTooltip('左方向键'), 'ArrowLeft'),
      (find.byTooltip('上方向键'), 'ArrowUp'),
      (find.byTooltip('下方向键'), 'ArrowDown'),
      (find.byTooltip('右方向键'), 'ArrowRight'),
      (find.byTooltip('退格'), 'Backspace'),
      (find.byTooltip('删除'), 'Delete'),
      (find.byTooltip('回车'), 'Enter'),
      (find.byTooltip('Tab'), 'Tab'),
    ];
    final initialInputs = preview.inputs.length;
    for (final (button, _) in buttons) {
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    expect(preview.inputs.skip(initialInputs), [
      for (final (_, key) in buttons) {'type': 'key', 'key': key},
    ]);
    expect(preview.controlling, isTrue);

    await tester.tap(enterText);
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 190);
    await tester.pumpAndSettle();
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
    expect(keyboard.hitTestable(), findsNothing);
    expect(chrome.orientations, hasLength(1));
    await tester.enterText(find.byType(TextField), '横屏输入');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(preview.inputs.last, {'type': 'text', 'text': '横屏输入'});
    expect(enterText.hitTestable(), findsOneWidget);

    tester.view.padding = FakeViewPadding.zero;
    tester.view.physicalSize = const Size(270, 650);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(tester.getCenter(selection).dy, lessThan(tester.getCenter(stop).dy));
    await tester.tap(collapse);
    await tester.pumpAndSettle();
    expect(enterText.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(stop);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(stop, findsOneWidget);
    expect(stop.hitTestable(), findsNothing);
    expect(start.hitTestable(), findsOneWidget);
    await tester.pumpAndSettle();
    expect(preview.controlling, isFalse);
    expect(keyboard, findsNothing);
    expect(enterText, findsNothing);
    expect(start, findsOneWidget);
    expect(startButton().style!.backgroundColor!.resolve({}), const Color(webCrossPrimaryDark));
    expect(tester.widget<Icon>(find.byIcon(AppIcons.operate)).color, Colors.white);
    expect(tester.getSize(start), const Size.square(44));
    expect(tester.getRect(start).left, closeTo(8, 1));

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(chrome.orientations.last, isEmpty);
    expect(chrome.uiModes.last, 'SystemUiMode.edgeToEdge');
  });

  testWidgets('实时操控时顶部栏自动收起，点击菜单或异常状态重新展开', (tester) async {
    final link = await _openPage(tester, ['first'], live: true);
    await tester.tap(find.text('全屏操控'));
    tester.view.physicalSize = const Size(844, 390);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final preview = link.previewInstances['first']!;
    preview.approval.complete(true);
    await tester.pumpAndSettle();

    final back = find.byTooltip('返回');
    final hideToolbar = find.byTooltip('收起顶部工具栏');
    final showToolbar = find.byTooltip('展开顶部工具栏');
    expect(back.hitTestable(), findsOneWidget);
    expect(hideToolbar.hitTestable(), findsOneWidget);
    expect(showToolbar, findsNothing);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(back, findsNothing);
    await tester.tapAt(const Offset(422, 12));
    await tester.pumpAndSettle();
    expect(preview.inputs.single['type'], 'tap');
    await tester.tap(find.byTooltip('输入文字'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), '测试');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(preview.inputs.last, {'type': 'text', 'text': '测试'});
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(showToolbar.hitTestable(), findsOneWidget);

    await tester.tap(showToolbar);
    await tester.pumpAndSettle();
    expect(back.hitTestable(), findsOneWidget);

    await tester.tap(hideToolbar);
    await tester.pumpAndSettle();
    expect(back, findsNothing);
    expect(showToolbar.hitTestable(), findsOneWidget);

    preview.reportStall();
    await tester.pumpAndSettle();
    expect(back, findsNothing);
    expect(showToolbar.hitTestable(), findsOneWidget);
    expect(tester.widget<Badge>(find.byKey(const ValueKey('controlBadge'))).isLabelVisible, isTrue);

    preview.reportLiveUnavailable();
    await tester.pumpAndSettle();
    expect(back.hitTestable(), findsOneWidget);
    expect(hideToolbar, findsNothing);
    expect(showToolbar, findsNothing);

    await tester.tap(back);
    await tester.pumpAndSettle();
  });

  testWidgets('卡顿提示支持关闭并进入冷却期，6 秒后自动淡出，不可用提示不自动消失', (tester) async {
    final link = await _openPage(tester, ['first'], live: true);
    await tester.tap(find.text('全屏操控'));
    tester.view.physicalSize = const Size(844, 390);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final preview = link.previewInstances['first']!;
    preview.approval.complete(true);
    await tester.pumpAndSettle();

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('展开顶部工具栏'), findsOneWidget);

    preview.reportStall();
    await tester.pumpAndSettle();
    final choppy = find.text('实时画面卡顿');
    final closeNotice = find.byTooltip('关闭');
    expect(choppy, findsOneWidget);
    expect(closeNotice.hitTestable(), findsOneWidget);
    expect(tester.widget<Badge>(find.byKey(const ValueKey('controlBadge'))).isLabelVisible, isTrue);
    final collapsedNoticeTop = tester.getRect(choppy).top;

    await tester.tap(find.byTooltip('展开顶部工具栏'));
    await tester.pumpAndSettle();
    expect(tester.getRect(choppy).top, greaterThan(collapsedNoticeTop));

    await tester.tap(closeNotice);
    await tester.pumpAndSettle();
    expect(choppy, findsNothing);

    await tester.tap(find.byTooltip('收起顶部工具栏'));
    await tester.pumpAndSettle();
    expect(tester.widget<Badge>(find.byKey(const ValueKey('controlBadge'))).isLabelVisible, isTrue);

    // 冷却期内恢复并再次卡顿不再重复弹窗。
    preview.clearStall();
    await tester.pump();
    expect(tester.widget<Badge>(find.byKey(const ValueKey('controlBadge'))).isLabelVisible, isFalse);
    preview.reportStall();
    await tester.pumpAndSettle();
    expect(choppy, findsNothing);

    // 超过 60 秒冷却期后再次卡顿恢复弹出，且 6 秒后自动淡出。
    preview.clearStall();
    await tester.pump(const Duration(seconds: 61));
    preview.reportStall();
    await tester.pumpAndSettle();
    expect(choppy, findsOneWidget);

    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(choppy, findsNothing);

    // 实时画面不可用强制展开顶栏、不自动消失，且仍允许手动关闭。
    preview.reportLiveUnavailable();
    await tester.pumpAndSettle();
    expect(find.text('实时画面暂不可用'), findsOneWidget);
    expect(find.byTooltip('返回').hitTestable(), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('实时画面暂不可用'), findsOneWidget);
    await tester.tap(closeNotice);
    await tester.pumpAndSettle();
    expect(find.text('实时画面暂不可用'), findsNothing);

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
  });

  testWidgets('窄视口与减少动态效果下顶部工具栏无溢出且直接显隐', (tester) async {
    final link = await _openPage(tester, ['first'], live: true, reduceMotion: true);
    await tester.tap(find.text('全屏操控'));
    tester.view.physicalSize = const Size(270, 650);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final preview = link.previewInstances['first']!;
    preview.approval.complete(true);
    await tester.pump();

    expect(find.byTooltip('返回').hitTestable(), findsOneWidget);
    expect(find.byTooltip('收起顶部工具栏').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('收起顶部工具栏'));
    await tester.pump();
    expect(find.byTooltip('返回'), findsNothing);
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('展开顶部工具栏').hitTestable(), findsOneWidget);

    await tester.tap(find.byTooltip('展开顶部工具栏'));
    await tester.pump();
    expect(find.byTooltip('返回').hitTestable(), findsOneWidget);

    await tester.tap(find.byTooltip('结束操控'));
    await tester.pump();
    expect(find.byTooltip('收起顶部工具栏'), findsNothing);
  });

  testWidgets('系统减少动态效果时直接切换悬浮工具', (tester) async {
    final link = await _openPage(tester, ['first'], live: true, reduceMotion: true);
    await tester.tap(find.text('全屏操控'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    link.previewInstances['first']!.approval.complete(true);
    await tester.pump();
    expect(find.byTooltip('结束操控').hitTestable(), findsOneWidget);

    final selection = find.byTooltip('选择文字');
    await tester.tap(find.byTooltip('更多'));
    await tester.pump();
    expect(selection.hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('收起'));
    await tester.pump();
    expect(selection, findsNothing);

    await tester.tap(find.byTooltip('结束操控'));
    await tester.pump();
    expect(find.byTooltip('开始操控').hitTestable(), findsOneWidget);
  });

  testWidgets('中转模式展示带图标、说明与直连重试按钮的居中空状态', (tester) async {
    await _openPage(tester, ['first'], path: RemoteTransportMode.relay, theme: buildDarkTheme());

    expect(find.text('网页操控'), findsWidgets);
    expect(find.byType(EmptyView), findsOneWidget);
    expect(find.byIcon(AppIcons.cloud), findsOneWidget);
    expect(find.text('服务器中转'), findsOneWidget);
    expect(find.text(appL10n.webCrossRelayHint), findsOneWidget);
    expect(find.text('重新尝试直连'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('重新尝试直连'));
    await tester.pumpAndSettle();
    expect(find.byType(EmptyView), findsNothing);
    expect(find.text('全屏操控'), findsOneWidget);
  });
}

({List<List<Object?>> orientations, List<String> uiModes}) _captureSystemChrome() {
  final orientations = <List<Object?>>[];
  final uiModes = <String>[];
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'SystemChrome.setPreferredOrientations') {
      orientations.add(call.arguments as List<Object?>);
    } else if (call.method == 'SystemChrome.setEnabledSystemUIMode') {
      uiModes.add(call.arguments as String);
    }
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
  return (orientations: orientations, uiModes: uiModes);
}

Future<_Link> _openPage(
  WidgetTester tester,
  List<String> ids, {
  bool live = false,
  bool lockedPause = false,
  bool reduceMotion = false,
  RemoteTransportMode? path,
  ThemeData? theme,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  final link = _Link();
  addTearDown(link.close);
  final repository = DesktopRepository(link);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        desktopControllerProvider(_computer).overrideWith(() => _Desktop(repository, ids, lockedPause, path: path)),
        liveBrowserPreviewProvider.overrideWith((ref, target) {
          final preview = _Preview(repository, target, link.previews, live: live);
          link.previewInstances[target.pageId] = preview;
          ref.onDispose(preview.dispose);
          return preview;
        }),
      ],
      child: MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: const [L10n.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: L10n.supportedLocales,
        theme: theme ?? buildLightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true, disableAnimations: reduceMotion),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => openBrowserPage(context, _computer, PageTarget('browser', ids.first)),
              child: const Text('进入详情'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('进入详情'));
  await tester.pumpAndSettle();
  return link;
}

class _Desktop extends DesktopController {
  _Desktop(this.repository, this.ids, this.lockedPause, {this.path}) : super(_computer);

  @override
  final DesktopRepository repository;
  final List<String> ids;
  final bool lockedPause;
  final RemoteTransportMode? path;

  @override
  Future<void> switchTransport({required bool relay}) async {
    state = state.copyWith(path: relay ? RemoteTransportMode.relay : RemoteTransportMode.p2p);
  }

  @override
  Future<void> refreshBrowsers() async {
    (repository.link as _Link).requests.add(('browser.refresh', null));
  }

  @override
  DesktopState build() => DesktopState(
    status: LinkStatus.online,
    path: path,
    snapshot: DesktopSnapshot(
      locked: lockedPause,
      hasHarness: true,
      tasks: const [],
      attentions: lockedPause
          ? [Attention('active', null, '测试暂停', PageTarget('browser', ids.first, pauseId: 'pause'))]
          : const [],
      sessionAttentions: const [],
      browsers: [
        BrowserInstance(
          fleetId: 'browser',
          name: '测试浏览器',
          state: 'online',
          pagesReady: true,
          pages: [
            for (final id in ids) BrowserTab(id, '标签 $id', Uri.https('$id.example'), false, BrowserPageLifecycle.ready),
          ],
        ),
      ],
    ),
  );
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

  final requests = <(String, Object?)>[];
  final previews = <(String, PreviewProfile)>[];
  final previewInstances = <String, _Preview>{};

  @override
  Future<Json> call(String method, [Json input = const {}]) async {
    final page = input['pageId'];
    requests.add((method, page));
    if (method == 'preview.frames.open') return {'accepted': true};
    if (method == 'preview.frames.close') return {};
    if (method == 'attention.inspect') {
      return {
        'pause': {'pauseId': 'pause', 'reason': '测试暂停'},
      };
    }
    if (method == 'attention.respond') throw const RemoteError('desktop-locked');
    expect(method, 'browser.timeline');
    expect(input['fleetId'], 'browser');
    final createdAt = DateTime(2026, 12, 1, 13, 25).millisecondsSinceEpoch;
    return {
      'actions': [
        {
          'executionId': '$page-failed',
          'method': 'Page.screenshot',
          'purpose': '$page 失败动作',
          'status': 'failed',
          'createdAt': createdAt,
          'updatedAt': createdAt,
          'taskId': null,
          'startedAt': createdAt + 60000,
          'errorSummary': '打开截图失败',
        },
        {
          'executionId': '$page-succeeded',
          'method': 'Page.screenshot',
          'purpose': '$page 成功动作',
          'status': 'succeeded',
          'createdAt': createdAt,
          'updatedAt': createdAt,
          'taskId': null,
          'resultSummary': '已返回截图',
        },
      ],
    };
  }
}

class _Preview extends LiveBrowserPreview {
  _Preview(DesktopRepository repository, BrowserLocation target, this.previews, {required bool live})
    : _startsLive = live,
      super(target.fleetId, target.pageId) {
    attach(repository);
  }

  final bool _startsLive;
  bool _stalled = false;
  bool _liveUnavailable = false;

  @override
  bool get visible => _profile != null;

  @override
  bool get live => _startsLive && mode == PreviewMode.live;

  @override
  bool get liveUnavailable => _liveUnavailable;

  PreviewVideoStatus? _videoStatus;

  @override
  PreviewVideoStatus? get videoStatus => live ? _videoStatus : null;

  void reportVideoStatus(PreviewVideoStatus status) {
    _videoStatus = status;
    notifyListeners();
  }

  Size? displaySize;

  @override
  void updateDisplay(Size physicalSize, double refreshRate) {
    displaySize = physicalSize;
    super.updateDisplay(physicalSize, refreshRate);
  }

  @override
  bool get poorQuality => _stalled && live;

  void reportStall() {
    _stalled = true;
    notifyListeners();
  }

  void clearStall() {
    _stalled = false;
    notifyListeners();
  }

  void reportLiveUnavailable() {
    _liveUnavailable = true;
    notifyListeners();
  }

  final List<(String, PreviewProfile)> previews;
  final approval = Completer<bool>();
  final inputs = <Json>[];
  bool _changingControl = false;
  bool _controlling = false;
  PreviewProfile? _profile;

  @override
  late final PreviewFrame? frame = live
      ? PreviewFrame(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAYAAACp8Z5+AAAAEklEQVR4nGPwTt/yHxkzkC4AAAPnJlH/osXzAAAAAElFTkSuQmCC',
          ),
          DateTime(2026, 12, 2),
        )
      : null;

  @override
  bool get loading => !live;

  @override
  bool get canControl => live && _profile == PreviewProfile.fullscreen;

  @override
  bool get changingControl => _changingControl;

  @override
  bool get controlling => _controlling;

  @override
  void show(PreviewProfile profile) {
    previews.add((pageId, profile));
    _profile = profile;
    if (live) notifyListeners();
  }

  int refreshes = 0;

  @override
  void refresh() {
    refreshes++;
    super.refresh();
  }

  @override
  void selectMode(PreviewMode mode) {
    if (mode == PreviewMode.lowFrequency) _controlling = false;
    super.selectMode(mode);
  }

  @override
  Future<bool> requestControl({String? pauseId}) async {
    _changingControl = true;
    notifyListeners();
    _controlling = await approval.future;
    _changingControl = false;
    notifyListeners();
    return _controlling;
  }

  @override
  void releaseControl() {
    if (!_controlling) return;
    _controlling = false;
    notifyListeners();
  }

  @override
  int? input(Json event) {
    inputs.add(event);
    return inputs.length;
  }
}
