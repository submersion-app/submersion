import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/models/equipment_filter_state.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_list_count_provider.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/models/list_entry_count.dart';

import '../../../../helpers/test_database.dart';

/// The equipment list's count under the Not owned status (issue #3326): it
/// counts these items themselves, never "5 of 0 items" for a diver who owns
/// no gear.
void main() {
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = await setUpTestDatabase();
    await db.customStatement(
      'INSERT INTO divers (id, name, created_at, updated_at) '
      "VALUES ('me', 'me', 0, 0)",
    );
    for (final (id, type) in [
      ('bcd', 'bcd'),
      // The one kept with the diver's own gear.
      ('suit', 'wetsuit'),
      ('reg', 'regulator'),
      ('fins1', 'fins'),
      ('fins2', 'fins'),
    ]) {
      await db.customStatement(
        'INSERT INTO equipment (id, name, type, created_at, updated_at, '
        "diver_id, status, is_active) VALUES ('$id', '$id', '$type', 0, 0, "
        "'me', 'rental', ${id == 'suit' ? 1 : 0})",
      );
    }
    await prefs.setString(currentDiverIdKey, 'me');
    container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
  });
  tearDown(() async {
    container.dispose();
    await tearDownTestDatabase();
  });

  Future<ListEntryCount?> countFor(
    EquipmentFilterState filter,
    ListEntryCount expected,
  ) async {
    final sub = container.listen(equipmentListCountProvider, (_, _) {});
    addTearDown(sub.close);
    container.read(equipmentFilterProvider.notifier).state = filter;
    ListEntryCount? count;
    for (var i = 0; i < 200; i++) {
      count = container.read(equipmentListCountProvider);
      if (count == expected) break;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return count;
  }

  test('no filter counts what is kept with the diver\'s own gear', () async {
    const expected = ListEntryCount.unfiltered(1);
    expect(await countFor(const EquipmentFilterState(), expected), expected);
  });

  test('the status alone reads as a plain count', () async {
    const expected = ListEntryCount.unfiltered(5);
    expect(
      await countFor(
        const EquipmentFilterState(status: EquipmentStatus.rental),
        expected,
      ),
      expected,
    );
  });

  test('another axis counts against every item not owned', () async {
    const expected = ListEntryCount.filtered(shown: 2, total: 5);
    expect(
      await countFor(
        const EquipmentFilterState(
          status: EquipmentStatus.rental,
          type: EquipmentType.fins,
        ),
        expected,
      ),
      expected,
    );
  });
}
