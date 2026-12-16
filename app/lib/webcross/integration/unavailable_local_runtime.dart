import 'package:flutter/services.dart';

import '../../runtime/local_footprint.dart';
import '../../runtime/runtime_bridge.dart' show EngineMode, ResetKeep;
import '../../runtime/runtime_state.dart';

class UnavailableLocalRuntime extends LocalRuntimeController {
  @override
  LocalRuntimeState build() =>
      const LocalRuntimeState(loaded: true, available: false, status: UnavailableRuntimeStatus());

  @override
  Future<void> start() async => _unavailable();

  @override
  Future<void> startIn(EngineMode mode) async => _unavailable();

  @override
  Future<void> install() async => _unavailable();

  @override
  Future<void> installDroppingKept() async => _unavailable();

  @override
  Future<void> resetKeeping(ResetKeep keep) async => _unavailable();

  @override
  Future<RuntimeResetOutcome> resetAndReinstall(ResetKeep keep) async => _unavailable();

  Never _unavailable() => throw PlatformException(code: 'local_runtime_unavailable');
}
