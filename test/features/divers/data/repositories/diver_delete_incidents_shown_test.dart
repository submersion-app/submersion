import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/settings/data/repositories/dive_incidents_shown_store.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';

import '../../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    final settings = DiverSettingsRepository();
    final t = DateTime.now().millisecondsSinceEpoch;
    for (final (id, isDefault) in [('owner', true), ('gone', false)]) {
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: id,
              name: id,
              createdAt: t,
              updatedAt: t,
              isDefault: Value(isDefault),
            ),
          );
      final previous = await settings.createSettingsForDiver(id);
      // Near-misses switched on, which names the diver in the key.
      await settings.updateSettingsForDiver(
        id,
        previous.copyWith(
          diveDetailSections: [
            for (final s in DiveDetailSectionConfig.defaultSections)
              s.id == DiveDetailSectionId.incidents
                  ? s.copyWith(visible: true)
                  : s,
          ],
        ),
        previous: previous,
      );
    }
  });

  tearDown(tearDownTestDatabase);

  test('deleting a diver takes them out of the Near-misses key', () async {
    expect(await DiveIncidentsShownStore().read(), {'owner', 'gone'});

    await DiverRepository().deleteDiverWithReassignment('gone');

    expect(await DiveIncidentsShownStore().read(), {'owner'});
  });
}
