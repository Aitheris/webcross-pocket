import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../remote/link_status.dart';
import '../../state/hosts_state.dart';
import '../state/account_state.dart';
import '../state/desktop_controller.dart';
import 'dsh_carrier.dart';

HostLink? webCrossHostLink(Ref ref, HostRef host) {
  final (loadComputers, computer) = ref.watch(
    webCrossAccountProvider.select((state) {
      if (!state.signedIn) return (false, null);
      return (!state.computersLoaded, state.selected?.id == host.id ? state.selected : null);
    }),
  );
  if (loadComputers) {
    unawaited(
      Future<void>.microtask(() async {
        if (ref.mounted) await ref.read(webCrossAccountProvider.notifier).refreshComputers();
      }),
    );
  }
  if (computer == null) return null;
  final desktop = desktopControllerProvider(computer);
  final (status, ready, _) = ref.watch(
    desktop.select(
      (state) => (
        state.status,
        state.snapshot?.assistantReady == true,
        (state.snapshot?.assistantEndpoints.toList()?..sort())?.join('\n'),
      ),
    ),
  );
  final controller = ref.read(desktop.notifier);
  if (status != LinkStatus.online || !ready) {
    final error = status == LinkStatus.online
        ? HostLinkError(HostLinkErrorKind.unavailable, appL10n.webCrossAssistantUnavailable)
        : HostLinkError(HostLinkErrorKind.hostOffline, appL10n.webCrossLinkUnavailable, retryable: true);
    final phase = switch (status) {
      LinkStatus.connecting => HostLinkPhase.connecting,
      LinkStatus.retrying => HostLinkPhase.reconnecting,
      _ => HostLinkPhase.failed,
    };
    return _WebCrossHostLink(
      null,
      HostLinkStatus(phase, error: error),
      status == LinkStatus.online ? controller.refresh : controller.connect,
    );
  }
  final repository = controller.repository;
  final client = DshClient.withCarrier(
    WebCrossDshCarrier(repository.link, ref.read(desktop).snapshot!.assistantEndpoints),
  );
  return _WebCrossHostLink(client, HostLinkStatus.idle, controller.connect);
}

class _WebCrossHostLink extends HostLink {
  _WebCrossHostLink(this._client, this._waiting, this._connect);

  final DshClient? _client;
  final HostLinkStatus _waiting;
  final Future<void> Function() _connect;

  @override
  HostLinkStatus get status => switch (_client?.mux.state) {
    DshConnectionState.connected => const HostLinkStatus(HostLinkPhase.connected),
    DshConnectionState.reconnecting => const HostLinkStatus(HostLinkPhase.reconnecting),
    null => _waiting,
    _ => const HostLinkStatus(HostLinkPhase.connecting),
  };

  @override
  Stream<HostLinkStatus> get statuses => _client?.mux.states.map((_) => status) ?? const Stream.empty();

  @override
  DshClient? get currentClient => status.phase == HostLinkPhase.connected ? _client : null;

  @override
  Stream<DshClient> get clients => const Stream.empty();

  @override
  Future<DshClient> open() async {
    final client = _client;
    if (client == null) throw _waiting.error!;
    await client.mux.ready();
    return client;
  }

  @override
  void kick() => retry();

  @override
  void retry() {
    unawaited(_connect());
    _client?.mux.reconnect();
  }

  @override
  Future<void> close() async {
    await _client?.close();
  }
}
