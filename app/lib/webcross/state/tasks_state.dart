import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../account/account_models.dart';
import '../desktop/task_models.dart';
import 'desktop_controller.dart';

typedef TaskLocation = ({Computer computer, String id, String locale});

final taskTimelineProvider = AsyncNotifierProvider.autoDispose
    .family<TaskTimelineController, TaskTimeline, TaskLocation>(TaskTimelineController.new, retry: (_, _) => null);

class TaskTimelineController extends AsyncNotifier<TaskTimeline> {
  TaskTimelineController(this.target);

  final TaskLocation target;
  bool _paging = false;

  @override
  Future<TaskTimeline> build() async {
    final provider = desktopControllerProvider(target.computer);
    ref.watch(provider.select((value) => value.status));
    final repository = ref.read(provider.notifier).repository;
    return target.id.startsWith('dsh-')
        ? repository.taskExecutionPage(target.id, locale: target.locale)
        : repository.taskTimeline(target.id, locale: target.locale);
  }

  Future<void> loadOlder() async {
    final current = state.value;
    if (current == null || _paging) return;
    final paging = current.execution;
    final cursor = current.nextCursor;
    if (paging == null ? cursor == null : paging.page >= paging.totalPages) {
      return;
    }
    _paging = true;
    try {
      final repository = ref.read(desktopControllerProvider(target.computer).notifier).repository;
      final older = await (paging == null
          ? repository.taskTimeline(target.id, cursor: cursor, locale: target.locale)
          : repository.taskExecutionPage(
              target.id,
              page: paging.page + 1,
              snapshot: paging.snapshot,
              locale: target.locale,
            ));
      if (!ref.mounted || !identical(state.value, current)) return;
      state = AsyncData(current.append(older));
    } finally {
      _paging = false;
    }
  }

  Future<TaskTimeline> loadGroupPage(int parentId, int page, int snapshot) => ref
      .read(desktopControllerProvider(target.computer).notifier)
      .repository
      .taskExecutionPage(target.id, locale: target.locale, parentId: parentId, page: page, snapshot: snapshot);
}

final taskFilesProvider = AsyncNotifierProvider.autoDispose.family<TaskFilesController, TaskFilesPage, TaskLocation>(
  TaskFilesController.new,
  retry: (_, _) => null,
);

class TaskFilesController extends AsyncNotifier<TaskFilesPage> {
  TaskFilesController(this.target);

  final TaskLocation target;
  bool _paging = false;

  @override
  Future<TaskFilesPage> build() {
    final provider = desktopControllerProvider(target.computer);
    ref.watch(provider.select((state) => state.status));
    return ref.read(provider.notifier).repository.taskFiles(target.id, locale: target.locale);
  }

  Future<void> loadMore() async {
    final current = state.value;
    final cursor = current?.nextCursor;
    if (current == null || cursor == null || _paging) return;
    _paging = true;
    try {
      final page = await ref
          .read(desktopControllerProvider(target.computer).notifier)
          .repository
          .taskFiles(target.id, cursor: cursor, locale: target.locale);
      if (!ref.mounted || state.value != current) return;
      state = AsyncData(TaskFilesPage(items: [...current.items, ...page.items], nextCursor: page.nextCursor));
    } finally {
      _paging = false;
    }
  }
}
