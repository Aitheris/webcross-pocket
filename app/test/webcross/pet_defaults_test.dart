import 'package:dsh_app/performance/performance_state.dart';
import 'package:dsh_app/pets/pet_prefs.dart';
import 'package:dsh_app/pets/pet_state.dart';
import 'package:dsh_app/webcross/integration/app_overrides.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  ProviderContainer start() {
    final container = ProviderContainer(overrides: webCrossAppOverrides());
    addTearDown(container.dispose);
    return container;
  }

  test('未选择宠物时默认不显示，切换性能模式后也不显示', () async {
    final container = start();
    expect(container.read(petPrefsProvider).packId, noPetId);

    await pumpEventQueue();
    expect(container.read(petPrefsProvider).loaded, isTrue);
    expect(container.read(petPrefsProvider).packId, noPetId);
    expect(container.read(petPrefsProvider).packExplicit, isFalse);

    await container.read(performancePrefsProvider.notifier).setMode(PerformanceMode.light);
    await container.read(performancePrefsProvider.notifier).setMode(PerformanceMode.full);
    expect(container.read(performanceDefaultsProvider).lightweight, isFalse);
    expect(container.read(petPrefsProvider).packId, noPetId);
  });

  test('手动选择的自定义宠物在重启后仍然生效', () async {
    const importedPet = 'user-custom-pet';
    final container = start();
    await container.read(petPrefsProvider.notifier).setPack(importedPet);
    expect(container.read(petPrefsProvider).enabled, isTrue);

    final restarted = start();
    restarted.read(petPrefsProvider);
    await pumpEventQueue();
    expect(restarted.read(petPrefsProvider).packId, importedPet);
    expect(restarted.read(petPrefsProvider).packExplicit, isTrue);
  });
}
