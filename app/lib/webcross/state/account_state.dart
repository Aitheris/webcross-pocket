import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:http/http.dart' as http;

import '../../l10n/l10n.dart';
import '../../secrets/secure_storage.dart';
import '../../state/android_features.dart';
import '../../state/hosts_state.dart';
import '../account/account_models.dart';
import '../account/account_repository.dart';
import '../config/app_config.dart';
import '../protocol/wire.dart';

final webCrossAvailableProvider = Provider<bool>((ref) {
  final os = ref.watch(operatingSystemProvider);
  return os == 'android' || os == 'ios';
});

final webCrossAccountRepositoryProvider = Provider<WebCrossAccountRepository>((ref) {
  final config = ref.watch(webCrossAppConfigProvider);
  if (config == null) throw const WebCrossConfigException('Account configuration is unavailable');
  final client = http.Client();
  ref.onDispose(client.close);
  return WebCrossAccountRepository(
    origin: config.accountOrigin,
    signalOrigin: config.signalOrigin,
    os: ref.watch(operatingSystemProvider),
    language: () => appL10n.localeName.startsWith('zh') ? 'zh' : 'en',
    storage: const AppSecureStorage(),
    client: client,
    readDeviceModel: _readAndroidDeviceModel,
  );
});

Future<String?> _readAndroidDeviceModel() async {
  try {
    return await const MethodChannel('dsh/app').invokeMethod<String>('getPocketDeviceModel');
  } on MissingPluginException {
    return null;
  }
}

const _unspecified = Object();

class WebCrossAccountState {
  const WebCrossAccountState({
    this.ready = false,
    this.signedIn = false,
    this.busy = false,
    this.computersLoaded = false,
    this.computers = const [],
    this.selected,
    this.error,
    this.phoneName,
    this.accountName,
    this.accountEmail,
    this.mfaEnabled = false,
  });

  final bool ready;
  final bool signedIn;
  final bool busy;
  final bool computersLoaded;
  final List<Computer> computers;
  final Computer? selected;
  final String? error;
  final String? phoneName;
  final String? accountName;
  final String? accountEmail;
  final bool mfaEnabled;

  String? get accountPrimary => accountName ?? accountEmail;
  String? get accountSecondary =>
      accountName != null && accountEmail != null && accountName != accountEmail ? accountEmail : null;

  WebCrossAccountState copyWith({
    bool? ready,
    bool? signedIn,
    bool? busy,
    bool? computersLoaded,
    List<Computer>? computers,
    Object? selected = _unspecified,
    Object? error = _unspecified,
    String? phoneName,
    Object? accountName = _unspecified,
    Object? accountEmail = _unspecified,
    bool? mfaEnabled,
  }) => WebCrossAccountState(
    ready: ready ?? this.ready,
    signedIn: signedIn ?? this.signedIn,
    busy: busy ?? this.busy,
    computersLoaded: computersLoaded ?? this.computersLoaded,
    computers: computers ?? this.computers,
    selected: selected == _unspecified ? this.selected : selected as Computer?,
    error: error == _unspecified ? this.error : error as String?,
    phoneName: phoneName ?? this.phoneName,
    accountName: accountName == _unspecified ? this.accountName : accountName as String?,
    accountEmail: accountEmail == _unspecified ? this.accountEmail : accountEmail as String?,
    mfaEnabled: mfaEnabled ?? this.mfaEnabled,
  );
}

final webCrossAccountProvider = NotifierProvider<WebCrossAccountController, WebCrossAccountState>(
  WebCrossAccountController.new,
);

class WebCrossAccountController extends Notifier<WebCrossAccountState> {
  Future<void>? _initializing;
  Future<void>? _refreshing;
  Future<void>? _syncingProfile;
  WebCrossAccountRepository get _account => ref.read(webCrossAccountRepositoryProvider);

  WebCrossAccountState _withProfile(WebCrossAccountState base) => base.copyWith(
    accountName: _account.accountName,
    accountEmail: _account.accountEmail,
    mfaEnabled: _account.mfaEnabled,
    phoneName: _account.phoneName,
  );

  @override
  WebCrossAccountState build() {
    unawaited(Future<void>.microtask(initialize));
    return const WebCrossAccountState();
  }

  Future<void> initialize() async {
    if (state.ready) return;
    _initializing ??= _restore().whenComplete(() => _initializing = null);
    await _initializing;
  }

  Future<void> _restore() async {
    try {
      await _account.initialize();
      if (ref.mounted) {
        state = _withProfile(state.copyWith(ready: true, signedIn: _account.signedIn, error: null));
      }
    } catch (error) {
      if (!ref.mounted) return;
      final invalidConfig = error is ProviderException && error.exception is WebCrossConfigException;
      state = state.copyWith(error: invalidConfig ? 'config-invalid' : 'request-failed');
    }
  }

  Future<void> login(
    String email,
    String password, {
    String? deviceName,
    Future<String?> Function()? requestFactor,
    Future<String?> Function(List<SignedInDevice>)? confirmReplacement,
  }) => _run(
    () => _account.login(
      email.trim(),
      password,
      deviceName: deviceName,
      requestFactor: requestFactor,
      confirmReplacement: confirmReplacement,
    ),
  );

  Future<bool> renameDevice(String name, {required void Function(String) onError}) async {
    var renamed = false;
    await _run(() async {
      await _account.renameDevice(name);
      renamed = true;
    }, onError: onError);
    return renamed;
  }

  Future<void> logout() => _run(() async {
    try {
      await _account.logout();
    } finally {
      if (!_account.signedIn) await _clearSignedOutState();
    }
  });

  Future<AccountDeletionOptions?> deletionOptions() async {
    AccountDeletionOptions? options;
    await _run(() async => options = await _account.deletionOptions());
    return options;
  }

