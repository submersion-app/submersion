import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/media_store/media_store_attach_state.dart';
import 'package:submersion/features/marine_life/data/repositories/species_cover_repository.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_cover_providers.dart';
import 'package:submersion/features/media/data/services/linked_gallery_assets.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_enqueue_provider.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';

import '../../../../helpers/test_database.dart';
import '../../../media/data/repositories/species_photo_fixtures.dart';

/// A device attached to no media store.
class _NoStore extends MediaStoreAttachState {
  @override
  Future<String?> attachedStoreId() async => null;
}

/// The adopter as the app builds it (issue #5771): wired to the logbook's
/// own repositories and the media store's upload queue.
void main() {
  setUp(() async {
    await setUpTestDatabase();
    await insertTestDiver('d1');
    await insertTestSpecies(id: 's1', name: 'Manta');
  });
  tearDown(tearDownTestDatabase);

  test('the app adopter keeps, covers and queues a picture', () async {
    final queued = <String>[];
    final container = ProviderContainer(
      overrides: [
        mediaStoreEnqueueProvider.overrideWithValue(queued.add),
        linkedGalleryAssetsProvider.overrideWithValue(
          const LinkedGalleryAssets(),
        ),
        mediaStoreAttachStateProvider.overrideWithValue(_NoStore()),
      ],
    );
    addTearDown(container.dispose);

    final id = await container
        .read(speciesCoverAdopterProvider)
        .adopt(
          diverId: 'd1',
          speciesId: 's1',
          asset: AssetInfo(
            id: 'stock-1',
            type: AssetType.image,
            createDateTime: DateTime(2020, 5, 1),
            width: 4000,
            height: 3000,
            filename: 'manta.jpg',
          ),
        );

    expect((await SpeciesCoverRepository().coversFor('d1'))['s1']!.mediaId, id);
    expect(queued, [id]);
  });
}
