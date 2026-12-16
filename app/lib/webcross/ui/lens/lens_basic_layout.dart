import 'dart:math' as math;

import 'package:a2ui_core/a2ui_core.dart' hide Action;
import 'package:a2ui_flutter/a2ui_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../feel/feel.dart';
import '../../../l10n/l10n.dart';
import '../../../ui/chat/dsh_ui/dsh_ui_style.dart';
import '../../../ui/theme/app_icons.dart';
import '../../../ui/theme/theme.dart';
import 'lens_theme.dart';

class _LayoutDepth extends InheritedWidget {
  const _LayoutDepth({required this.depth, required super.child});

  final int depth;

  static int of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_LayoutDepth>()?.depth ?? 0;

  @override
  bool updateShouldNotify(_LayoutDepth oldWidget) => oldWidget.depth != depth;
}

Widget buildLensCard(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final child = props.child('child');
  final content = child == null ? const SizedBox.shrink() : buildChild(child);
  final depth = LensCardScope.depthOf(context);
  final scoped = LensCardScope(
    depth: depth + 1,
    child: _LayoutDepth(depth: 0, child: content),
  );
  if (depth > 0) {
    // Nested cards become quiet recessed wells rather than glass-inside-glass.
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: lensWellColor(context),
        shape: Squircle.border(
          DshUiMetrics.wellRadius,
          side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.45), width: 0.5),
        ),
      ),
      child: Padding(padding: const EdgeInsets.all(12), child: scoped),
    );
  }
  if (lensSurfaces(context) == null) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.surfaceContainerLow,
        shape: AppShape.outlined(colors.outlineVariant, radius: AppShape.lg, width: 0.5),
      ),
      child: Padding(padding: const EdgeInsets.all(DshUiMetrics.cardPadding), child: scoped),
    );
  }
  return GlassSurface(
    tier: GlassTier.card,
    borderRadius: AppShape.radiusLg,
    padding: const EdgeInsets.all(DshUiMetrics.cardPadding),
    child: scoped,
  );
}

Widget buildLensColumn(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final layoutDepth = _LayoutDepth.of(context);
  final gap = layoutDepth == 0 ? DshUiMetrics.gap : DshUiMetrics.rowGap;
  return _LayoutDepth(
    depth: layoutDepth + 1,
    child: _flexContainer(Axis.vertical, props, gap: gap),
  );
}

Widget buildLensRow(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final layoutDepth = _LayoutDepth.of(context);
  return _LayoutDepth(
    depth: layoutDepth + 1,
    child: _flexContainer(Axis.horizontal, props, gap: DshUiMetrics.rowGap),
  );
}

Widget buildLensList(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final direction = props.string('direction') == 'horizontal' ? Axis.horizontal : Axis.vertical;
  final layoutDepth = _LayoutDepth.of(context);
  return SingleChildScrollView(
    scrollDirection: direction,
    primary: false,
    child: _LayoutDepth(
      depth: layoutDepth + 1,
      child: _flexContainer(direction, props, gap: DshUiMetrics.rowGap),
    ),
  );
}

Widget buildLensDivider(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final color = lensHairlineColor(context);
  return props.string('axis') == 'vertical'
      ? LimitedBox(maxHeight: 24, child: VerticalDivider(width: 1, thickness: 0.5, color: color))
      : Divider(height: 1, thickness: 0.5, color: color);
}

typedef _LensTab = ({String title, ComponentNode<ComponentImplementation>? child});

Widget buildLensTabs(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final tabs = <_LensTab>[
    for (final item in props.list('tabs'))
      if (item is Map<String, Object?>)
        (
          title: ComponentProps.asString(item['title']) ?? '',
          child: switch (item['child']) {
            final ComponentNode<ComponentImplementation> child => child,
            _ => null,
          },
        ),
  ];
  if (tabs.isEmpty) return const SizedBox.shrink();
  return DefaultTabController(
    length: tabs.length,
    child: _LensTabs(tabs: tabs, buildChild: buildChild),
  );
}

class _LensTabs extends StatelessWidget {
  const _LensTabs({required this.tabs, required this.buildChild});