  Future<List<SignedInDevice>?> signedInDevices({bool mobile = false}) async {
    List<SignedInDevice>? devices;
    await _run(() async => devices = await _account.signedInDevices(mobile: mobile));
    return devices;
  }

  Future<bool> deleteAccount(String password, {String? factor, required void Function(String) onError}) async {
    var deleted = false;
    await _run(() async {
      final owner = _account.accountId;
      if (owner == null) throw const RemoteError('login-required');
      await _account.deleteAccount(password, factor: factor);
      deleted = true;
      try {
        await _account.forgetDeletedAccount(owner);
      } finally {
        await _clearSignedOutState();
      }
    }, onError: onError);
    return deleted;
  }

  Future<void> _clearSignedOutState() async {
    _takeover = null;
    await ref.read(activeHostProvider.notifier).forget((host) => host.kind == HostKind.webrtc);
    state = WebCrossAccountState(ready: true, busy: true, phoneName: _account.phoneName);
  }

  String? _takeover;
  String? consumeTakeover(Computer target) {
    if (state.selected != target) return null;
    final id = _takeover;
    _takeover = null;
    return id;
  }

  Future<void> disconnected(Computer target, String reason) async {
    if (state.selected != target) return;
    _takeover = null;
    state = state.copyWith(selected: null, computersLoaded: true);
    await _account.selectComputer(null);
    if (!ref.mounted) return;
    await ref.read(activeHostProvider.notifier).forget((host) => host.kind == HostKind.webrtc && host.id == target.id);
    if (!ref.mounted) return;
    await refreshComputers();
    if (ref.mounted && state.signedIn && state.selected == null) state = state.copyWith(error: reason);
  }

  Future<void> syncAccountProfile() => _syncingProfile ??= _syncProfile().whenComplete(() => _syncingProfile = null);

  Future<void> _syncProfile() async {
    await initialize();
    if (!ref.mounted || !state.signedIn) return;
    if (state.accountName != _account.accountName ||
        state.accountEmail != _account.accountEmail ||
        state.mfaEnabled != _account.mfaEnabled) {
      state = _withProfile(state);
    }
    if (_account.accountName != null || _account.accountEmail != null) return;
    try {
      await _account.authorization();
    } on Exception {
      if (!ref.mounted) return;
      if (!_account.signedIn) {
        await _clearSignedOutState();
        if (ref.mounted) state = state.copyWith(busy: false);
      }
      return;
    }
    if (!ref.mounted) return;
    if (!_account.signedIn) {
      await _clearSignedOutState();
      if (ref.mounted) state = state.copyWith(busy: false);
      return;
    }
    state = _withProfile(state);
  }

  Future<void> refreshComputers() => _refreshing ??= _refresh().whenComplete(() => _refreshing = null);

  Future<void> _refresh() async {
    await initialize();
    if (!ref.mounted || !state.signedIn) return;
    final owner = _account.accountId;
    try {
      final computers = await _account.computers();
      if (!ref.mounted || owner != _account.accountId) return;
      await _publishComputers(computers);
    } on Exception catch (error) {
      if (!ref.mounted) return;
      if (!_account.signedIn) {
        await _clearSignedOutState();
        if (ref.mounted) state = state.copyWith(busy: false);
      } else if (owner == _account.accountId) {
        final code = error is RemoteError ? error.code : 'request-failed';
        state = state.copyWith(error: code);
      }
    }
  }

  Future<void> _publishComputers(List<Computer> computers) async {
    final previous = state.selected;
    final id = previous?.id ?? await _account.selectedComputer();
    if (!ref.mounted || !state.signedIn) return;
    Computer? selected = computers.where((item) => item == previous).firstOrNull;
    if (!state.computersLoaded && previous == null) {
      selected = computers.where((item) => item.id == id && item.available).firstOrNull;
      if (id == null && computers.length == 1 && computers.single.available) selected = computers.single;
    }
    state = _withProfile(state.copyWith(computers: computers, selected: selected, computersLoaded: true, error: null));
    if (selected != null && previous == null) {
      ref.read(activeHostProvider.notifier).select(HostRef.webrtc(selected.id, name: selected.name));
      await _account.selectComputer(selected.id);
    }
    await ref
        .read(activeHostProvider.notifier)
        .forget((host) => host.kind == HostKind.webrtc && !computers.any((computer) => computer.id == host.id));
  }

  Future<void> chooseComputer(Computer computer, {String? takeover}) => _run(() async {
    final current = state.computers.where((item) => item.id == computer.id).firstOrNull;
    if (current == null || !current.online || current.connectionId != takeover) return;
    await _account.selectComputer(current.id);
    _takeover = takeover;
    state = state.copyWith(selected: current);
    ref.read(activeHostProvider.notifier).select(HostRef.webrtc(current.id, name: current.name));
  });

  Future<void> _run(Future<void> Function() work, {void Function(String)? onError}) async {
    await initialize();
    if (!ref.mounted || !state.ready || state.busy) return;
    state = state.copyWith(busy: true, error: null);
    try {
      await work();
      if (ref.mounted) state = _withProfile(state.copyWith(signedIn: _account.signedIn));
    } catch (error) {
      if (!ref.mounted) return;
      final code = error is RemoteError ? error.code : 'request-failed';
      final notice = onError == null ? code : null;
      if (!_account.signedIn && state.signedIn) await _clearSignedOutState();
      if (!ref.mounted) return;
      state = _account.signedIn
          ? state.copyWith(signedIn: true, error: notice)
          : WebCrossAccountState(ready: true, error: notice, phoneName: state.phoneName);
      onError?.call(code);
    } finally {
      if (ref.mounted) state = state.copyWith(busy: false);
    }
  }
}
