import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/species_picker_sheet.dart';
import 'package:submersion/features/marine_life/domain/entities/sighting_abundance.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/media/domain/entities/species_tag_chip.dart';
import 'package:submersion/features/media/domain/value_objects/photo_tag_edits.dart';
import 'package:submersion/features/media/presentation/editing/photo_edit_fields.dart';
import 'package:submersion/features/media/presentation/providers/species_media_providers.dart';
import 'package:submersion/features/media/presentation/widgets/media_change_species_section.dart';
import 'package:submersion/features/media/presentation/widgets/media_species_sheet.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../support/media_widget_harness.dart';

const _whale = SpeciesTagChip(
  speciesId: 'sp_whale_shark',
  storedName: 'Whale Shark',
  category: SpeciesCategory.shark,
  isBuiltIn: true,
);
const _turtle = Species(
  id: 'turtle',
  commonName: 'Green Turtle',
  category: SpeciesCategory.turtle,
);

void main() {
  test('changing a tag the sitting added names its species, so the claims '
      'made for it can follow; a stored tag names none', () {
    final item = testMediaItem(id: 'p1', diveId: 'd1');
    final sitting = EditSession<PhotoRecord>(
      PhotoRecord(item: item, species: const [_whale], people: const []),
    );
    addTearDown(sitting.dispose);
    const added = SpeciesTagChip(
      speciesId: 'sp_blue_tang',
      storedName: 'Blue Tang',
      category: SpeciesCategory.fish,
      isBuiltIn: true,
    );
    sitting.set(
      photoSpeciesField,
      SpeciesTagEdits.none.toggled(added, tagged: true, stored: const [_whale]),
    );

    expect(holdSpeciesChanged(sitting, added, _turtle), 'sp_blue_tang');
    expect(
      sitting.valueOf(photoSpeciesField).added.keys,
      unorderedEquals(['turtle']),
    );
    expect(holdSpeciesChanged(sitting, _whale, _turtle), isNull);
  });

  testWidgets('every tag has Change species; the pick is held in the sitting '
      'and shown at once', (tester) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final item = testMediaItem(id: 'p1', diveId: 'd1');
    final sitting = EditSession<PhotoRecord>(
      PhotoRecord(item: item, species: const [_whale], people: const []),
    );
    addTearDown(sitting.dispose);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await getBaseOverrides(),
          mediaTagChipsProvider('p1').overrideWith((ref) async => const []),
          diveSightingsProvider(
            'd1',
          ).overrideWith((ref) async => const <Sighting>[]),
          allSpeciesProvider.overrideWith((ref) async => [_turtle]),
          speciesByCategoryProvider.overrideWith((ref, c) async => const []),
          speciesSearchProvider.overrideWith((ref, q) async => const []),
        ],
        child: MediaSpeciesSheet(item: item, sitting: sitting),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('media_change_species_sp_whale_shark')),
    );
    await tester.pumpAndSettle();
    tester
        .widget<SpeciesPickerSheet>(find.byType(SpeciesPickerSheet))
        .onSpeciesSelected(_turtle, (
          abundance: SightingAbundance.seen,
          count: 1,
        ), '');
    await tester.pumpAndSettle();

    final edits = sitting.valueOf(photoSpeciesField);
    expect(edits.changed.keys, ['sp_whale_shark']);
    expect(edits.changed['sp_whale_shark']!.speciesId, 'turtle');
    expect(sitting.working.species.single.speciesId, 'turtle');
    expect(find.text('Green Turtle'), findsWidgets);
    expect(
      find.byKey(const ValueKey('media_change_species_turtle')),
      findsOneWidget,
    );
  });

  testWidgets('a tag added of the species another tag changed away from '
      'gets a row of its own, with no duplicate keys', (tester) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final item = testMediaItem(id: 'p1', siteId: 's1');
    final sitting = EditSession<PhotoRecord>(
      PhotoRecord(item: item, species: const [_whale], people: const []),
    );
    addTearDown(sitting.dispose);
    const turtleChip = SpeciesTagChip(
      speciesId: 'turtle',
      storedName: 'Green Turtle',
      category: SpeciesCategory.turtle,
      isBuiltIn: false,
    );
    const tang = SpeciesTagChip(
      speciesId: 'sp_blue_tang',
      storedName: 'Blue Tang',
      category: SpeciesCategory.fish,
      isBuiltIn: true,
    );
    // The whale shark changed to a turtle, then a tag the sitting added
    // changed to the whale shark.
    sitting.set(
      photoSpeciesField,
      SpeciesTagEdits.none
          .changing(_whale, turtleChip, stored: const [_whale])
          .toggled(tang, tagged: true, stored: const [_whale])
          .changing(tang, _whale, stored: const [_whale]),
    );
    expect(sitting.working.species.map((c) => c.speciesId), [
      'turtle',
      'sp_whale_shark',
    ]);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await getBaseOverrides(),
          mediaTagChipsProvider('p1').overrideWith((ref) async => const []),
        ],
        child: MediaSpeciesSheet(item: item, sitting: sitting),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    for (final id in ['turtle', 'sp_whale_shark']) {
      expect(
        find.byKey(ValueKey('media_change_species_row_$id')),
        findsOneWidget,
      );
    }
  });

  testWidgets('a photo with no tags shows no Change species section', (
    tester,
  ) async {
    final item = testMediaItem(id: 'p1', siteId: 's1');
    final sitting = EditSession<PhotoRecord>(
      PhotoRecord(item: item, species: const [], people: const []),
    );
    addTearDown(sitting.dispose);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await getBaseOverrides(),
          mediaTagChipsProvider('p1').overrideWith((ref) async => const []),
        ],
        child: MediaSpeciesSheet(item: item, sitting: sitting),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Change species'), findsNothing);
  });

  testWidgets('two tags changed to the same species show one row, with no '
      'duplicate keys', (tester) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final item = testMediaItem(id: 'p1', siteId: 's1');
    const nurse = SpeciesTagChip(
      speciesId: 'sp_nurse',
      storedName: 'Nurse Shark',
      category: SpeciesCategory.shark,
      isBuiltIn: true,
    );
    final sitting = EditSession<PhotoRecord>(
      PhotoRecord(item: item, species: const [_whale, nurse], people: const []),
    );
    addTearDown(sitting.dispose);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await getBaseOverrides(),
          mediaTagChipsProvider('p1').overrideWith((ref) async => const []),
          allSpeciesProvider.overrideWith((ref) async => [_turtle]),
          speciesByCategoryProvider.overrideWith((ref, c) async => const []),
          speciesSearchProvider.overrideWith((ref, q) async => const []),
        ],
        child: MediaSpeciesSheet(item: item, sitting: sitting),
      ),
    );
    await tester.pumpAndSettle();

    for (final id in ['sp_whale_shark', 'sp_nurse']) {
      await tester.tap(find.byKey(ValueKey('media_change_species_$id')));
      await tester.pumpAndSettle();
      tester
          .widget<SpeciesPickerSheet>(find.byType(SpeciesPickerSheet))
          .onSpeciesSelected(_turtle, (
            abundance: SightingAbundance.seen,
            count: 1,
          ), '');
      await tester.pumpAndSettle();
    }

    expect(tester.takeException(), isNull);
    expect(sitting.working.species.map((c) => c.speciesId), ['turtle']);
    // Both stored tags are held as changed, so Save merges them and keeps
    // their notes, rather than deleting the second.
    final edits = sitting.valueOf(photoSpeciesField);
    expect(edits.changed.keys, unorderedEquals(['sp_whale_shark', 'sp_nurse']));
    expect(edits.removed, isEmpty);
    expect(sitting.working.species.single.alsoChangedFrom, ['sp_nurse']);
    expect(
      find.byKey(const ValueKey('media_change_species_row_turtle')),
      findsOneWidget,
    );
  });
}
