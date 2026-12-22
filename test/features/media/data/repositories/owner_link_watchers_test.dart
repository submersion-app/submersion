import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/equipment/data/repositories/gear_photo_repository.dart';
import 'package:submersion/features/marine_life/data/repositories/species_facts_repository.dart';
import 'package:submersion/features/marine_life/data/repositories/species_gallery_repository.dart';
import 'package:submersion/features/media/data/repositories/cover_photo_repository.dart';
import 'package:submersion/features/media/data/repositories/media_library_repository.dart';
import 'package:submersion/features/media/data/repositories/site_dive_media_repository.dart';

import '../../../../helpers/test_database.dart';

/// Every reader of what a photo is on hears a change to its owner links
/// alone: a sync, an Attach or an Unlink writes those and no media row
/// (issue #5272).
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
  });

  tearDown(tearDownTestDatabase);

  final streams = <String, Stream<void> Function()>{
    'cover photos': () => CoverPhotoRepository().watchChanges(),
    'site dive media count': () =>
        SiteDiveMediaRepository().watchCountChanges(),
    'gear photos': () => GearPhotoRepository().watchGearPhotoChanges(),
    'gear item photos': () => GearPhotoRepository().watchGearItemPhotoChanges(),
    'library': () => MediaLibraryRepository().watchLibraryChanges(),
    'library media': () => MediaLibraryRepository().watchMediaChanges(),
    'media map': () => MediaLibraryRepository().watchMapChanges(),
    'species gallery': () => SpeciesGalleryRepository().watchChanges(),
    'species depth': () => SpeciesFactsRepository().watchDepthChanges(),
  };

  for (final MapEntry(key: name, value: stream) in streams.entries) {
    test('$name ticks on an owner link change', () async {
      final ticked = stream().first;
      await db.customUpdate(
        'DELETE FROM media_owner_links',
        updates: {db.mediaOwnerLinks},
        updateKind: UpdateKind.delete,
      );
      await expectLater(ticked.timeout(const Duration(seconds: 3)), completes);
    });
  }
}