  final List<_LensTab> tabs;
  final ChildWidgetBuilder buildChild;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final controller = DefaultTabController.of(context);
    final selected = ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final child = tabs[controller.index].child;
        return child == null ? const SizedBox.shrink() : buildChild(child);
      },
    );
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: constraints.hasBoundedWidth ? CrossAxisAlignment.stretch : CrossAxisAlignment.start,
        spacing: DshUiMetrics.rowGap,
        children: [
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            indicatorColor: colors.primary,
            indicatorWeight: 2.5,
            indicatorSize: TabBarIndicatorSize.label,
            dividerColor: colors.outlineVariant,
            dividerHeight: 0.5,
            labelColor: colors.primary,
            unselectedLabelColor: colors.onSurfaceVariant,
            labelStyle: theme.textTheme.labelLarge,
            unselectedLabelStyle: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w500),
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            splashFactory: NoSplash.splashFactory,
            tabs: [for (final tab in tabs) Tab(text: tab.title)],
          ),
          Flexible(flex: constraints.hasBoundedHeight ? 1 : 0, fit: FlexFit.tight, child: selected),
        ],
      ),
    );
  }
}

Widget buildLensModal(
  BuildContext context,
  ComponentNode<ComponentImplementation> node,
  ComponentProps props,
  ChildWidgetBuilder buildChild,
) {
  final trigger = props.child('trigger');
  if (trigger == null) return const SizedBox.shrink();
  return _LensModal(trigger: trigger, content: props.child('content'), buildChild: buildChild);
}

class _LensModal extends StatefulWidget {
  const _LensModal({required this.trigger, required this.content, required this.buildChild});

  final ComponentNode<ComponentImplementation> trigger;
  final ComponentNode<ComponentImplementation>? content;
  final ChildWidgetBuilder buildChild;

  @override
  State<_LensModal> createState() => _LensModalState();
}

class _LensModalState extends State<_LensModal> with WidgetsBindingObserver {
  static final List<_LensModalState> _opened = [];

  final _overlay = OverlayPortalController(debugLabel: 'LensModal');
  final _sheetFocus = FocusScopeNode(debugLabel: 'LensModal sheet');
  final _bodyKey = GlobalKey(debugLabel: 'LensModal body');
  final _triggerFocus = FocusNode(debugLabel: 'LensModal trigger', canRequestFocus: false, skipTraversal: true);
  FocusNode? _returnFocus;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeMetrics() {
    if (_overlay.isShowing) setState(() {});
  }

