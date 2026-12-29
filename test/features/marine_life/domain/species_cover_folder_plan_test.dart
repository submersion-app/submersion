import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/domain/entities/species_crop.dart';
import 'package:submersion/features/marine_life/domain/species_cover_folder_plan.dart';
import 'package:submersion/features/marine_life/domain/species_file_matcher.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';

import '../../media/presentation/support/media_widget_harness.dart';

Species _species(String id, String scientificName) => Species(
  id: id,
  commonName: id,
  scientificName: scientificName,
  category: SpeciesCategory.fish,
  isBuiltIn: true,
);

final _octopus = _species('octopus', 'Octopus vulgaris');
final _eel = _species('eel', 'Rhinomuraena quaesita');

/// What the review of a folder lists, and what starts ticked (issue #5694).
void main() {
  FolderCoverPlan plan({
    Map<String, SpeciesPicture> pictures = const {},
    bool picturesComplete = true,
  }) => buildFolderCoverPlan(
    matches: const SpeciesFileMatches(
      filesBySpecies: {
        'eel': ['eel 1.jpg'],
        'octopus': ['octopus 1.jpg', 'octopus 2.jpg'],
      },
      unmatched: ['beach.jpg'],
    ),
    species: [_eel, _octopus],
    pictures: pictures,
    picturesComplete: picturesComplete,
  );

  test('a species with no picture starts ticked, with its first file', () {
    final result = plan();
    expect(result.covered, isEmpty);
    // By scientific name: Octopus before Rhinomuraena.
    expect([for (final r in result.ready) r.species.id], ['octopus', 'eel']);
    expect(result.ready.every((r) => r.ticked), isTrue);
    expect(result.ready.first.files, ['octopus 1.jpg', 'octopus 2.jpg']);
    expect(result.ready.first.chosen, 'octopus 1.jpg');
    expect(result.ready.first.current, isNull);
    expect(result.unmatched, ['beach.jpg']);
    expect(result.photoCount, 4);
    expect(result.tickedCount, 2);
  });

  for (final (name, picture) in [
    ('a photo', PhotoPicture(testMediaItem(id: 'm1'))),
    (
      'a crop',
      const CropPicture(
        SpeciesCrop(
          identificationId: 'i1',
          mediaId: 'm1',
          box: IdentificationBox(x: 0, y: 0, width: 1, height: 1),
          shorterSide: 100,
          isVideo: false,
          confirmed: true,
        ),
      ),
    ),
  ]) {
    test('a species with $name starts unticked beside it', () {
      final result = plan(pictures: {'octopus': picture});
      final row = result.covered.single;
      expect(row.species, _octopus);
      expect(row.ticked, isFalse);
      expect(row.current, picture);
      expect([for (final r in result.ready) r.species.id], ['eel']);
      expect(result.tickedCount, 1);
    });
  }

  test('a species known to have no picture is ready', () {
    final result = plan(pictures: {'octopus': const NoPicture()});
    expect(result.covered, isEmpty);
    expect(result.tickedCount, 2);
  });

  test('when pictures could not all be read, nothing unknown is ticked', () {
    final result = plan(picturesComplete: false);
    expect(result.ready, hasLength(2));
    expect(result.tickedCount, 0);
  });

  test('ticking and choosing change one row of a new plan', () {
    final before = plan();
    final after = before.updating(
      'octopus',
      (row) => row.copyWith(chosen: 'octopus 2.jpg', ticked: false),
    );
    expect(after.ready.first.chosen, 'octopus 2.jpg');
    expect(after.tickedCount, 1);
    expect(before.ready.first.chosen, 'octopus 1.jpg');
    expect(before.tickedCount, 2);
  });

  test('a section is ticked as one', () {
    final before = plan(
      pictures: {'octopus': PhotoPicture(testMediaItem(id: 'm1'))},
    );
    expect(before.tickingSection(covered: true, ticked: true).tickedCount, 2);
    expect(before.tickingSection(covered: false, ticked: false).tickedCount, 0);
  });
}
