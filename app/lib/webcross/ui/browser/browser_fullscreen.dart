import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../../feel/feel.dart';
import '../../../l10n/l10n.dart';
import '../../../ui/common/app_sheet.dart';
import '../../../ui/common/brief_notice.dart';
import '../../../ui/theme/app_icons.dart';
import '../../../ui/theme/theme.dart';
import '../../state/browser/browser_preview_controller.dart';
import '../../state/desktop_controller.dart';
import '../../desktop/browser_models.dart';
import 'browser_fullscreen_bar.dart';
import 'browser_fullscreen_controls.dart';
import 'browser_keyboard_bar.dart';

Future<void> openBrowserFullscreen(BuildContext context, BrowserLocation target, {String? pauseId}) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => _BrowserFullscreen(target, pauseId: pauseId)));

class _BrowserFullscreen extends ConsumerStatefulWidget {
  const _BrowserFullscreen(this.target, {this.pauseId});

  final BrowserLocation target;
  final String? pauseId;

  @override
  ConsumerState<_BrowserFullscreen> createState() => _BrowserFullscreenState();
}

enum _NoticeKind { poorQuality, liveUnavailable }

class _BrowserFullscreenState extends ConsumerState<_BrowserFullscreen> {
  static const _autoHideDelay = Duration(seconds: 2);
  static const _manualExpandAutoHideDelay = Duration(seconds: 4);
  static const _poorQualityAutoHideDelay = Duration(seconds: 6);
  static const _poorQualityCooldown = Duration(seconds: 60);

  LiveBrowserPreview? _preview;
  bool _selection = false;
  bool _copying = false;
  bool _autoControl = true;
  bool _keyboardOpen = false;
  bool _showVideoStatus = false;
  bool _topBarExpanded = true;
  bool _wasCollapsible = false;
  Timer? _autoHideTimer;
  _NoticeKind? _activeNotice;
  bool _noticeDismissed = false;
  DateTime? _poorQualityCooldownUntil;
  Timer? _noticeAutoHideTimer;

