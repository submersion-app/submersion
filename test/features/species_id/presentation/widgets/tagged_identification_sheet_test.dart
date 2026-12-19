import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/species_picker_sheet.dart';
import 'package:submersion/features/marine_life/domain/entities/sighting_abundance.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/widgets/media_change_species_section.dart';
import 'package:submersion/features/media/domain/entities/species_tag_chip.dart';
import 'package:submersion/features/media/domain/value_objects/photo_tag_edits.dart';
import 'package:submersion/features/media/presentation/editing/photo_edit_fields.dart';
import 'package:submersion/features/media/presentation/providers/species_media_providers.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/tagged_identification_sheet.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../media/presentation/support/media_widget_harness.dart';
import '../../domain/identification_rules_fixtures.dart' show ruleId;
import '../species_id_fakes.dart';

/// The sheet a tagged animal's pill opens (issue #5165).
void main() {
  changeSpeciesTests();

  testWidgets('Species page closes the sheet and opens the page over what '
      'opened it', (tester) async {
    final item = testMediaItem(id: 'm1');
    final session = EditSession<PhotoRecord>(
      PhotoRecord(item: item, species: const [], people: const []),
    );
    addTearDown(session.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => TaggedIdentificationSheet(
                  item: item,
                  found: ruleId('a'),
                  name: 'Queen Parrotfish',
                  speciesId: 'sp_queen_parrotfish',
                  sitting: session,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
        GoRoute(
          path: '/species/:id',
          builder: (_, state) => Text('page ${state.pathParameters['id']}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testAppRouter(
        router: router,
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          identificationCropProvider.overrideWith((ref, key) async => null),
          mediaIdentificationServiceProvider.overrideWithValue(
            RecordingIdentificationService(),
          ),
        ],
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Queen Parrotfish'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tagged_label_species_page')));
    await tester.pumpAndSettle();
    expect(find.text('page sp_queen_parrotfish'), findsOneWidget);
    expect(find.byType(TaggedIdentificationSheet), findsNothing);

    // Back returns to what opened the sheet, not to the sheet.
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(find.byType(TaggedIdentificationSheet), findsNothing);
  });

  testWidgets('on a video it says the species is tagged on the video', (
    tester,
  ) async {
    final item = testMediaItem(id: 'v1', mediaType: MediaType.video);
    final session = EditSession<PhotoRecord>(
      PhotoRecord(item: item, species: const [], people: const []),
    );
    addTearDown(session.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          identificationCropProvider.overrideWith((ref, key) async => null),
        ],
        child: TaggedIdentificationSheet(
          item: item,
          found: ruleId('a'),
          name: 'Queen Parrotfish',
          sitting: session,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tagged on this video'), findsOneWidget);
    expect(find.text('Tagged on this photo'), findsNothing);
  });
}

/// Change species on a tagged animal's sheet (issue #5884).
void changeSpeciesTests() {
  const whale = SpeciesTagChip(
    speciesId: 'sp_whale_shark',
    storedName: 'Whale Shark',
    category: SpeciesCategory.shark,
    isBuiltIn: true,
  );
  const turtle = Species(
    id: 'turtle',
    commonName: 'Green Turtle',
    category: SpeciesCategory.turtle,
  );

  const manta = Species(
    id: 'manta',
    commonName: 'Manta',
    category: SpeciesCategory.ray,
  );

  Future<EditSession<PhotoRecord>> pump(
    WidgetTester tester, {
    required List<SpeciesTagChip> tags,
    String? speciesId = 'sp_whale_shark',
    Species? heldChange,
  }) async {
    final item = testMediaItem(id: 'p1', diveId: 'd1');
    final session = EditSession<PhotoRecord>(
      PhotoRecord(item: item, species: tags, people: const []),
    );
    addTearDown(() {
      if (!session.isDisposed) session.dispose();
    });
    if (heldChange != null) holdSpeciesChanged(session, tags.first, heldChange);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await getBaseOverrides(),
          identificationCropProvider.overrideWith((ref, key) async => null),
          mediaTagChipsProvider('p1').overrideWith((ref) async => const []),
          allSpeciesProvider.overrideWith((ref) async => [turtle, manta]),
          speciesByCategoryProvider.overrideWith((ref, c) async => const []),
          speciesSearchProvider.overrideWith((ref, q) async => const []),
        ],
        child: TaggedIdentificationSheet(
          item: item,
          found: ruleId('a'),
          name: 'Whale Shark',
          speciesId: speciesId,
          sitting: session,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  testWidgets('Change species picks a species and holds the change in the '
      'sitting', (tester) async {
    final session = await pump(tester, tags: const [whale]);
    final button = find.byKey(const ValueKey('tagged_label_change_species'));
    expect(button, findsOneWidget);
    expect(find.byIcon(Icons.swap_horiz), findsOneWidget);

    await tester.tap(button);
    await tester.pumpAndSettle();
    tester
        .widget<SpeciesPickerSheet>(find.byType(SpeciesPickerSheet))
        .onSpeciesSelected(turtle, (
          abundance: SightingAbundance.seen,
          count: 1,
        ), '');
    await tester.pumpAndSettle();

    final edits = session.valueOf(photoSpeciesField);
    expect(edits.changed.keys, ['sp_whale_shark']);
    expect(edits.changed['sp_whale_shark']!.speciesId, 'turtle');
    expect(session.working.species.single.speciesId, 'turtle');
    expect(find.byType(TaggedIdentificationSheet), findsNothing);
  });

  testWidgets('a held change is still offered Change species, and changing '
      'it again keeps the first origin', (tester) async {
    final session = await pump(tester, tags: const [whale], heldChange: turtle);
    expect(session.working.species.single.speciesId, 'turtle');
    final button = find.byKey(const ValueKey('tagged_label_change_species'));
    expect(button, findsOneWidget);

    await tester.tap(button);
    await tester.pumpAndSettle();
    tester
        .widget<SpeciesPickerSheet>(find.byType(SpeciesPickerSheet))
        .onSpeciesSelected(manta, (
          abundance: SightingAbundance.seen,
          count: 1,
        ), '');
    await tester.pumpAndSettle();

    final edits = session.valueOf(photoSpeciesField);
    expect(edits.changed.keys, ['sp_whale_shark']);
    expect(edits.changed['sp_whale_shark']!.speciesId, 'manta');
    expect(edits.changed['sp_whale_shark']!.changedFrom, 'sp_whale_shark');
  });

  testWidgets('in a swap the label edits the tag that now has its species, '
      'not the one changed away from it', (tester) async {
    const turtleTag = SpeciesTagChip(
      speciesId: 'turtle',
      storedName: 'Green Turtle',
      category: SpeciesCategory.turtle,
      isBuiltIn: false,
    );
    final session = await pump(tester, tags: const [turtleTag, whale]);
    // The swap as the species sheet holds it: each stored tag changed to
    // the other's species.
    session.set(
      photoSpeciesField,
      SpeciesTagEdits(
        changed: {
          'sp_whale_shark': turtleTag.copyWith(changedFrom: 'sp_whale_shark'),
          'turtle': whale.copyWith(changedFrom: 'turtle'),
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('tagged_label_change_species')));
    await tester.pumpAndSettle();
    tester
        .widget<SpeciesPickerSheet>(find.byType(SpeciesPickerSheet))
        .onSpeciesSelected(manta, (
          abundance: SightingAbundance.seen,
          count: 1,
        ), '');
    await tester.pumpAndSettle();

    final edits = session.valueOf(photoSpeciesField);
    // The label names the whale shark: the tag that is the whale shark now
    // (the turtle's) changes, the one changed to the turtle keeps its pick.
    expect(edits.changed['turtle']!.speciesId, 'manta');
    expect(edits.changed['sp_whale_shark']!.speciesId, 'turtle');
  });

  testWidgets('no Change species when the animal has no tag on the photo', (
    tester,
  ) async {
    await pump(tester, tags: const []);
    expect(
      find.byKey(const ValueKey('tagged_label_change_species')),
      findsNothing,
    );
  });
}
