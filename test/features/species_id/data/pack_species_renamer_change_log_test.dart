import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/features/change_log/data/services/change_log_settler.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/species_id/data/services/pack_species_renamer.dart';
import 'package:submersion/features/species_id/domain/entities/pack_names.dart';

import '../../../core/database/change_log/change_log_support.dart';
import '../../../helpers/global_test_defaults.dart';
import '../../../helpers/test_database.dart';
import '../presentation/species_id_fakes.dart';

/// The rename is the app's work, not the diver's (review of #5448): it is
/// filed as one automatic operation, never as manual species edits.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
  });
  tearDown(() {
    applyGlobalTestDefaults();
    return tearDownTestDatabase();
  });

  test('files the rename as one automatic marine life operation', () async {
    await insertDiver(db, 'diver');
    final repo = SpeciesRepository();
    await repo.createSpecies(
      commonName: 'Brown Chromis',
      scientificName: 'Chromis multilineata',
      category: SpeciesCategory.fish,
    );
    await ChangeLogSettler(db).settle();
    await clearLog(db);
    await db.customStatement('DELETE FROM change_log_operations');

    final renamed = await PackSpeciesRenamer(species: repo).rename(
      candidates: const [chromis],
      names: const PackNames({
        2: {'de': 'Brauner Chromis'},
      }),
      languageCode: 'de',
    );

    expect(renamed, 1);
    await ChangeLogSettler(db).settle();
    final operation = (await db.select(db.changeLogOperations).get()).single;
    expect(operation.source, ChangeLogSource.automatic.name);
    expect(operation.label, ChangeLogLabels.marineLifeId);
  });
}
