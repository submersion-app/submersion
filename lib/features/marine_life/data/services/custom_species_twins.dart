import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/marine_life/data/services/retired_species_merger.dart';
import 'package:submersion/features/marine_life/data/services/species_seed_service.dart';
import 'package:submersion/features/marine_life/domain/entities/bundled_species_catalog.dart';

/// Each custom species whose scientific name (trimmed, any case) is a
/// [catalog] row's, mapped to that row's id: a diver who logged an animal
/// before the catalog carried it would otherwise see it twice (issue #5274).
/// A group is no one species, so it is nobody's twin (issue #5692).
Future<Map<String, String>> customSpeciesTwins(
  AppDatabase db,
  BundledSpeciesCatalog catalog,
) async {
  final byName = <String, String>{
    for (final species in catalog.species)
      if (species.scientificName case final name?)
        name.trim().toLowerCase(): species.id,
  };
  final rows = await db.customSelect('''
    SELECT id, scientific_name FROM species
    WHERE is_built_in = 0 AND is_group = 0 AND scientific_name IS NOT NULL
  ''').get();
  return {
    for (final row in rows)
      row.data['id'] as String:
          ?byName[(row.data['scientific_name'] as String).trim().toLowerCase()],
  };
}

/// Folds every custom twin of a bundled catalog row into that row. The
/// catalog upgrade runs it, and so does each sync apply, since a peer still
/// on an older catalog goes on sending its custom row and sightings of it.
/// Returns whether anything changed.
Future<bool> foldCustomSpeciesTwins(
  AppDatabase db,
  SyncRepository sync, {
  BundledSpeciesCatalog? catalog,
}) async {
  final twins = await customSpeciesTwins(
    db,
    catalog ?? await SpeciesSeedService.loadBundledCatalog(),
  );
  if (twins.isEmpty) return false;
  return RetiredSpeciesMerger(db, sync).foldCustomTwins(twins);
}
