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
    this.pagesReady,
  });

  factory BrowserInstance.fromJson(Json json) => BrowserInstance(
    fleetId: string(json, 'fleetId'),
    name: string(json, 'name'),
    state: string(json, 'state'),
    pages: rows(json, 'pages', BrowserTab.fromJson),
    runtimePhase: BrowserRuntimePhase.values.asNameMap()[field<String?>(json, 'runtimePhase')],
    canOpen: field<bool?>(json, 'canOpen') ?? false,
    canClose: field<bool?>(json, 'canClose') ?? false,
    pagesReady: field<bool?>(json, 'pagesReady'),
  );

  final String fleetId;
  final String name;
  final String state;
  final List<BrowserTab> pages;
  final BrowserRuntimePhase? runtimePhase;
  final bool canOpen;
  final bool canClose;
  final bool? pagesReady;

  bool get hasLivePages => pagesReady ?? state == 'online';
}

enum BrowserTabCloseOutcome { closed, locked, cancelled }

class BrowserTab {
  const BrowserTab(this.pageId, this.title, this.url, this.active);

  factory BrowserTab.fromJson(Json json) => BrowserTab(
    string(json, 'pageId'),
    string(json, 'title'),
    Uri.parse(string(json, 'url')),
    field<bool>(json, 'active'),
  );

  final String pageId;
  final String title;
  final Uri url;
  final bool active;
}

class BrowserTimeline {
  const BrowserTimeline({required this.actions, this.nextCursor});

  factory BrowserTimeline.fromJson(Json json) => BrowserTimeline(
    actions: rows(json, 'actions', BrowserAction.fromJson),
    nextCursor: field<String?>(json, 'nextCursor'),
  );

  final List<BrowserAction> actions;
  final String? nextCursor;
}

class BrowserAction {
  BrowserAction.fromJson(Json json)
    : executionId = string(json, 'executionId'),
      method = string(json, 'method'),
      status = string(json, 'status'),
      createdAt = field<num>(json, 'createdAt').toInt(),
      startedAt = field<num?>(json, 'startedAt')?.toInt(),
      purpose = field<String?>(json, 'purpose');

  final String executionId;
  final String method;
  final String status;
  final int createdAt;
  final int? startedAt;
  final String? purpose;
}
