import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../../feel/feel.dart';
import '../../../l10n/l10n.dart';
import '../../../ui/common/app_sheet.dart';
import '../../../ui/common/brief_notice.dart';
import '../../../ui/common/segmented_pill.dart';
import '../../../ui/theme/app_icons.dart';
import '../../../ui/theme/theme.dart';
import '../../state/browser/browser_preview_controller.dart';
import '../../state/desktop_controller.dart';
import '../../desktop/browser_models.dart';
import '../common/widgets.dart' show WebCrossRefreshButton;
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

class _BrowserFullscreenState extends ConsumerState<_BrowserFullscreen> {
  LiveBrowserPreview? _preview;
  bool _selection = false;
  bool _copying = false;
  bool _autoControl = true;
  bool _keyboardOpen = false;
  bool _showVideoStatus = true;

  @override
  void initState() {
    super.initState();
    unawaited(
      SystemChrome.setPreferredOrientations(const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]),
    );
  }

  @override
  void dispose() {
    final preview = _preview;
    if (preview != null) scheduleMicrotask(() => preview.hide(PreviewProfile.fullscreen));
    unawaited(SystemChrome.setPreferredOrientations(const []));
    super.dispose();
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
          final notice = preview == null ? null : _modeNotice(copy, preview);
          final videoStatus = preview?.videoStatus;
          final showVideoStatus = preview?.live == true && _showVideoStatus;
          final keyboardAvailable = preview != null && preview.canControl && preview.controlling;
          if (!keyboardAvailable) _keyboardOpen = false;
          return Scaffold(
            resizeToAvoidBottomInset: false,
            appBar: AppBar(
              clipBehavior: Clip.none,
              title: Text(switch (status) {
                (LinkStatus.online, true) => copy.webCrossLocked,
                (LinkStatus.online, _) => previewLabel(copy, preview),
                _ => copy.webCrossOffline,
              }),
              actions: [
                if (preview?.live == true)
                  IconButton(
                    tooltip: _showVideoStatus ? copy.webCrossHideFrameRate : copy.webCrossShowFrameRate,
                    isSelected: _showVideoStatus,
                    onPressed: () => setState(() => _showVideoStatus = !_showVideoStatus),
                    icon: const Icon(Icons.speed_outlined),
                  ),
                if (keyboardAvailable)
                  IconButton(
                    tooltip: copy.webCrossKeyboard,
                    isSelected: _keyboardOpen,
                    onPressed: () => setState(() => _keyboardOpen = !_keyboardOpen),
                    icon: const Icon(AppIcons.keyboard),
                  ),
                if (preview != null) ...[
                  _FullscreenRefreshAction(visible: preview.mode != PreviewMode.live, onPressed: preview.refresh),
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: SegmentedPill<PreviewMode>(
                      expand: false,
                      height: 44,
                      segments: [
                        PillSegment(PreviewMode.live, copy.webCrossPreviewRealtimeMode),
                        PillSegment(PreviewMode.lowFrequency, copy.webCrossPreviewLowFrequencyMode),
                      ],
                      selected: preview.mode,
                      onChanged: (mode) => _selectMode(preview, mode),
                    ),
                  ),
                ],
              ],
            ),
            body: SafeArea(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _PreviewGestureSurface(
                    key: ValueKey(preview),
                    preview: preview,
                    frame: preview?.frame,
                    canControl: preview?.canControl == true,
                    selectionMode: _selection,
                    emptyLabel: previewLabel(copy, preview),
                  ),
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
                    Positioned(
                      top: 8,
                      left: 16,
                      right: 16,
                      child: Align(alignment: Alignment.topCenter, child: notice),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget? _modeNotice(L10n copy, LiveBrowserPreview preview) {
    if (!preview.poorQuality && !preview.liveUnavailable) return null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(preview.liveUnavailable ? copy.webCrossPreviewLiveUnavailable : copy.webCrossPreviewChoppy),
            if (preview.mode == PreviewMode.live)
              TextButton(
                onPressed: () => _selectMode(preview, PreviewMode.lowFrequency),
                child: Text(copy.webCrossPreviewSwitchToFrames),
              ),
            if (preview.liveUnavailable)
              TextButton(
                onPressed: preview.mode == PreviewMode.live
                    ? preview.refresh
                    : () => _selectMode(preview, PreviewMode.live),
                child: Text(copy.webCrossPreviewRetryLive),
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

class _FullscreenRefreshAction extends StatelessWidget {
  const _FullscreenRefreshAction({required this.visible, required this.onPressed});

  final bool visible;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final button = Padding(
      padding: const EdgeInsets.only(right: 8),
      child: WebCrossRefreshButton(tier: GlassTier.pill, grouped: false, onPressed: onPressed),
    );
    return TweenAnimationBuilder<double>(
      duration: AppMotion.of(context, AppMotion.standard),
      curve: AppMotion.std,
      tween: Tween(begin: visible ? 1.0 : 0.0, end: visible ? 1.0 : 0.0),
      child: button,
      builder: (context, progress, child) {
        if (progress == 0) return const SizedBox.shrink();
        if (progress == 1) return child!;
        return IgnorePointer(
          ignoring: !visible,
          child: ExcludeSemantics(
            excluding: !visible,
            child: ClipRect(
              child: Align(
                alignment: Alignment.centerRight,
                widthFactor: progress,
                child: Opacity(
                  opacity: progress,
                  child: Transform.scale(alignment: Alignment.centerRight, scale: 0.75 + 0.25 * progress, child: child),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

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
  });

  final LiveBrowserPreview? preview;
  final PreviewFrame? frame;
  final bool canControl;
  final bool selectionMode;
  final String emptyLabel;

  @override
  State<_PreviewGestureSurface> createState() => _PreviewGestureSurfaceState();
}

class _PreviewGestureSurfaceState extends State<_PreviewGestureSurface> {
  final _transform = TransformationController();
  final _pointers = <int>{};
  final _moveClock = Stopwatch();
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
    if (!_control || oldWidget.preview != widget.preview) _reset();
  }

  @override
  void dispose() {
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
    _moveClock.reset();
    _moveClock.start();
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
    if (_moveClock.elapsedMilliseconds < 32) return;
    _flushMotion(event.localPosition, point);
  }

  void _flushMotion(Offset position, Offset point) {
    _moveClock.reset();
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
