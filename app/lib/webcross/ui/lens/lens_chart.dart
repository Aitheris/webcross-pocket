import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../ui/chat/dsh_ui/dsh_ui_actions.dart';
import '../../../ui/chat/dsh_ui/dsh_ui_chart.dart';
import '../../../ui/chat/dsh_ui/dsh_ui_fullscreen.dart';
import '../../../ui/chat/dsh_ui/dsh_ui_model.dart';
import '../../../ui/chat/dsh_ui/dsh_ui_widgets.dart';

class LensChart extends StatefulWidget {
  const LensChart({super.key, required this.chart});

  final DshUiChart chart;

  @override
  State<LensChart> createState() => _LensChartState();
}

class _LensChartState extends State<LensChart> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chart = widget.chart;
    if (chart.kind == DshUiChartKind.donut || chart.categories.isEmpty) return DshUiNodeView(node: chart);
    final (left, right) = dshUiChartGutters(context, chart);
    final slot = math.max(24.0, MediaQuery.textScalerOf(context).scale(24));
    final width = left + right + chart.categories.length * slot;
    return DshUiExpandable(
      node: chart,
      child: LayoutBuilder(
        builder: (context, box) {
          if (!box.hasBoundedWidth || width <= box.maxWidth) return DshUiNodeView(node: chart);
          return DshUiPieceActions(
            node: chart,
            child: Scrollbar(
              controller: _scroll,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(bottom: 8),
                child: SizedBox(
                  width: width,
                  // As in the full-screen chart, let the viewport win drags but keep tap readouts.
                  child: MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(gestureSettings: const DeviceGestureSettings(touchSlop: double.infinity)),
                    child: DshUiChartView(chart: chart, pinned: _scroll),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
