import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../desktop/browser_models.dart';
import '../../desktop/desktop_link.dart';
import '../desktop_controller.dart';

final browserTimelineProvider = AsyncNotifierProvider.autoDispose
    .family<BrowserTimelineController, BrowserTimeline, BrowserLocation>(
      BrowserTimelineController.new,
      retry: (_, _) => null,
    );

class BrowserTimelineController extends AsyncNotifier<BrowserTimeline> {
  BrowserTimelineController(this.target);

  final BrowserLocation target;
  Timer? _refresh;
  bool _busy = false;
  bool _dirty = false;

  @override
  Future<BrowserTimeline> build() {
    final desktop = desktopControllerProvider(target.computer);
    ref.watch(desktop.select((value) => value.status));
    final scope = ref;
    _busy = true;
    _dirty = false;
    final repository = ref.read(desktop.notifier).repository;
    final subscription = repository.link.events.listen((event) {
      if (event is DesktopStateChanged && event.timelinePageId == target.pageId) _scheduleRefresh();
    });
    ref.onDispose(() {
      _refresh?.cancel();
      _refresh = null;
      unawaited(subscription.cancel());
    });
    return repository.browserTimeline(target.fleetId, target.pageId).whenComplete(() {
      if (scope.mounted) _finished();
    });
  }

  void _scheduleRefresh() {
    _refresh ??= Timer(const Duration(milliseconds: 250), () async {
      _refresh = null;
      if (!ref.mounted) return;
      if (_busy) {
        _dirty = true;
        return;
      }
      try {
        await _read();
      } on Exception {
        // Keep the last successful page available on a background failure.
      }
    });
  }

  Future<void> loadOlder() => _read(newer: false);
  Future<void> loadNewer() => _read(newer: true);

  Future<void> _read({bool? newer}) async {
    final current = state.value;
    if (current == null || _busy || state.isLoading) return;
    final after = current.nextNewerCursor ?? current.latestCursor;
    if (newer == true && after == null) return;
    if (newer == false && current.nextCursor == null) return;
    final scope = ref;
    _busy = true;
    try {
      final page = await scope
          .read(desktopControllerProvider(target.computer).notifier)
          .repository
          .browserTimeline(
            target.fleetId,
            target.pageId,
            cursor: newer == false ? current.nextCursor : null,
            afterCursor: newer == true ? after : null,
          );
      if (scope.mounted && identical(current, state.value)) {
        state = AsyncData(newer == null ? current.refresh(page) : current.append(page, newer: newer));
      }
    } finally {
      if (scope.mounted) _finished();
    }
  }

  void _finished() {
    _busy = false;
    if (_dirty) {
      _dirty = false;
      _scheduleRefresh();
    }
  }
}