  @override
  void initState() {
    super.initState();
    unawaited(
      SystemChrome.setPreferredOrientations(const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]),
    );
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
  }

  @override
  void dispose() {
    _autoHideTimer?.cancel();
    _noticeAutoHideTimer?.cancel();
    final preview = _preview;
    if (preview != null) scheduleMicrotask(() => preview.hide(PreviewProfile.fullscreen));
    unawaited(SystemChrome.setPreferredOrientations(const []));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  bool _canCollapseTopBar(LiveBrowserPreview? preview, LinkStatus linkStatus, bool locked) =>
      linkStatus == LinkStatus.online &&
      !locked &&
      preview != null &&
      preview.live &&
      preview.controlling &&
      !preview.liveUnavailable;

  void _resetNoticeState() {
    _noticeAutoHideTimer?.cancel();
    _noticeAutoHideTimer = null;
    _activeNotice = null;
    _noticeDismissed = false;
    _poorQualityCooldownUntil = null;
  }

  void _syncNotice(LiveBrowserPreview? preview) {
    final next = switch (preview) {
      null => null,
      _ when preview.liveUnavailable => _NoticeKind.liveUnavailable,
      _ when preview.poorQuality => _NoticeKind.poorQuality,
      _ => null,
    };
    if (next == _activeNotice) return;
    _activeNotice = next;
    _noticeAutoHideTimer?.cancel();
    _noticeAutoHideTimer = null;
    if (next == null || next == _NoticeKind.liveUnavailable) {
      _noticeDismissed = false;
      return;
    }
    final coolingDown = _poorQualityCooldownUntil != null && clock.now().isBefore(_poorQualityCooldownUntil!);
    _noticeDismissed = coolingDown;
    if (!coolingDown) {
      _noticeAutoHideTimer = Timer(_poorQualityAutoHideDelay, () {
        if (!mounted || _activeNotice != _NoticeKind.poorQuality) return;
        setState(() => _noticeDismissed = true);
      });
    }
  }

  void _dismissNotice() {
    _noticeAutoHideTimer?.cancel();
    _noticeAutoHideTimer = null;
    if (_activeNotice == _NoticeKind.poorQuality) {
      _poorQualityCooldownUntil = clock.now().add(_poorQualityCooldown);
    }
    setState(() => _noticeDismissed = true);
  }

  void _scheduleAutoHide(Duration delay) {
    _autoHideTimer?.cancel();
    _autoHideTimer = Timer(delay, () {
      if (!mounted || !_wasCollapsible) return;
      setState(() => _topBarExpanded = false);
    });
  }

  void _expandTopBar() {
    if (!_wasCollapsible) return;
    setState(() => _topBarExpanded = true);
    _scheduleAutoHide(_manualExpandAutoHideDelay);
  }

  void _collapseTopBar() {
    _autoHideTimer?.cancel();
    _autoHideTimer = null;
    setState(() => _topBarExpanded = false);
  }

  void _noteTopBarInteraction() {
    if (_wasCollapsible && _topBarExpanded) {
      _scheduleAutoHide(_manualExpandAutoHideDelay);
    }
  }

  void _onSurfaceInteract() {
    if (!_wasCollapsible || !_topBarExpanded) return;
    _autoHideTimer?.cancel();
    _autoHideTimer = null;
    setState(() => _topBarExpanded = false);
  }

  void _maybeAutoControl(LiveBrowserPreview preview) {
    if (!_autoControl ||
        preview.mode != PreviewMode.live ||
        !preview.canControl ||
        preview.controlling ||
        preview.changingControl) {
      return;
    }
    _autoControl = false;
    unawaited(_control(preview));
  }

  Future<void> _control(LiveBrowserPreview preview) async {
    if (preview.controlling) {
      preview.releaseControl();
      return;
    }
    final approved = await preview.requestControl(pauseId: widget.pauseId);
    if (!approved && mounted) showBriefNotice(context, context.l10n.webCrossControlUnavailable);
  }

  Future<void> _copy(LiveBrowserPreview preview) async {
    setState(() => _copying = true);
    try {
      final text = await preview.copySelection();
      if (!mounted || _preview != preview || !preview.controlling) return;
      if (text != null && text.isNotEmpty) await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        final copy = context.l10n;
        showBriefNotice(
          context,
          text == null ? copy.webCrossCopyUnavailable : (text.isEmpty ? copy.webCrossNoSelection : copy.webCrossCopied),
        );
      }
    } on PlatformException {
      if (mounted) showBriefNotice(context, context.l10n.webCrossCopyUnavailable);
    } finally {
      if (mounted) setState(() => _copying = false);
    }
  }

  Future<void> _paste(LiveBrowserPreview preview) async {
    try {
      final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (mounted && text != null && text.isNotEmpty) _send(preview, text);
    } on PlatformException {
      if (mounted) showBriefNotice(context, context.l10n.webCrossPasteUnavailable);
    }
  }

  void _send(LiveBrowserPreview preview, String text) {
    if (_preview != preview || !preview.controlling) return;
    if (text.length > LiveBrowserPreview.textInputLimit || preview.input({'type': 'text', 'text': text}) == null) {
      showBriefNotice(context, context.l10n.webCrossPasteUnavailable);
    }
  }

  Future<void> _keyboard(LiveBrowserPreview preview) async {
    final text = await showAppSheet<String>(context, isScrollControlled: true, builder: (_) => const _Keyboard());
    if (mounted && text != null && text.isNotEmpty) _send(preview, text);
  }

  void _selectMode(LiveBrowserPreview preview, PreviewMode mode) {
    void select() {
      if (!mounted || _preview != preview) return;
      setState(() {
        _selection = false;
        if (mode == PreviewMode.lowFrequency) _autoControl = false;
      });
      preview.selectMode(mode);
    }

    if (mode == PreviewMode.lowFrequency && preview.controlling) {
      final copy = context.l10n;
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(copy.webCrossPreviewEndControlHint),
            action: SnackBarAction(label: copy.webCrossPreviewSwitchToFrames, onPressed: select),
            persist: false,
          ),
        );
      return;
    }
    select();
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final target = ref.watch(liveBrowserPreviewProvider(widget.target));
    // A modal keyboard sheet still shows the controlled page underneath.
    final preview = TickerMode.of(context) ? target : null;
    if (_preview != preview) {
      final previous = _preview;
      if (previous != null) {
        _autoControl = false;
        scheduleMicrotask(() => previous.hide(PreviewProfile.fullscreen));
      }
      _preview = preview;
      _selection = false;
      _keyboardOpen = false;
      _resetNoticeState();
      if (preview != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _preview != preview) return;
          preview.show(PreviewProfile.fullscreen);
          _maybeAutoControl(preview);
        });
      }
    }
    final status = ref.watch(
      desktopControllerProvider(widget.target.computer).select((state) => (state.status, state.snapshot?.locked)),
    );

    return PopScope<void>(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) preview?.releaseControl();
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([preview]),
        builder: (context, _) {
          if (preview != null &&
              _autoControl &&
              preview.mode == PreviewMode.live &&
              preview.canControl &&
              !preview.controlling &&
              !preview.changingControl) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _preview == preview) _maybeAutoControl(preview);
            });
          }
          _syncNotice(preview);
          final notice = preview == null || _activeNotice == null || _noticeDismissed
              ? null
              : _modeNotice(copy, preview);
          final videoStatus = preview?.videoStatus;
          final showVideoStatus = preview?.live == true && _showVideoStatus;
          final keyboardAvailable = preview != null && preview.canControl && preview.controlling;
          if (!keyboardAvailable) _keyboardOpen = false;
          final canCollapse = _canCollapseTopBar(preview, status.$1, status.$2 == true);
          if (canCollapse != _wasCollapsible) {
            _wasCollapsible = canCollapse;
            if (canCollapse) {
              _scheduleAutoHide(_autoHideDelay);
            } else {
              _autoHideTimer?.cancel();
              _autoHideTimer = null;
              _topBarExpanded = true;
            }
          }
          final topBarExpanded = _topBarExpanded || !canCollapse;
          final statusLabel = switch (status) {
            (LinkStatus.online, true) => copy.webCrossLocked,
            (LinkStatus.online, _) => canCollapse ? null : previewLabel(copy, preview),
            _ => copy.webCrossOffline,
          };
          return Scaffold(
            resizeToAvoidBottomInset: false,
            body: Stack(
              fit: StackFit.expand,
              children: [
                _PreviewGestureSurface(
                  key: ValueKey(preview),
                  preview: preview,
                  frame: preview?.frame,
                  canControl: preview?.canControl == true,
                  selectionMode: _selection,
                  emptyLabel: previewLabel(copy, preview),
                  onInteract: _onSurfaceInteract,
                ),
                SafeArea(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (showVideoStatus)
                        Positioned(
                          left: 8,
                          bottom: 8,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                child: Text(
                                  copy.webCrossPreviewReceivedRate(videoStatus?.receivedFrameRate?.toString() ?? '—'),
                                  style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.white70),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (preview != null)
                        BrowserFullscreenControls(
                          key: ObjectKey(preview),
                          available: preview.canControl,
                          controlling: preview.controlling,
                          requestingControl: preview.changingControl,
                          selectionMode: _selection,
                          qualityWarning: preview.poorQuality,
                          onText: () => _keyboard(preview),
                          onToggleKeys: () => setState(() => _keyboardOpen = !_keyboardOpen),
                          keysOpen: _keyboardOpen,
                          onShowToolbar: canCollapse ? _expandTopBar : null,
                          onControl: () => _control(preview),
                          onSelectText: () => setState(() => _selection = !_selection),
                          onCopy: _copying ? null : () => _copy(preview),
                          onPaste: () => _paste(preview),
                          buildOverlay: (dockBounds) => BrowserKeyboardOverlay(
                            visible: keyboardAvailable && _keyboardOpen,
                            showVideoStatus: showVideoStatus,
                            dockBounds: dockBounds,
                            onKey: (key) {
                              if (!preview.pressKey(key)) showBriefNotice(context, copy.webCrossKeyUnavailable);
                            },
                            onText: () => _keyboard(preview),
                          ),
                        ),
                      if (notice != null)
                        AnimatedPositioned(
                          duration: AppMotion.of(context, AppMotion.standard),
                          curve: AppMotion.std,
                          top: topBarExpanded ? 52 : 30,
                          left: 16,
                          right: 16,
                          child: Align(alignment: Alignment.topCenter, child: notice),
                        ),
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: BrowserFullscreenBar(
                          expanded: topBarExpanded,
                          canCollapse: canCollapse,
                          statusLabel: statusLabel,
                          showFrameRateToggle: preview?.live == true,
                          showVideoStatus: _showVideoStatus,
                          mode: preview?.mode,
                          onBack: () => Navigator.of(context).maybePop(),
                          onToggleVideoStatus: () => setState(() => _showVideoStatus = !_showVideoStatus),
                          onRefresh: () => preview?.refresh(),
                          onSelectMode: (mode) {
                            if (preview != null) _selectMode(preview, mode);
                          },
                          onCollapse: _collapseTopBar,
                          onBarInteraction: _noteTopBarInteraction,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _modeNotice(L10n copy, LiveBrowserPreview preview) {
    final colors = Theme.of(context).colorScheme;
    final actionStyle = TextButton.styleFrom(
      minimumSize: Size.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      visualDensity: VisualDensity.compact,
    );
    return GlassSurface(
      tier: GlassTier.chrome,
      stadium: true,
      padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(AppIcons.warning, size: 16, color: DshColors.of(context).warning),
            const SizedBox(width: 6),
            Text(
              preview.liveUnavailable ? copy.webCrossPreviewLiveUnavailable : copy.webCrossPreviewChoppy,
              style: Theme.of(context).textTheme.labelMedium,
            ),
            if (preview.mode == PreviewMode.live)
              TextButton(
                style: actionStyle,
                onPressed: () => _selectMode(preview, PreviewMode.lowFrequency),
                child: Text(copy.webCrossPreviewSwitchToFrames),
              ),
            if (preview.liveUnavailable)
              TextButton(
                style: actionStyle,
                onPressed: preview.mode == PreviewMode.live
                    ? preview.refresh
                    : () => _selectMode(preview, PreviewMode.live),
                child: Text(copy.webCrossPreviewRetryLive),
              ),
            IconButton(
              tooltip: copy.commonClose,
              onPressed: _dismissNotice,
              style: IconButton.styleFrom(
                fixedSize: const Size.square(28),
                minimumSize: const Size.square(28),
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.standard,
                foregroundColor: colors.onSurfaceVariant,
              ),
              icon: const Icon(AppIcons.close, size: 15),
            ),
          ],
        ),
      ),
    );
  }
}

String previewLabel(L10n copy, LiveBrowserPreview? preview) => switch (preview) {
  final current? when current.live => copy.webCrossPreviewLive,
  final current? when current.connectingLive => copy.webCrossPreviewWaiting,
  final current? when current.lowFrequency => copy.webCrossPreviewFrames,
  final current? when current.frame != null => copy.webCrossPreviewStill,
  final current? when current.loading => copy.webCrossPreviewWaiting,
  _ => copy.webCrossPreviewUnavailable,
};

class _Keyboard extends StatefulWidget {
  const _Keyboard();

  @override
  State<_Keyboard> createState() => _KeyboardState();
}

class _KeyboardState extends State<_Keyboard> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.value;
    if (value.composing.isValid && !value.composing.isCollapsed) return;
    Navigator.of(context).pop(value.text);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 12),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader(context.l10n.webCrossEnterText),
            TextField(
              controller: _controller,
              autofocus: true,
              maxLength: LiveBrowserPreview.textInputLimit,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _submit(),
            ),
            FilledButton(onPressed: _submit, child: Text(context.l10n.commonSend)),
          ],
        ),
      ),
    ),
  );
}

