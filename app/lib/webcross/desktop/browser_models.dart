import 'dart:typed_data';

import '../account/account_models.dart';
import '../protocol/wire.dart';

typedef BrowserLocation = ({Computer computer, String fleetId, String pageId});

class PreviewFrame {
  const PreviewFrame(this.jpeg, this.capturedAt);

  final Uint8List jpeg;
  final DateTime capturedAt;
}

typedef ActivePause = ({String pauseId, String reason});

class PageTarget {
  const PageTarget(this.fleetId, this.pageId, {this.pauseId});

  factory PageTarget.fromJson(Json json) =>
      PageTarget(string(json, 'fleetId'), string(json, 'pageId'), pauseId: field<String?>(json, 'expectedPauseId'));

  final String fleetId;
  final String pageId;
  final String? pauseId;
}

enum BrowserRuntimePhase { stopped, starting, running, closing, failed }

enum BrowserOpenOutcome { opened, pending, cancelled, failed }

enum BrowserCloseOutcome { closed, pending, failed }

class BrowserOpenResult {
  const BrowserOpenResult(this.outcome, this.code);

  factory BrowserOpenResult.fromJson(Json json) =>
      BrowserOpenResult(BrowserOpenOutcome.values.byName(string(json, 'outcome')), field<String?>(json, 'code'));

  final BrowserOpenOutcome outcome;
  final String? code;
}

class BrowserInstance {
  const BrowserInstance({
    required this.fleetId,
    required this.name,
    required this.state,
    required this.pages,
    this.runtimePhase,
    this.canOpen = false,
    this.canClose = false,
    required this.pagesReady,
  });

  factory BrowserInstance.fromJson(Json json) => BrowserInstance(
    fleetId: string(json, 'fleetId'),
    name: string(json, 'name'),
    state: string(json, 'state'),
    pages: rows(json, 'pages', BrowserTab.fromJson),
    runtimePhase: BrowserRuntimePhase.values.asNameMap()[field<String?>(json, 'runtimePhase')],
    canOpen: field<bool>(json, 'canOpen'),
    canClose: field<bool>(json, 'canClose'),
    pagesReady: field<bool>(json, 'pagesReady'),
  );

  final String fleetId;
  final String name;
  final String state;
  final List<BrowserTab> pages;
  final BrowserRuntimePhase? runtimePhase;
  final bool canOpen;
  final bool canClose;
  final bool pagesReady;

  bool get hasLivePages => pagesReady;

  Json toTemplateChoice() => {
    'fleetId': fleetId,
    'name': name,
    'state': state,
    'pages': [
      if (state == 'online' && hasLivePages)
        for (final page in pages)
          if (page.lifecycle == BrowserPageLifecycle.ready &&
              (page.url.scheme == 'http' || page.url.scheme == 'https'))
            {'title': page.title, 'host': page.url.host},
    ],
  };
}

enum BrowserPageLifecycle { loading, ready, failed, crashed }

enum BrowserTabCloseOutcome { closed, locked, cancelled }

class BrowserTab {
  const BrowserTab(this.pageId, this.title, this.url, this.active, this.lifecycle);

  factory BrowserTab.fromJson(Json json) => BrowserTab(
    string(json, 'pageId'),
    string(json, 'title'),
    Uri.parse(string(json, 'url')),
    field<bool>(json, 'active'),
    BrowserPageLifecycle.values.byName(string(json, 'lifecycle')),
  );

  final String pageId;
  final String title;
  final Uri url;
  final bool active;
  final BrowserPageLifecycle lifecycle;
}

class BrowserTimeline {
  const BrowserTimeline({
    required this.actions,
    this.nextCursor,
    this.latestCursor,
    this.nextNewerCursor,
    this.browsingHistory = false,
    this.hasNewer = false,
  });

  factory BrowserTimeline.fromJson(Json json) => BrowserTimeline(
    actions: rows(json, 'actions', BrowserAction.fromJson),
    nextCursor: field<String?>(json, 'nextCursor'),
    latestCursor: field<String?>(json, 'latestCursor'),
    nextNewerCursor: field<String?>(json, 'nextNewerCursor'),
  );

  final List<BrowserAction> actions;
  final String? nextCursor;
  final String? latestCursor;
  final String? nextNewerCursor;
  final bool browsingHistory;
  final bool hasNewer;

  BrowserTimeline refresh(BrowserTimeline recent) {
    if (!browsingHistory) return recent;
    final updates = {for (final row in recent.actions) row.executionId: row};
    return BrowserTimeline(
      actions: [for (final row in actions) row.updated(updates[row.executionId])],
      browsingHistory: true,
      hasNewer: hasNewer || recent.latestCursor != latestCursor,
      nextCursor: nextCursor,
      latestCursor: latestCursor,
      nextNewerCursor: nextNewerCursor,
    );
  }

  BrowserTimeline append(BrowserTimeline page, {required bool newer}) {
    final rows = {for (final row in actions) row.identity: row};
    for (final row in page.actions) {
      final existing = rows[row.identity];
      if (existing == null || BrowserAction.newestFirst(row, existing) < 0) {
        rows[row.identity] = row;
      } else if (existing.executionId == row.executionId) {
        rows[row.identity] = existing.updated(row);
      }
    }
    // An ascending page may stop before the server's latest cursor.
    final boundary = page.nextNewerCursor ?? page.latestCursor ?? latestCursor;
    return BrowserTimeline(
      actions: rows.values.toList()..sort(BrowserAction.newestFirst),
      browsingHistory: true,
      hasNewer: newer ? page.nextNewerCursor != null : hasNewer || page.latestCursor != latestCursor,
      nextCursor: newer ? nextCursor : page.nextCursor,
      latestCursor: newer ? boundary : latestCursor,
      nextNewerCursor: newer ? page.nextNewerCursor : nextNewerCursor,
    );
  }
}

class BrowserAction {
  BrowserAction.fromJson(Json json)
    : executionId = string(json, 'executionId'),
      taskId = field<String?>(json, 'taskId'),
      updatedAt = field<num>(json, 'updatedAt').toInt(),
      method = string(json, 'method'),
      status = string(json, 'status'),
      createdAt = field<num>(json, 'createdAt').toInt(),
      startedAt = field<num?>(json, 'startedAt')?.toInt(),
      purpose = field<String?>(json, 'purpose');

  final String executionId;
  final String? taskId;
  final int updatedAt;

  (String?, String?) get identity => (taskId, taskId == null ? executionId : null);

  BrowserAction updated(BrowserAction? other) => other != null && other.updatedAt >= updatedAt ? other : this;

  static int newestFirst(BrowserAction a, BrowserAction b) {
    final time = b.createdAt.compareTo(a.createdAt);
    return time != 0 ? time : b.executionId.compareTo(a.executionId);
  }

  final String method;
  final String status;
  final int createdAt;
  final int? startedAt;
  final String? purpose;
}