  void _open() {
    if (_overlay.isShowing) return;
    if (!ComponentProps(widget.trigger.props.peek()).isValid) return;
    Feel.tap();
    _returnFocus = FocusManager.instance.primaryFocus;
    _overlay.show();
    _opened.add(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _overlay.isShowing) _sheetFocus.requestFocus();
    });
  }

  void _onSemanticsTap() {
    for (final node in _triggerFocus.descendants) {
      final ctx = node.context;
      if (node.canRequestFocus && ctx != null) {
        Actions.maybeInvoke(ctx, const ActivateIntent());
        break;
      }
    }
    _open();
  }

  void _close() {
    if (!_overlay.isShowing) return;
    _overlay.hide();
    _opened.remove(this);
    final returnFocus = _returnFocus;
    _returnFocus = null;
    if (returnFocus?.context?.mounted ?? false) returnFocus!.requestFocus();
  }

  @override
  void dispose() {
    _opened.remove(this);
    WidgetsBinding.instance.removeObserver(this);
    _sheetFocus.dispose();
    _triggerFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal(
      controller: _overlay,
      overlayChildBuilder: _buildOverlay,
      child: Focus(
        focusNode: _triggerFocus,
        includeSemantics: false,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.enter || event.logicalKey == LogicalKeyboardKey.space)) {
            _open();
          }
          return KeyEventResult.ignored;
        },
        child: MergeSemantics(
          child: Semantics(
            onTap: _onSemanticsTap,
            child: Semantics(
              blockUserActions: true,
              child: RawGestureDetector(
                behavior: HitTestBehavior.translucent,
                gestures: {
                  _SimultaneousTap: GestureRecognizerFactoryWithHandlers<_SimultaneousTap>(
                    _SimultaneousTap.new,
                    (recognizer) => recognizer.onTap = _open,
                  ),
                },
                child: widget.buildChild(widget.trigger),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverlay(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final surfaces = lensSurfaces(context);
    final localizations = MaterialLocalizations.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 600;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final height = MediaQuery.sizeOf(context).height;
    final content = widget.content;
    final body = Column(
      key: _bodyKey,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, wide ? 12 : 8, 8, 4),
          child: Row(
            children: [
              const Spacer(),
              IconButton(
                tooltip: context.l10n.commonClose,
                onPressed: _close,
                icon: Icon(AppIcons.close, size: 20, color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            primary: false,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: content == null ? null : widget.buildChild(content),
          ),
        ),
      ],
    );

    Widget scope(Widget child) => FocusScope(
      node: _sheetFocus,
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        explicitChildNodes: true,
        label: wide ? localizations.dialogLabel : localizations.bottomSheetLabel,
        child: child,
      ),
    );

    final barrierColor = surfaces?.scrim ?? theme.bottomSheetTheme.modalBarrierColor ?? Colors.black54;
    final sheetBody = SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: colors.onSurfaceVariant.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Flexible(child: body),
        ],
      ),
    );

    return Actions(
      actions: <Type, Action<Intent>>{DismissIntent: CallbackAction<DismissIntent>(onInvoke: (_) => _close())},
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && identical(_opened.lastOrNull, this)) _close();
        },
        child: Stack(
          children: [
            Positioned.fill(
              child: BlockSemantics(
                child: ModalBarrier(
                  color: barrierColor,
                  onDismiss: _close,
                  semanticsLabel: localizations.modalBarrierDismissLabel,
                ),
              ),
            ),
            if (wide)
              Dialog(constraints: const BoxConstraints(minWidth: 280, maxWidth: 560), child: scope(body))
            else
              Padding(
                padding: EdgeInsets.only(bottom: keyboard),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: math.max(0, height - keyboard) * 0.9),
                    child: scope(
                      surfaces == null
                          ? Material(
                              color: colors.surfaceContainerLow,
                              shape: AppShape.sheet,
                              clipBehavior: Clip.antiAlias,
                              child: sheetBody,
                            )
                          : GlassSurface(
                              tier: GlassTier.sheet,
                              borderRadius: BorderRadius.vertical(top: Radius.circular(AppShape.xl)),
                              child: Material(type: MaterialType.transparency, child: sheetBody),
                            ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SimultaneousTap extends TapGestureRecognizer {
  @override
  void rejectGesture(int pointer) {
    if (state == GestureRecognizerState.ready) {
      acceptGesture(pointer);
    } else {
      super.rejectGesture(pointer);
    }
  }
}

// ───────────────────────── Flex container ─────────────────────────

MainAxisAlignment _justifyOf(String? justify) =>
    MainAxisAlignment.values.asNameMap()[justify] ?? MainAxisAlignment.start;

CrossAxisAlignment _alignOf(String? align) => switch (align) {
  'start' => CrossAxisAlignment.start,
  'center' => CrossAxisAlignment.center,
  'end' => CrossAxisAlignment.end,
  _ => CrossAxisAlignment.stretch,
};

Widget _flexContainer(Axis direction, ComponentProps props, {required double gap}) => _LensFlexContainer(
  direction: direction,
  justify: _justifyOf(props.string('justify')),
  align: _alignOf(props.string('align')),
  children: props.children('children'),
  gap: gap,
);

int _flexOf(ComponentProps props) {
  final weight = props.number('weight') ?? 0;
  return weight > 0 ? math.max(1, (math.min(weight, 10000) * 100).round()) : 0;
}

bool _ownWidth(String type, ComponentProps props) => switch (type) {
  'Icon' || 'Button' || 'CheckBox' || 'Badge' => true,
  'Image' => const {'icon', 'avatar'}.contains(props.string('variant')),
  _ => false,
};

(int, bool) _slotOf(ComponentNode<ComponentImplementation> child) {
  if (child.isPlaceholder) return (0, false);
  final props = ComponentProps(child.props.peek());
  return (_flexOf(props), _ownWidth(child.type, props));
}

class _LensFlexContainer extends StatefulWidget {
  const _LensFlexContainer({
    required this.direction,
    required this.justify,
    required this.align,
    required this.children,
    required this.gap,
  });

  final Axis direction;
  final MainAxisAlignment justify;
  final CrossAxisAlignment align;
  final List<ComponentNode<ComponentImplementation>> children;
  final double gap;

  @override
  State<_LensFlexContainer> createState() => _LensFlexContainerState();
}

class _LensFlexContainerState extends State<_LensFlexContainer> {
  List<void Function()> _unsubscribes = const [];
  List<ComponentNode<ComponentImplementation>> _shown = const [];
  List<(int, bool)> _slots = const [];

  void _subscribe() {
    _unsubscribes = [
      for (final child in widget.children)
        _listenAfterFirst(child.props, () {
          if (!listEquals(_shown.map(_slotOf).toList(), _slots) && mounted) {
            setState(() {});
          }
        }),
    ];
  }

  void Function() _listenAfterFirst(ReadonlySignal<Object?> signal, VoidCallback onChange) {
    var initial = true;
    return signal.subscribe((_) {
      if (initial) {
        initial = false;
        return;
      }
      onChange();
    });
  }

  void _unsubscribe() {
    for (final unsubscribe in _unsubscribes) {
      unsubscribe();
    }
  }

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void didUpdateWidget(_LensFlexContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.children, widget.children)) {
      _unsubscribe();
      _subscribe();
    }
  }

  @override
  void dispose() {
    _unsubscribe();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final horizontal = widget.direction == Axis.horizontal;
    final children = <ComponentNode<ComponentImplementation>>[];
    final built = <Widget>[];
    for (final child in widget.children) {
      if (buildChildOrNull(context, child) case final view?) {
        children.add(child);
        built.add(view);
      }
    }
    _shown = children;
    final slots = _slots = children.map(_slotOf).toList();
    final weighted = slots.any((slot) => slot.$1 > 0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final (mainBounded, crossBounded) = horizontal
            ? (constraints.hasBoundedWidth, constraints.hasBoundedHeight)
            : (constraints.hasBoundedHeight, constraints.hasBoundedWidth);
        if (horizontal && mainBounded && children.length > 1 && children.every((child) => child.type == 'Stat')) {
          final minWidth = MediaQuery.textScalerOf(context).scale(132);
          final capacity = ((constraints.maxWidth + widget.gap) / (minWidth + widget.gap)).floor();
          final columns = capacity.clamp(1, children.length);
          final rows = (children.length / columns).ceil();
          final perRow = (children.length / rows).ceil();
          final width = (constraints.maxWidth - widget.gap * (perRow - 1)) / perRow;
          return Wrap(
            spacing: widget.gap,
            runSpacing: widget.gap,
            children: [
              for (var i = 0; i < built.length; i++)
                SizedBox(key: NodeKey(children[i].instanceId), width: width, child: built[i]),
            ],
          );
        }
        final gaps = widget.gap * math.max(0, children.length - 1);
        final width = math.max(0.0, constraints.maxWidth - gaps);
        final share = horizontal && mainBounded && children.isNotEmpty ? width / children.length : double.infinity;

        Widget item(int i) {
          final (flex, ownWidth) = slots[i];
          final factor = !mainBounded
              ? 0
              : horizontal && !weighted
              ? (ownWidth ? 0 : 1)
              : flex;
          return KeyedSubtree(
            key: NodeKey(children[i].instanceId),
            child: Flexible(
              flex: factor,
              fit: flex > 0 ? FlexFit.tight : FlexFit.loose,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: horizontal && factor == 0 ? share : double.infinity),
                child: built[i],
              ),
            ),
          );
        }

        return Flex(
          direction: widget.direction,
          mainAxisSize: mainBounded && widget.justify != MainAxisAlignment.start ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: widget.justify,
          crossAxisAlignment: crossBounded || widget.align != CrossAxisAlignment.stretch
              ? widget.align
              : CrossAxisAlignment.start,
          spacing: widget.gap,
          children: [for (var i = 0; i < children.length; i++) item(i)],
        );
      },
    );
  }
}