class _PreviewGestureSurface extends StatefulWidget {
  const _PreviewGestureSurface({
    super.key,
    this.preview,
    this.frame,
    required this.canControl,
    required this.selectionMode,
    required this.emptyLabel,
    this.onInteract,
  });

  final LiveBrowserPreview? preview;
  final PreviewFrame? frame;
  final bool canControl;
  final bool selectionMode;
  final String emptyLabel;
  final VoidCallback? onInteract;

  @override
  State<_PreviewGestureSurface> createState() => _PreviewGestureSurfaceState();
}

class _PreviewGestureSurfaceState extends State<_PreviewGestureSurface> {
  final _transform = TransformationController();
  final _pointers = <int>{};
  Timer? _hold;
  Offset? _origin;
  Offset? _sent;
  Rect _picture = Rect.zero;
  bool _armed = false;
  bool _drag = false;
  bool _scroll = false;

  bool get _control => widget.canControl && widget.preview?.controlling == true;

  @override
  void didUpdateWidget(covariant _PreviewGestureSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_control || oldWidget.preview != widget.preview) {
      if (_scroll) oldWidget.preview?.endScroll(cancelled: true);
      _reset();
    }
  }

  @override
  void dispose() {
    if (_scroll) widget.preview?.endScroll(cancelled: true);
    _hold?.cancel();
    _transform.dispose();
    super.dispose();
  }

  Offset? _point(Offset local) {
    final scene = _transform.toScene(local);
    if (!_picture.contains(scene)) return null;
    return Offset((scene.dx - _picture.left) / _picture.width, (scene.dy - _picture.top) / _picture.height);
  }

  void _send(String type, Offset point, {Offset? delta}) {
    if (!_control) return;
    widget.preview!.input({
      'type': type,
      if (type == 'down' && widget.selectionMode) 'intent': 'selection',
      'x': point.dx,
      'y': point.dy,
      if (delta != null) 'dx': delta.dx.clamp(-1.0, 1.0),
      if (delta != null) 'dy': delta.dy.clamp(-1.0, 1.0),
    });
  }

  void _onDown(PointerDownEvent event) {
    // 保留苹果手机的返回手势区域。
    if (Theme.of(context).platform == TargetPlatform.iOS && event.localPosition.dx < 24) {
      return;
    }
    _pointers.add(event.pointer);
    if (_pointers.length > 1) {
      _cancel();
      setState(() {});
      return;
    }
    if (!_control || _point(event.localPosition) == null) return;
    _origin = event.localPosition;
    _sent = event.localPosition;
    widget.onInteract?.call();
    _hold = Timer(const Duration(milliseconds: 450), () {
      if (!_control || _pointers.length != 1) return;
      _armed = true;
      if (widget.selectionMode) Feel.tick();
    });
  }

  void _onMove(PointerMoveEvent event) {
    final start = _origin;
    if (!_control || start == null || _pointers.length != 1 || !_pointers.contains(event.pointer)) {
      return;
    }
    final point = _point(event.localPosition);
    if (point == null) {
      _cancel();
      return;
    }
    if (!_drag && !_scroll && (event.localPosition - start).distance < 9) {
      return;
    }
    _hold?.cancel();
    if (_armed && !_drag) {
      final origin = _point(start);
      if (origin == null) return;
      _drag = true;
      _send('down', origin);
    }
    if (!_drag) _scroll = true;
    _flushMotion(event.localPosition, point);
  }

  void _flushMotion(Offset position, Offset point) {
    if (_drag) {
      _send('move', point);
    } else if (_scroll && _sent != null) {
      final from = _point(_sent!);
      if (from != null) _send('scroll', point, delta: from - point);
    }
    _sent = position;
  }

  void _onUp(PointerUpEvent event) {
    if (!_pointers.contains(event.pointer)) return;
    if (_control && _pointers.length == 1 && _origin != null) {
      final point = _point(event.localPosition);
      if (point == null) {
        _cancel();
      } else if (_drag || _scroll) {
        _flushMotion(event.localPosition, point);
        if (_drag) _send('up', point);
        if (_scroll) widget.preview?.endScroll(cancelled: false);
      } else if (!_armed) {
        _send('tap', point);
      }
    }
    _reset();
    final hadMultiple = _pointers.length > 1;
    _pointers.remove(event.pointer);
    if (hadMultiple) setState(() {});
  }

  void _cancel() {
    if (_drag) widget.preview?.input({'type': 'cancel'});
    if (_scroll) widget.preview?.endScroll(cancelled: true);
    _reset();
  }

  void _reset() {
    _hold?.cancel();
    _origin = null;
    _sent = null;
    _armed = false;
    _drag = false;
    _scroll = false;
  }

  @override
  Widget build(BuildContext context) {
    final renderer = widget.preview?.renderer;
    final frame = widget.frame;
    if (renderer == null && frame == null) {
      return Center(child: Text(widget.emptyLabel));
    }
    Widget surface() => LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final value = renderer?.value;
        final source = value != null && value.width > 0 && value.height > 0 ? Size(value.aspectRatio, 1) : size;
        final fit = applyBoxFit(BoxFit.contain, source, size).destination;
        final picture = Alignment.center.inscribe(fit, Offset.zero & size);
        final view = View.of(context);
        widget.preview?.updateDisplay(fit * view.devicePixelRatio, view.display.refreshRate);
        if (_picture != picture && _origin != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _cancel();
          });
        }
        _picture = picture;
        return Listener(
          onPointerDown: _onDown,
          onPointerMove: _onMove,
          onPointerUp: _onUp,
          onPointerCancel: (event) {
            if (!_pointers.remove(event.pointer)) return;
            _cancel();
            setState(() {});
          },
          child: InteractiveViewer(
            transformationController: _transform,
            panEnabled: !_control || _pointers.length > 1,
            maxScale: 5,
            child: SizedBox.fromSize(
              size: size,
              child: Center(
                child: SizedBox.fromSize(
                  size: fit,
                  child: renderer != null
                      ? RTCVideoView(renderer)
                      : PreviewStill(frame!, onDecoded: () => widget.preview?.frameDisplayed(frame)),
                ),
              ),
            ),
          ),
        );
      },
    );
    return renderer == null
        ? surface()
        : ValueListenableBuilder(valueListenable: renderer, builder: (_, _, _) => surface());
  }
}

class PreviewStill extends StatelessWidget {
  const PreviewStill(this.frame, {super.key, required this.onDecoded});

  final PreviewFrame frame;
  final VoidCallback onDecoded;

  @override
  Widget build(BuildContext context) => Image.memory(
    frame.jpeg,
    fit: BoxFit.contain,
    gaplessPlayback: true,
    frameBuilder: (context, child, index, _) {
      if (index != null) WidgetsBinding.instance.addPostFrameCallback((_) => onDecoded());
      return child;
    },
  );
}
