import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/presentation/species_description_lookup.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// A diver's edit to a built-in species must show everywhere (issue #3669):
/// the catalog translation applies only while a field still holds the
/// catalog's English text.
void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final de = lookupAppLocalizations(const Locale('de'));

  const id = 'sp_whale_shark';
  const catalogName = 'Whale Shark';
  final catalogDescription = builtInSpeciesDescription(en, id)!;

  Species whaleShark({String? commonName, String? description}) => Species(
    id: id,
    commonName: commonName ?? catalogName,
    category: SpeciesCategory.shark,
    description: description ?? catalogDescription,
    isBuiltIn: true,
  );

  group('Species.localizedCommonName', () {
    test('an untouched built-in name is translated', () {
      expect(whaleShark().localizedCommonName(de), 'Walhai');
      expect(whaleShark().localizedCommonName(en), catalogName);
    });

    test('a renamed built-in shows the diver name in every locale', () {
      final renamed = whaleShark(commonName: 'Spotty');

      expect(renamed.localizedCommonName(en), 'Spotty');
      expect(renamed.localizedCommonName(de), 'Spotty');
    });

    test('a custom species always shows its stored name', () {
      const custom = Species(
        id: 'b0d7c1de-0000-4000-8000-000000000000',
        commonName: 'Whale Shark',
        category: SpeciesCategory.shark,
      );

      expect(custom.localizedCommonName(de), 'Whale Shark');
    });
  });

  group('Species.localizedDescription', () {
    test('an untouched built-in description is translated', () {
      final german = builtInSpeciesDescription(de, id)!;
      expect(german, isNot(catalogDescription));

      expect(whaleShark().localizedDescription(de), german);
    });

    test('an edited built-in description shows the diver text', () {
      final edited = whaleShark(description: 'Seen off Ningaloo.');

      expect(edited.localizedDescription(en), 'Seen off Ningaloo.');
      expect(edited.localizedDescription(de), 'Seen off Ningaloo.');
    });

    test('a cleared built-in description stays cleared', () {
      const cleared = Species(
        id: id,
        commonName: catalogName,
        category: SpeciesCategory.shark,
        isBuiltIn: true,
      );

      expect(cleared.localizedDescription(de), isNull);
    });

    test('each field follows its own edit', () {
      final renamedOnly = whaleShark(commonName: 'Spotty');

      expect(renamedOnly.localizedCommonName(de), 'Spotty');
      expect(
        renamedOnly.localizedDescription(de),
        builtInSpeciesDescription(de, id),
      );
    });
  });

  // Issue #4339: a shared library document names its expected species by
  // their English and scientific names, with no catalog id.
  group('localizedCatalogSpeciesName', () {
    const perch = 'Perca fluviatilis';

    test('a catalog English and scientific name pair is translated', () {
      expect(
        localizedCatalogSpeciesName(
          de,
          'European Perch',
          scientificName: perch,
        ),
        'Flussbarsch',
      );
      expect(
        localizedCatalogSpeciesName(
          en,
          'European Perch',
          scientificName: perch,
        ),
        'European Perch',
      );
    });

    test('a built-in group is translated, a species of that name is '
        'not', () {
      expect(
        localizedCatalogSpeciesName(
          de,
          'Turtle',
          scientificName: null,
          isGroup: true,
        ),
        'Meeresschildkröte',
      );
      expect(
        localizedCatalogSpeciesName(de, 'Turtle', scientificName: null),
        'Turtle',
      );
      expect(
        localizedCatalogSpeciesName(
          de,
          'European Perch',
          scientificName: null,
          isGroup: true,
        ),
        'European Perch',
      );
    });

    test('the scientific name matches ignoring case and spacing', () {
      expect(
        localizedCatalogSpeciesName(
          de,
          'European Perch',
          scientificName: '  perca FLUVIATILIS ',
        ),
        'Flussbarsch',
      );
    });

    test('a name two catalog rows share is translated when they agree', () {
      expect(
        localizedCatalogSpeciesName(
          de,
          'Spotted Wobbegong',
          scientificName: 'Orectolobus maculatus',
        ),
        'Gefleckter Teppichhai',
      );
    });

    test('a custom species with a catalog name keeps it', () {
      expect(
        localizedCatalogSpeciesName(
          de,
          'European Perch',
          scientificName: 'Perca flavescens',
        ),
        'European Perch',
      );
      expect(
        localizedCatalogSpeciesName(de, 'European Perch', scientificName: null),
        'European Perch',
      );
    });

    test('a name outside the catalog is returned as given', () {
      expect(
        localizedCatalogSpeciesName(de, 'Mein Barsch', scientificName: perch),
        'Mein Barsch',
      );
    });

    test('a catalog name in another case is not the catalog text', () {
      expect(
        localizedCatalogSpeciesName(
          de,
          'european perch',
          scientificName: perch,
        ),
        'european perch',
      );
    });
  });

  group('localizedSpeciesName', () {
    test('a built-in id with the catalog name is translated', () {
      expect(localizedSpeciesName(de, id, catalogName), 'Walhai');
    });

    test('a built-in id with an edited name shows the stored name', () {
      expect(
        localizedSpeciesName(en, 'sp_cowfish', 'Honeycomb Cowfish'),
        'Honeycomb Cowfish',
      );
      expect(localizedSpeciesName(de, id, 'Spotty'), 'Spotty');
    });

    test('an unknown id shows the stored name', () {
      expect(localizedSpeciesName(de, 'not-a-seed', 'Critter'), 'Critter');
    });
  });

  // The repository orders built-ins by their stored English name, which reads
  // as no order at all once the names render translated (issue #656).
  group('display order', () {
    Species shark(String id, String name) => Species(
      id: id,
      commonName: name,
      category: SpeciesCategory.shark,
      isBuiltIn: true,
    );
    const turtle = Species(
      id: 'sp_green_sea_turtle',
      commonName: 'Green Sea Turtle',
      category: SpeciesCategory.turtle,
      isBuiltIn: true,
    );
    // English order: Great White, Nurse, Whale. German order: Atlantischer Ammenhai,
    // Walhai, Weisser Hai.
    final english = [
      shark('sp_great_white_shark', 'Great White Shark'),
      shark('sp_nurse_shark', 'Nurse Shark'),
      shark('sp_whale_shark', 'Whale Shark'),
      turtle,
    ];

    test('species sort by the name on screen within each category', () {
      expect(speciesInDisplayOrder(english, de).map((s) => s.id), [
        'sp_nurse_shark',
        'sp_whale_shark',
        'sp_great_white_shark',
        turtle.id,
      ]);
      expect(speciesInDisplayOrder(english, en), english);
    });

    test('a renamed built-in sorts by the diver name', () {
      final renamed = [...english.take(3), shark('sp_tiger_shark', 'Aaron')];

      expect(speciesInDisplayOrder(renamed, de).first.commonName, 'Aaron');
    });

    test('rows naming a species by id sort by its localized name', () {
      final rows = [
        ('sp_great_white_shark', 'Great White Shark'),
        ('sp_nurse_shark', 'Nurse Shark'),
        ('sp_whale_shark', 'Whale Shark'),
      ];

      expect(
        inSpeciesNameOrder(
          rows,
          de,
          idOf: (r) => r.$1,
          nameOf: (r) => r.$2,
        ).map((r) => r.$1),
        ['sp_nurse_shark', 'sp_whale_shark', 'sp_great_white_shark'],
      );
    });

    test('sightings sort within each dive and category', () {
      Sighting seen(String dive, String id, String name) => Sighting(
        id: '$dive-$id',
        diveId: dive,
        speciesId: id,
        speciesName: name,
        speciesCategory: SpeciesCategory.shark,
      );
      final sightings = [
        seen('d1', 'sp_great_white_shark', 'Great White Shark'),
        seen('d1', 'sp_whale_shark', 'Whale Shark'),
        seen('d2', 'sp_great_white_shark', 'Great White Shark'),
        seen('d2', 'sp_nurse_shark', 'Nurse Shark'),
      ];

      expect(sightingsInDisplayOrder(sightings, de).map((s) => s.id), [
        'd1-sp_whale_shark',
        'd1-sp_great_white_shark',
        'd2-sp_nurse_shark',
        'd2-sp_great_white_shark',
      ]);
    });

    test('groups lead their category when picking (issue #5692)', () {
      Species entry(String id, String name, {bool isGroup = false}) => Species(
        id: id,
        commonName: name,
        category: SpeciesCategory.turtle,
        isGroup: isGroup,
      );
      final catalog = [
        entry('green', 'Green Sea Turtle'),
        entry('hawksbill', 'Hawksbill Turtle'),
        entry('any', 'Turtle', isGroup: true),
      ];
      const expected = ['any', 'green', 'hawksbill'];

      expect(speciesInDisplayOrder(catalog, en).map((s) => s.id), expected);
      expect(
        withLocalizedSpeciesMatches(
          results: catalog.take(1).toList(),
          catalog: catalog,
          query: 'turtle',
          l10n: en,
        ).map((s) => s.id),
        expected,
      );
    });

    test('groups follow every species of the dive (issue #5692)', () {
      Sighting seen(
        String dive,
        String id,
        SpeciesCategory category, {
        bool isGroup = false,
      }) => Sighting(
        id: '$dive-$id',
        diveId: dive,
        speciesId: id,
        speciesName: id,
        speciesCategory: category,
        isGroup: isGroup,
      );
      final sightings = [
        seen('d1', 'anemone', SpeciesCategory.coral, isGroup: true),
        seen('d1', 'brain coral', SpeciesCategory.coral),
        seen('d1', 'butterflyfish', SpeciesCategory.fish, isGroup: true),
        seen('d1', 'grouper', SpeciesCategory.fish),
        seen('d2', 'moray', SpeciesCategory.fish, isGroup: true),
        seen('d2', 'snapper', SpeciesCategory.fish),
      ];

      expect(sightingsInDisplayOrder(sightings, en).map((s) => s.id), [
        'd1-brain coral',
        'd1-grouper',
        'd1-anemone',
        'd1-butterflyfish',
        'd2-snapper',
        'd2-moray',
      ]);
    });

    test('expected groups follow the species of their category', () {
      SiteSpeciesEntry expected(
        String id,
        SpeciesCategory category, {
        bool isGroup = false,
      }) => SiteSpeciesEntry(
        id: 'e-$id',
        siteId: 's1',
        speciesId: id,
        speciesName: id,
        category: category,
        isGroup: isGroup,
        createdAt: DateTime(2026),
      );
      final entries = [
        expected('butterflyfish', SpeciesCategory.fish, isGroup: true),
        expected('grouper', SpeciesCategory.fish),
        expected('hawksbill', SpeciesCategory.turtle),
      ];

      expect(
        expectedSpeciesInDisplayOrder(entries, en).map((e) => e.speciesId),
        ['grouper', 'butterflyfish', 'hawksbill'],
      );
    });

    test('expected species sort within each category', () {
      SiteSpeciesEntry expected(String id, String name) => SiteSpeciesEntry(
        id: 'e-$id',
        siteId: 's1',
        speciesId: id,
        speciesName: name,
        category: SpeciesCategory.shark,
        createdAt: DateTime(2026),
      );
      final entries = [
        expected('sp_great_white_shark', 'Great White Shark'),
        expected('sp_whale_shark', 'Whale Shark'),
      ];

      expect(
        expectedSpeciesInDisplayOrder(entries, de).map((e) => e.speciesId),
        ['sp_whale_shark', 'sp_great_white_shark'],
      );
    });

    // An editor appends what the diver picks, so one category can come in
    // two runs; the list still reads by category, then by the names shown.
    test('expected species from an edit regroup by category', () {
      SiteSpeciesEntry expected(
        String id,
        String name,
        SpeciesCategory category,
      ) => SiteSpeciesEntry(
        id: 'e-$id',
        siteId: 's1',
        speciesId: id,
        speciesName: name,
        category: category,
        createdAt: DateTime(2026),
      );
      final edited = [
        expected(
          'sp_great_white_shark',
          'Great White Shark',
          SpeciesCategory.shark,
        ),
        expected(
          'sp_green_sea_turtle',
          'Green Sea Turtle',
          SpeciesCategory.turtle,
        ),
        expected('sp_whale_shark', 'Whale Shark', SpeciesCategory.shark),
      ];

      expect(
        expectedSpeciesInDisplayOrder(edited, de).map((e) => e.speciesId),
        ['sp_whale_shark', 'sp_great_white_shark', 'sp_green_sea_turtle'],
      );
    });

    test('a group key keeps the source runs in their order', () {
      final rows = [
        ('sp_whale_shark', 'Whale Shark', 2),
        ('sp_nurse_shark', 'Nurse Shark', 2),
        ('sp_great_white_shark', 'Great White Shark', 1),
      ];

      expect(
        inSpeciesNameOrder(
          rows,
          de,
          idOf: (r) => r.$1,
          nameOf: (r) => r.$2,
          groupOf: (r) => r.$3,
        ).map((r) => r.$1),
        ['sp_nurse_shark', 'sp_whale_shark', 'sp_great_white_shark'],
      );
    });
  });
}
