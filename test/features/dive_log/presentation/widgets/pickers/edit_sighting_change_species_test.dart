import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/edit_sections/sightings_editor.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/confirm_sighting_species_change.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/edit_sighting_sheet.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/species_picker_sheet.dart';
import 'package:submersion/features/marine_life/domain/entities/sighting_abundance.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/media/data/services/sighting_species_changer.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

const _ray = Sighting(
  id: 's1',
  diveId: 'd1',
  speciesId: 'ray',
  speciesName: 'Eagle Ray',
  speciesCategory: SpeciesCategory.ray,
  abundance: SightingAbundance.exact,
  count: 2,
  notes: 'pair near the wall',
  seenAtSeconds: 600,
);
const _turtle = Species(
  id: 'turtle',
  commonName: 'Green Turtle',
  category: SpeciesCategory.turtle,
);

class _FakeChanger extends SightingSpeciesChanger {
  _FakeChanger(this._preview);

  final SightingSpeciesChangePreview? _preview;

  @override
  Future<SightingSpeciesChangePreview?> preview(
    String sightingId,
    String speciesId,
  ) async => _preview;

  @override
  Future<int> photoTagCount(Iterable<String> sightingIds) async =>
      sightingIds.length * 3;
}

Widget _app(Widget child) => ProviderScope(
  overrides: [
    allSpeciesProvider.overrideWith((ref) async => [_turtle]),
    speciesByCategoryProvider.overrideWith((ref, c) async => const []),
    speciesSearchProvider.overrideWith((ref, q) async => const []),
  ],
  child: MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

Future<void> _pickTurtle(
  WidgetTester tester, {
  Species species = _turtle,
}) async {
  await tester.tap(find.byKey(const ValueKey('sighting_species_change')));
  await tester.pumpAndSettle();
  final picker = tester.widget<SpeciesPickerSheet>(
    find.byType(SpeciesPickerSheet),
  );
  // Only the species is wanted: no amount or notes dialog, and a heading
  // that says what the pick does.
  expect(picker.askDetails, isFalse);
  expect(picker.title, 'Change species');
  picker.onSpeciesSelected(species, (
    abundance: SightingAbundance.seen,
    count: 1,
  ), '');
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('tapping the species opens the picker; Save changes only the '
      'species', (tester) async {
    Sighting? saved;
    await tester.pumpWidget(
      _app(
        EditSightingSheet(
          sighting: _ray,
          onSave: (s) => saved = s,
          onDelete: () {},
        ),
      ),
    );

    await _pickTurtle(tester);

    expect(find.byType(SpeciesPickerSheet), findsNothing);
    expect(find.text('Green Turtle'), findsOneWidget);
    await tester.tap(find.text('Save Changes'));
    await tester.pump();
    expect(saved!.id, 's1');
    expect(saved!.speciesId, 'turtle');
    expect(saved!.speciesName, 'Green Turtle');
    expect(saved!.amount, (abundance: SightingAbundance.exact, count: 2));
    expect(saved!.notes, 'pair near the wall');
    expect(saved!.seenAtSeconds, 600);
  });

  testWidgets('a sighting can change to a group (issue #5692)', (tester) async {
    Sighting? saved;
    await tester.pumpWidget(
      _app(
        EditSightingSheet(
          sighting: _ray,
          onSave: (s) => saved = s,
          onDelete: () {},
        ),
      ),
    );

    await _pickTurtle(
      tester,
      species: const Species(
        id: 'any-turtle',
        commonName: 'Turtle',
        category: SpeciesCategory.turtle,
        isGroup: true,
      ),
    );
    await tester.tap(find.text('Save Changes'));
    await tester.pump();
    expect(saved!.speciesId, 'any-turtle');
    expect(saved!.isGroup, isTrue);
  });

  testWidgets('dismissing the picker keeps the species', (tester) async {
    Sighting? saved;
    await tester.pumpWidget(
      _app(
        EditSightingSheet(
          sighting: _ray,
          onSave: (s) => saved = s,
          onDelete: () {},
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('sighting_species_change')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save Changes'));
    await tester.pump();
    expect(saved!.speciesId, 'ray');
  });

  group('the confirmation before a species change', () {
    final merged = _ray.copyWith(id: 's2', speciesId: 'turtle');
    final after = _ray.copyWith(
      speciesId: 'turtle',
      speciesName: 'Green Turtle',
    );
    bool? answer;

    Future<void> open(
      WidgetTester tester,
      SightingSpeciesChanger changer, {
      List<Sighting> siblings = const [],
    }) async {
      answer = null;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  answer = await confirmSightingSpeciesChange(
                    context,
                    _ray,
                    after,
                    siblings: siblings,
                    changer: changer,
                  ),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
    }

    testWidgets('names the merge and how many photos change', (tester) async {
      await open(
        tester,
        _FakeChanger(
          SightingSpeciesChangePreview(
            sighting: _ray,
            mergesInto: merged,
            photoTags: 3,
          ),
        ),
        siblings: [_ray, merged],
      );

      expect(find.text('Change species?'), findsOneWidget);
      expect(find.text('Change Eagle Ray to Green Turtle?'), findsOneWidget);
      expect(find.textContaining('already has Green Turtle'), findsOneWidget);
      expect(find.textContaining('3 photo tags are changed'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('sighting_species_change_confirm')),
      );
      await tester.pumpAndSettle();
      expect(answer, isTrue);
    });

    testWidgets('Cancel answers no', (tester) async {
      await open(
        tester,
        _FakeChanger(
          const SightingSpeciesChangePreview(sighting: _ray, photoTags: 1),
        ),
      );
      expect(find.textContaining('1 photo tag is changed'), findsOneWidget);
      expect(find.textContaining('already has'), findsNothing);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(answer, isFalse);
    });

    testWidgets('the sitting\'s rows decide the merge, not the stored ones: '
        'a stored twin removed in the sitting is no merge', (tester) async {
      await open(
        tester,
        _FakeChanger(
          SightingSpeciesChangePreview(
            sighting: _ray,
            mergesInto: merged,
            photoTags: 0,
          ),
        ),
        siblings: [_ray],
      );
      expect(find.text('Change species?'), findsNothing);
      expect(answer, isTrue);
    });

    testWidgets('an unsaved twin in the sitting is a merge', (tester) async {
      await open(
        tester,
        _FakeChanger(null),
        siblings: [
          _ray,
          merged.copyWith(id: 'unsaved'),
        ],
      );
      expect(find.textContaining('already has Green Turtle'), findsOneWidget);
    });

    testWidgets('a plain rename asks nothing', (tester) async {
      await open(
        tester,
        _FakeChanger(
          const SightingSpeciesChangePreview(sighting: _ray, photoTags: 0),
        ),
      );
      expect(find.text('Change species?'), findsNothing);
      expect(answer, isTrue);
    });
  });

  test('a sighting that absorbed others in the sitting counts their photo '
      'tags too (issue #5884)', () async {
    final preview = await loadSpeciesChangePreview(
      _ray.copyWith(mergedSightingIds: {'gone'}),
      'turtle',
      _FakeChanger(
        const SightingSpeciesChangePreview(sighting: _ray, photoTags: 2),
      ),
    );
    expect(preview!.photoTags, 5);
    expect(preview.sighting, _ray);
  });

  testWidgets('the editor hands the sighting back with its new species', (
    tester,
  ) async {
    final changes = <List<Sighting>>[];
    await tester.pumpWidget(
      _app(
        SightingsEditor(
          diveId: 'd1',
          sightings: const [_ray],
          onChanged: changes.add,
        ),
      ),
    );
    await tester.tap(find.text('Eagle Ray'));
    await tester.pumpAndSettle();

    await _pickTurtle(tester);
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();

    expect(changes.single.single.id, 's1');
    expect(changes.single.single.speciesId, 'turtle');
  });

  testWidgets('a list refreshed while the question is open is not overwritten, '
      'and an unsaved twin is combined into one row', (tester) async {
    final turtleRow = _ray.copyWith(
      id: 's2',
      speciesId: 'turtle',
      speciesName: 'Green Turtle',
      count: 3,
    );
    final changes = <List<Sighting>>[];
    late void Function(List<Sighting>) setList;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) {
            setList = (list) => setState(() => _rows = list);
            return SightingsEditor(
              diveId: 'd1',
              sightings: _rows,
              onChanged: changes.add,
            );
          },
        ),
      ),
    );
    _rows = [_ray, turtleRow];
    setList(_rows);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eagle Ray'));
    await tester.pumpAndSettle();
    await _pickTurtle(tester);
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    // The question names the merge; a refresh drops the edited row meanwhile.
    expect(find.textContaining('already has Green Turtle'), findsOneWidget);
    setList([turtleRow]);
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey('sighting_species_change_confirm')),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(changes.single, [turtleRow]);
  });

  testWidgets('unsaved rows of one species are combined at Save', (
    tester,
  ) async {
    final turtleRow = _ray.copyWith(
      id: 's2',
      speciesId: 'turtle',
      speciesName: 'Green Turtle',
      count: 3,
    );
    final changes = <List<Sighting>>[];
    await tester.pumpWidget(
      _app(
        SightingsEditor(
          diveId: 'd1',
          sightings: [_ray, turtleRow],
          onChanged: changes.add,
        ),
      ),
    );
    await tester.tap(find.text('Eagle Ray'));
    await tester.pumpAndSettle();
    await _pickTurtle(tester);
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('sighting_species_change_confirm')),
    );
    await tester.pumpAndSettle();

    expect(changes.single.map((s) => s.id), ['s2']);
    expect(changes.single.single.count, 5);
  });

  testWidgets('a second Save while the first is asking asks nothing, and '
      'confirming closes the sheet', (tester) async {
    final turtleRow = _ray.copyWith(
      id: 's2',
      speciesId: 'turtle',
      speciesName: 'Green Turtle',
      count: 3,
    );
    final changes = <List<Sighting>>[];
    await tester.pumpWidget(
      _app(
        SightingsEditor(
          diveId: 'd1',
          sightings: [_ray, turtleRow],
          onChanged: changes.add,
        ),
      ),
    );
    await tester.tap(find.text('Eagle Ray'));
    await tester.pumpAndSettle();
    final sheet = tester.widget<EditSightingSheet>(
      find.byType(EditSightingSheet),
    );
    final updated = _ray.copyWith(
      speciesId: 'turtle',
      speciesName: 'Green Turtle',
    );

    // Two Saves before the first has asked: a double tap.
    sheet.onSave(updated);
    sheet.onSave(updated);
    await tester.pumpAndSettle();

    final confirm = find.byKey(
      const ValueKey('sighting_species_change_confirm'),
    );
    expect(confirm, findsOneWidget);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(changes, hasLength(1));
    expect(find.byType(EditSightingSheet), findsNothing);
  });
}

List<Sighting> _rows = const [];
