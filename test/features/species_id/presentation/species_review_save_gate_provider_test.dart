import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';
import 'package:submersion/features/media/data/services/species_tagging_service.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/media/domain/value_objects/sighting_timing.dart';
import 'package:submersion/features/species_id/domain/entities/species_review.dart';
import 'package:submersion/features/species_id/domain/value_objects/species_review_edits.dart';
import 'package:submersion/features/species_id/presentation/providers/species_review_providers.dart';

import '../../../helpers/test_database.dart';
import '../../media/data/repositories/species_photo_fixtures.dart';

/// The saver the app builds and the review the app reloads share one gate,
/// so a long Save reloads Species to review once, not once per write
/// (issue #5996).
void main() {
  setUp(() async {
    await setUpTestDatabase();
    // Reconciling reads the identification service, which this test has no
    // part in: a tagged row's answer is all it saves.
    marineLifeLabelsShown = false;
    await insertTestDive(id: 'd1', at: DateTime(2024, 1, 10));
    await insertTestSpecies(
      id: 'sp_queen_parrotfish',
      name: 'Queen Parrotfish',
    );
    final tagging = SpeciesTaggingService(
      tags: MediaSpeciesRepository(),
      media: MediaRepository(),
      species: SpeciesRepository(),
    );
    for (var i = 0; i < 20; i++) {
      await insertTestMedia(id: 'p$i', diveId: 'd1');
      await tagging.applyAppTag(
        mediaId: 'p$i',
        speciesId: 'sp_queen_parrotfish',
        timing: SightingTiming.onConfirm,
        createdSpecies: false,
      );
    }
  });

  tearDown(() async {
    resetMarineLifeIdEnabled();
    await tearDownTestDatabase();
  });

  test('a save through the app saver ticks the review once', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final repository = container.read(speciesReviewRepositoryProvider);
    final groups = await repository.load(
      const DiveReviewScope('d1'),
      withSuggestions: true,
    );
    var reloads = 0;
    final sub = container
        .read(reviewSaveGateProvider)
        .quiet(repository.watchChanges())
        .listen((_) => reloads++);
    addTearDown(sub.cancel);
    await pumpEventQueue();

    await container
        .read(speciesReviewSaverProvider)
        .save(
          SpeciesReviewEdits.none.decideRow(
            groups.single.tagged.single,
            keep: true,
          ),
          groups,
        );
    await pumpEventQueue();

    expect(
      (await MediaSpeciesRepository().findTag(
        'p19',
        'sp_queen_parrotfish',
      ))!.unconfirmed,
      isFalse,
    );
    // The last write's own tick can land just after the save is over.
    expect(reloads, inInclusiveRange(1, 2));
  });
}
