import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/query/domain/query_value.dart';
import 'package:submersion/core/query/names/name_index.dart';
import 'package:submersion/features/query/data/name_index_loader.dart';
import 'package:submersion/l10n/l10n_extension.dart';

import '../../../helpers/test_database.dart';
import '../../dive_log/query/dive_query_fixture.dart';

final _en = l10nForLocaleTag('en');

void main() {
  late AppDatabase db;
  setUp(() async {
    db = await setUpTestDatabase();
    await seedQueryFixture(db);
  });
  tearDown(tearDownTestDatabase);

  Future<NameIndex> load({String? diverId = 'me'}) =>
      NameIndexLoader(db).load(diverId: diverId, l10n: _en);

  group('custom certification agencies and levels (issue #690)', () {
    Future<void> agency(String id, String owner, String name, bool shared) =>
        db.customStatement(
          'INSERT INTO custom_certification_agencies (id, diver_id, name, '
          'color_argb, is_shared, created_at, updated_at) '
          'VALUES (?, ?, ?, 0, ?, 0, 0)',
          [id, owner, name, shared ? 1 : 0],
        );
    Future<void> level(
      String id,
      String owner,
      String agencyId,
      String name,
      bool shared,
    ) => db.customStatement(
      'INSERT INTO custom_certification_levels (id, diver_id, agency_id, '
      'name, is_progression, sort_order, is_shared, created_at, updated_at) '
      'VALUES (?, ?, ?, ?, 1, 0, ?, 0, 0)',
      [id, owner, agencyId, name, shared ? 1 : 0],
    );

    test(
      'own and shared entries load; another diver\'s private ones do not',
      () async {
        await agency('a-own', 'me', 'Club Mine', false);
        await agency('a-shared', 'other', 'Club Shared', true);
        await agency('a-private', 'other', 'Club Private', false);
        await level('l-own', 'me', 'padi', 'Ice Diver', false);
        await level(
          'l-shared-agency',
          'other',
          'a-shared',
          'Shared Rung',
          false,
        );
        await level('l-private', 'other', 'padi', 'Private Rung', false);
        final index = await load();
        const agencies = QuerySubject.certificationAgencies;
        const levels = QuerySubject.certificationLevels;
        expect(index.resolve(agencies, 'club mine')?.id, 'a-own');
        expect(index.resolve(agencies, 'Club Shared')?.id, 'a-shared');
        expect(index.resolve(agencies, 'Club Private'), isNull);
        expect(index.resolve(levels, 'ice diver')?.id, 'l-own');
        // A level under a shared custom agency follows the agency.
        expect(index.resolve(levels, 'Shared Rung')?.id, 'l-shared-agency');
        expect(index.resolve(levels, 'Private Rung'), isNull);
      },
    );

    test('the tables tick the index', () {
      expect(
        NameIndexLoader.tables,
        containsAll([
          'custom_certification_agencies',
          'custom_certification_levels',
        ]),
      );
    });
  });

  test('places merge sites by label and remember their columns', () async {
    final index = await load();
    final bonaire = index
        .forSubject(QuerySubject.sites)
        .singleWhere(
          (e) => e.target == NameTarget.sitePlace && e.label == 'Bonaire',
        );
    expect(bonaire.ids.toSet(), {'s1', 's2'});
    expect(bonaire.placeFields, ['country']);
    expect(bonaire.rank, 0);
  });

  test('legacy buddy names stay out of the shared index', () async {
    // They are Explore's alone (#2641): the fixture's d2 has legacy 'Bob'.
    final index = await load();
    expect(
      index.entries.where((e) => e.target == NameTarget.legacyBuddyName),
      isEmpty,
    );
    expect(index.resolve(QuerySubject.buddies, 'Bob'), isNull);
  });

  test('an item\'s brand and model is an alternate label', () async {
    await db.customStatement(
      "UPDATE equipment SET brand = 'Apeks', model = 'XTX50' WHERE id = 'g_bcd'",
    );
    final index = await load();
    expect(
      index.resolve(QuerySubject.equipment, 'apeks xtx50'),
      const RefValue('g_bcd', 'g_bcd'),
    );
  });

  // Issue #656: as built-in dive types (#4338), a built-in species is named
  // in the diver's language in pickers, chips and printed queries, and its
  // stored English name is an alternate that typed English still resolves.
  test('a built-in species is named in the diver\'s language', () async {
    // The test database seeds no catalog, so insert one built-in species
    // whose id the name lookup knows.
    await db.customStatement(
      "INSERT INTO species (id, common_name, category, is_built_in) "
      "VALUES ('sp_whale_shark', 'Whale Shark', 'fish', 1)",
    );
    final de = l10nForLocaleTag('de');
    final index = await NameIndexLoader(db).load(diverId: 'me', l10n: de);
    const species = QuerySubject.species;
    final german = de.species_whale_shark_name;
    expect(german, isNot('Whale Shark'));
    final entries = index
        .forSubject(species)
        .where((e) => e.ids.contains('sp_whale_shark'))
        .toList();
    final primary = entries.singleWhere((e) => e.primary);
    expect(primary.label, german);
    expect(primary.rank, 0);
    final english = entries.singleWhere((e) => e.label == 'Whale Shark');
    expect(english.primary, isFalse);
    expect(english.rank, 1);
    expect(index.labelOf(species, 'sp_whale_shark'), german);
    expect(index.refs(species), [const RefValue('sp_whale_shark', 'Walhai')]);
    expect(
      index.resolve(species, german),
      const RefValue('sp_whale_shark', 'Walhai'),
    );
    expect(
      index.resolve(species, 'whale shark'),
      const RefValue('sp_whale_shark', 'Walhai'),
    );
  });

  // Issue #5692: a sentence that names a group asks which species was meant,
  // so every label of the group says it is one.
  test('a group of animals is marked on all its names', () async {
    await db.customStatement(
      "INSERT INTO species (id, common_name, category, is_built_in, is_group) "
      "VALUES ('sp_group_turtle', 'Turtle', 'turtle', 1, 1), "
      "('own', 'Reef Beastie', 'other', 0, 1), "
      "('sp_whale_shark', 'Whale Shark', 'shark', 1, 0)",
    );
    final de = l10nForLocaleTag('de');
    final index = await NameIndexLoader(db).load(diverId: 'me', l10n: de);
    final marked = {
      for (final e in index.forSubject(QuerySubject.species))
        if (e.isGroup) e.label,
    };
    expect(marked, {de.species_group_turtle_name, 'Turtle', 'Reef Beastie'});
  });

  // Issue #3669: a renamed built-in species is the diver's own name, so it
  // stays the rank-0 label and the catalog name is not offered at all.
  test('a renamed built-in species ranks its stored name first', () async {
    await db.customStatement(
      "INSERT INTO species (id, common_name, category, is_built_in) "
      "VALUES ('sp_cowfish', 'Honeycomb Cowfish', 'fish', 1)",
    );
    final de = l10nForLocaleTag('de');
    final index = await NameIndexLoader(db).load(diverId: 'me', l10n: de);
    final entries = index.forSubject(QuerySubject.species).toList();
    expect(entries.map((e) => e.label), ['Honeycomb Cowfish']);
    expect(entries.single.rank, 0);
  });

  test(
    'a built-in species with no stored name is found by its translation',
    () async {
      await db.customStatement(
        "INSERT INTO species (id, common_name, category, is_built_in) "
        "VALUES ('sp_whale_shark', '', 'fish', 1)",
      );
      final de = l10nForLocaleTag('de');
      final index = await NameIndexLoader(db).load(diverId: 'me', l10n: de);
      final entries = index.forSubject(QuerySubject.species).toList();
      expect(entries.map((e) => e.label), [de.species_whale_shark_name]);
    },
  );

  test('every curated choice attribute choice is a gear entry', () async {
    final index = await load();
    final choices = index
        .forSubject(QuerySubject.equipment)
        .where((e) => e.target == NameTarget.attrChoice);
    expect(choices, isNotEmpty);
    expect(
      choices.every((e) => e.attrKey != null && e.attrChoice != null),
      isTrue,
    );
  });

  test(
    'loads every ref subject, scoped to the diver plus unowned rows',
    () async {
      final index = await NameIndexLoader(db).load(diverId: 'me', l10n: _en);
      expect(
        index.refs(QuerySubject.sites).map((r) => r.label),
        containsAll(['Salt Pier', 'Hilma Hooker', 'Cenote']),
      );
      expect(
        index.refs(QuerySubject.buddies).map((r) => r.id),
        containsAll(['b1', 'b2']),
      );
      expect(index.resolve(QuerySubject.sites, 'cenote')?.id, 's3');
      // Every subject answers, even with no rows.
      for (final s in NameIndexLoader.refSubjects) {
        expect(index.refs(s), isA<List<RefValue>>());
      }
    },
  );

  test('the diver\'s equipment sets are named, another\'s are not', () async {
    final now = DateTime(2025, 6, 1).millisecondsSinceEpoch;
    await db.customStatement(
      "INSERT INTO equipment_sets (id, diver_id, name, created_at, "
      "updated_at) VALUES ('set-mine', 'me', 'Warm water', $now, $now), "
      "('set-other', 'other', 'Cold water', $now, $now)",
    );
    final index = await NameIndexLoader(db).load(diverId: 'me', l10n: _en);
    expect(index.labelOf(QuerySubject.equipmentSets, 'set-mine'), 'Warm water');
    expect(index.labelOf(QuerySubject.equipmentSets, 'set-other'), isNull);
    expect(index.refs(QuerySubject.equipmentSets).map((r) => r.id), [
      'set-mine',
    ]);
  });

  test('another diver\'s private rows stay out of the index', () async {
    final now = DateTime(2025, 6, 1).millisecondsSinceEpoch;
    await db.customStatement(
      "INSERT INTO buddies (id, diver_id, name, created_at, updated_at) "
      "VALUES ('b-other', 'other', 'Zed', $now, $now)",
    );
    final index = await NameIndexLoader(db).load(diverId: 'me', l10n: _en);
    expect(index.labelOf(QuerySubject.buddies, 'b-other'), isNull);
    final theirs = await NameIndexLoader(db).load(diverId: 'other', l10n: _en);
    expect(theirs.labelOf(QuerySubject.buddies, 'b-other'), 'Zed');
  });

  test('rows another diver shares are in the index, like the lists', () async {
    final now = DateTime(2025, 6, 1).millisecondsSinceEpoch;
    // Shared with every profile by flag (sites and trips) or with one
    // profile by a share row (equipment), as VisibilityFilter reads them.
    await db.customStatement(
      "INSERT INTO dive_sites (id, diver_id, name, is_shared, created_at, "
      "updated_at) VALUES ('s-shared', 'other', 'Blue Hole', 1, $now, $now), "
      "('s-private', 'other', 'Secret Reef', 0, $now, $now)",
    );
    await db.customStatement(
      "INSERT INTO trips (id, diver_id, name, start_date, end_date, "
      "is_shared, created_at, updated_at) VALUES ('t-shared', 'other', "
      "'Club Trip', $now, $now, 1, $now, $now)",
    );
    await db.customStatement(
      "INSERT INTO equipment (id, diver_id, name, type, created_at, "
      "updated_at) VALUES ('g-lent', 'other', 'Loaner BCD', 'bcd', $now, "
      "$now)",
    );
    await db.customStatement(
      "INSERT INTO equipment_shares (id, equipment_id, diver_id, "
      "created_at) VALUES ('sh1', 'g-lent', 'me', $now)",
    );
    final index = await NameIndexLoader(db).load(diverId: 'me', l10n: _en);
    expect(index.resolve(QuerySubject.sites, 'blue hole')?.id, 's-shared');
    expect(index.labelOf(QuerySubject.sites, 's-private'), isNull);
    expect(index.resolve(QuerySubject.trips, 'club trip')?.id, 't-shared');
    expect(index.resolve(QuerySubject.equipment, 'loaner bcd')?.id, 'g-lent');
  });

  test(
    'a trip or site shared with this profile alone is in its index',
    () async {
      final now = DateTime(2025, 6, 1).millisecondsSinceEpoch;
      await db.customStatement(
        "INSERT INTO divers (id, name, created_at, updated_at) "
        "VALUES ('owner', 'Owner', $now, $now), ('me', 'Me', $now, $now), "
        "('third', 'Third', $now, $now) ON CONFLICT DO NOTHING",
      );
      await db.customStatement(
        "INSERT INTO trips (id, diver_id, name, start_date, end_date, "
        "is_shared, created_at, updated_at) VALUES ('t-mine', 'owner', "
        "'Family Trip', $now, $now, 0, $now, $now)",
      );
      await db.customStatement(
        "INSERT INTO dive_sites (id, diver_id, name, is_shared, created_at, "
        "updated_at) VALUES ('s-mine', 'owner', 'Family Reef', 0, $now, $now)",
      );
      await db.customStatement(
        "INSERT INTO trip_shares (id, trip_id, diver_id, created_at) "
        "VALUES ('x1', 't-mine', 'me', $now)",
      );
      await db.customStatement(
        "INSERT INTO site_shares (id, site_id, diver_id, created_at) "
        "VALUES ('x2', 's-mine', 'me', $now)",
      );
      final mine = await NameIndexLoader(db).load(diverId: 'me', l10n: _en);
      expect(mine.labelOf(QuerySubject.trips, 't-mine'), 'Family Trip');
      expect(mine.labelOf(QuerySubject.sites, 's-mine'), 'Family Reef');
      final theirs = await NameIndexLoader(
        db,
      ).load(diverId: 'third', l10n: _en);
      expect(theirs.labelOf(QuerySubject.trips, 't-mine'), isNull);
      expect(theirs.labelOf(QuerySubject.sites, 's-mine'), isNull);
    },
  );

  test('a shared row the diver hid stays out of its index only', () async {
    final now = DateTime(2025, 6, 1).millisecondsSinceEpoch;
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('owner', 'Owner', $now, $now), ('me', 'Me', $now, $now), "
      "('third', 'Third', $now, $now) ON CONFLICT DO NOTHING",
    );
    await db.customStatement(
      "INSERT INTO trips (id, diver_id, name, start_date, end_date, "
      "is_shared, created_at, updated_at) VALUES ('t-hid', 'owner', "
      "'Hidden Trip', $now, $now, 1, $now, $now)",
    );
    await db.customStatement(
      "INSERT INTO dive_sites (id, diver_id, name, country, is_shared, "
      "created_at, updated_at) VALUES ('s-hid', 'owner', 'Hidden Reef', "
      "'Hiddenland', 1, $now, $now)",
    );
    await db.customStatement(
      "INSERT INTO trip_hides (id, trip_id, diver_id, created_at) "
      "VALUES ('h1', 't-hid', 'me', $now)",
    );
    await db.customStatement(
      "INSERT INTO site_hides (id, site_id, diver_id, created_at) "
      "VALUES ('h2', 's-hid', 'me', $now)",
    );
    final mine = await NameIndexLoader(db).load(diverId: 'me', l10n: _en);
    expect(mine.labelOf(QuerySubject.trips, 't-hid'), isNull);
    expect(mine.labelOf(QuerySubject.sites, 's-hid'), isNull);
    expect(mine.entries.where((e) => e.label == 'Hiddenland'), isEmpty);
    final theirs = await NameIndexLoader(db).load(diverId: 'third', l10n: _en);
    expect(theirs.labelOf(QuerySubject.trips, 't-hid'), 'Hidden Trip');
    expect(theirs.labelOf(QuerySubject.sites, 's-hid'), 'Hidden Reef');
  });

  test('the tables it follows are the ref tables, the share table and the '
      'hides tables', () {
    // Not dives: a dive write must not reload the shared index (#2641).
    expect(NameIndexLoader.tables, {
      'equipment_shares',
      'trip_hides',
      'site_hides',
      'trip_shares',
      'site_shares',
      'certifications',
      'site_types',
      'dive_sites',
      'trips',
      'dive_centers',
      'dive_computers',
      'courses',
      'buddies',
      // A buddy's groups, named by `buddies.groups` (#5814).
      'buddy_groups',
      'tags',
      'dive_types',
      // The diver's own roles, named by `dives.myRole` (#4409).
      'dive_roles',
      'equipment',
      // Rule actions name equipment sets (#4284).
      'equipment_sets',
      'species',
      // Custom certification agency and level names (issue #690).
      'custom_certification_agencies',
      'custom_certification_levels',
    });
  });

  test('a site with no place fields contributes no place entry', () async {
    await db.customStatement(
      "INSERT INTO dive_sites (id, name, created_at, updated_at) "
      "VALUES ('s-bare', 'Bare Reef', 0, 0)",
    );
    final index = await load();
    final places = index
        .forSubject(QuerySubject.sites)
        .where((e) => e.target == NameTarget.sitePlace);
    expect(places.any((e) => e.ids.contains('s-bare')), isFalse);
    expect(index.resolve(QuerySubject.sites, 'Bare Reef')?.id, 's-bare');
  });

  test('tags, centers, trips and computers each get a row', () async {
    await db.customStatement(
      "INSERT INTO tags (id, name, created_at, updated_at) "
      "VALUES ('t1', 'night', 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO dive_centers (id, name, created_at, updated_at) "
      "VALUES ('c1', 'Buddy Dive', 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO trips (id, name, start_date, end_date, created_at, "
      "updated_at) VALUES ('tr1', 'Bonaire 2025', 0, 0, 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO dive_computers (id, name, created_at, updated_at) "
      "VALUES ('dc1', 'Perdix', 0, 0)",
    );
    final index = await load();
    expect(index.resolve(QuerySubject.tags, 'night')?.id, 't1');
    expect(index.resolve(QuerySubject.centers, 'buddy dive')?.id, 'c1');
    expect(index.resolve(QuerySubject.trips, 'Bonaire 2025')?.id, 'tr1');
    expect(index.resolve(QuerySubject.computers, 'perdix')?.id, 'dc1');
  });

  test(
    'in English a built-in species keeps the rank ahead of custom ones',
    () async {
      // The localized name equals the stored one in English, so no alternate
      // is added; the built-in's own name must still rank ahead, as Explore
      // ranked built-ins before custom species.
      await db.customStatement(
        "INSERT INTO species (id, common_name, category, is_built_in) VALUES "
        "('sp_whale_shark', 'Whale Shark', 'fish', 1), "
        "('custom1', 'Whale Shark', 'fish', 0)",
      );
      final index = await load();
      final rows = index
          .forSubject(QuerySubject.species)
          .where((e) => e.label == 'Whale Shark');
      expect(
        {for (final e in rows) e.ids.single: e.rank},
        {'sp_whale_shark': 0, 'custom1': 1},
      );
    },
  );

  test(
    'a label repeated for the same row is kept once, as the primary',
    () async {
      // A scientific name equal to the common name would add the same label
      // for the same row twice; the index keeps one entry, the primary.
      await db.customStatement(
        "INSERT INTO species (id, common_name, scientific_name, category, "
        "is_built_in) VALUES ('sp-mola', 'Mola mola', 'Mola mola', 'fish', 0)",
      );
      final index = await load();
      final entries = index
          .forSubject(QuerySubject.species)
          .where((e) => e.label == 'Mola mola')
          .toList();
      expect(entries, hasLength(1));
      expect(entries.single.primary, isTrue);
    },
  );

  test('an item with no name is still found by its brand and model', () async {
    await db.customStatement(
      "INSERT INTO equipment (id, name, brand, model, type, created_at, "
      "updated_at) VALUES ('g-blank', '', 'Apeks', 'XTX50', 'regulator', 0, 0)",
    );
    final index = await load();
    expect(index.resolve(QuerySubject.equipment, 'apeks xtx50')?.id, 'g-blank');
  });

  test('a certification is a ref the typed language can name', () async {
    // `buddies.certifications = "Rescue Diver"` resolves through the index.
    final index = await load();
    expect(
      index.resolve(QuerySubject.certifications, 'rescue diver'),
      const RefValue('c1', 'Rescue Diver'),
    );
    expect(index.refs(QuerySubject.certifications), isNotEmpty);
  });

  // Issue #4338: built-in dive and site types are stored with English names,
  // so the rules editor, Explore and the typed language showed them in
  // English under every locale.
  group('built-in dive and site types in the diver\'s language (#4338)', () {
    final fr = l10nForLocaleTag('fr');
    Future<NameIndex> loadFr() =>
        NameIndexLoader(db).load(diverId: 'me', l10n: fr);

    test('a built-in dive type is named in the diver\'s language', () async {
      final index = await loadFr();
      const types = QuerySubject.diveTypes;
      final french = fr.diveType_builtin_wreck;
      expect(french, isNot('Wreck'));
      expect(index.labelOf(types, 'wreck'), french);
      expect(index.refs(types), contains(RefValue('wreck', french)));
      // The stored English name still resolves, to the translated label.
      expect(index.resolve(types, 'Wreck'), RefValue('wreck', french));
      expect(index.resolve(types, french), RefValue('wreck', french));
    });

    test('a built-in site type is named in the diver\'s language', () async {
      final index = await loadFr();
      const types = QuerySubject.siteTypes;
      final french = fr.siteType_builtin_reef;
      expect(french, isNot('Reef'));
      expect(index.labelOf(types, 'reef'), french);
      expect(index.refs(types), contains(RefValue('reef', french)));
      expect(index.resolve(types, 'reef'), RefValue('reef', french));
    });

    // Issue #4409: `dives.myRole` names roles the same way.
    test('a built-in dive role is named in the diver\'s language', () async {
      final index = await loadFr();
      const roles = QuerySubject.diveRoles;
      final french = fr.diveRole_builtin_instructor;
      expect(french, isNot('Instructor'));
      expect(index.labelOf(roles, 'instructor'), french);
      expect(
        index.resolve(roles, 'Instructor'),
        RefValue('instructor', french),
      );
      expect(index.resolve(roles, french), RefValue('instructor', french));
    });

    test('a custom dive role keeps its own name', () async {
      await db.customStatement(
        "INSERT INTO dive_roles (id, diver_id, name, is_built_in, "
        "sort_order, created_at, updated_at) "
        "VALUES ('cave-guide', 'me', 'Cave Guide', 0, 9, 0, 0)",
      );
      final index = await loadFr();
      expect(
        index.resolve(QuerySubject.diveRoles, 'cave guide'),
        const RefValue('cave-guide', 'Cave Guide'),
      );
    });

    test('the English name is an alternate, never a second row', () async {
      final index = await loadFr();
      final wreck = index
          .forSubject(QuerySubject.diveTypes)
          .where((e) => e.ids.contains('wreck'))
          .toList();
      expect(wreck.where((e) => e.primary).map((e) => e.label), [
        fr.diveType_builtin_wreck,
      ]);
      expect(wreck.where((e) => !e.primary).map((e) => e.label), ['Wreck']);
      expect(
        index.refs(QuerySubject.diveTypes).where((r) => r.id == 'wreck'),
        hasLength(1),
      );
    });

    test('in English a built-in type has one entry', () async {
      final index = await load();
      final wreck = index
          .forSubject(QuerySubject.diveTypes)
          .where((e) => e.ids.contains('wreck'));
      expect(wreck.map((e) => e.label), ['Wreck']);
      expect(wreck.single.primary, isTrue);
    });

    test('a diver\'s own type on a built-in slug keeps its name', () async {
      // A pre-v93 database can hold a custom row on a built-in slug (see
      // DiveTypeDisplay.localizedName); the diver's label wins there.
      await db.customStatement("DELETE FROM dive_types WHERE id = 'wreck'");
      await db.customStatement(
        "INSERT INTO dive_types (id, diver_id, name, is_built_in, "
        "sort_order, created_at, updated_at) "
        "VALUES ('wreck', 'me', 'My Wrecks', 0, 0, 0, 0)",
      );
      final index = await loadFr();
      expect(index.labelOf(QuerySubject.diveTypes, 'wreck'), 'My Wrecks');
      expect(index.resolve(QuerySubject.diveTypes, 'Wreck'), isNull);
    });

    test(
      'a diver\'s own site type on a built-in slug keeps its name',
      () async {
        await db.customStatement("DELETE FROM site_types WHERE id = 'reef'");
        await db.customStatement(
          "INSERT INTO site_types (id, diver_id, name, is_built_in, "
          "sort_order, created_at, updated_at) "
          "VALUES ('reef', 'me', 'House Reef', 0, 0, 0, 0)",
        );
        final index = await loadFr();
        expect(index.labelOf(QuerySubject.siteTypes, 'reef'), 'House Reef');
        expect(index.resolve(QuerySubject.siteTypes, 'Reef'), isNull);
      },
    );
  });
}
