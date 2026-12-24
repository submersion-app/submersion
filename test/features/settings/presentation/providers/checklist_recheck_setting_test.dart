import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/pre_dive/domain/checklist_recheck_pause.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';

/// The checklist pause re-check (issue #6075) set through the real notifier
/// reaches the diver's stored settings and the run screen's provider, even
/// when it is made before the settings have loaded (the #998 race).
void main() {
  late ProviderContainer container;
  late String diverId;

  setUp(() async {
    await setUpTestDatabase();
    final now = DateTime.now();
    final diver = await DiverRepository().createDiver(
      Diver(id: '', name: 'A', createdAt: now, updatedAt: now),
    );
    diverId = diver.id;
    SharedPreferences.setMockInitialValues({currentDiverIdKey: diverId});
    final prefs = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
  });

  tearDown(() async {
    container.dispose();
    await tearDownTestDatabase();
  });

  test('a pick made before the settings load survives the load', () async {
    final sub = container.listen(checklistRecheckPauseProvider, (_, _) {});
    addTearDown(sub.close);
    expect(sub.read(), ChecklistRecheckPause.min10);

    await container
        .read(settingsProvider.notifier)
        .setChecklistRecheckPause(ChecklistRecheckPause.min30);

    expect(sub.read(), ChecklistRecheckPause.min30);
    final stored = await DiverSettingsRepository().getSettingsForDiver(diverId);
    expect(stored!.checklistRecheckPause, ChecklistRecheckPause.min30);
  });
}
