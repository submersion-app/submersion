import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/query/compiler/query_compiler.dart';
import 'package:submersion/core/query/compiler/query_validator.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/query/syntax/query_parser.dart';
import 'package:submersion/core/query/units/unit_prefs.dart';
import 'package:submersion/features/query/app_query_registry.dart';

import '../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  const now = 1735689600000;

  setUp(() async {
    db = await setUpTestDatabase();
    Future<void> sql(String s) => db.customStatement(s);
    // Custom ids, clear of the seeded built-in catalog.
    await sql(
      'INSERT INTO species (id, common_name, scientific_name, category, '
      'taxonomy_class, is_built_in) VALUES '
      "('t_whale', 'Test Whale', 'Testus maximus', 'mammal', 'Mammalia', 0), "
      "('t_coral', 'Test Coral', NULL, 'coral', 'Anthozoa', 1)",
    );
    await sql(
      'INSERT INTO dive_sites (id, name, created_at, updated_at) '
      "VALUES ('s1', 'Reef', $now, $now)",
    );
    await sql(
      'INSERT INTO site_species (id, site_id, species_id, created_at) '
      "VALUES ('ss1', 's1', 't_coral', $now)",
    );
    await sql(
      'INSERT INTO dives (id, dive_date_time, max_depth, created_at, '
      "updated_at) VALUES ('d1', $now, 18, $now, $now)",
    );
    await sql(
      'INSERT INTO sightings (id, dive_id, species_id, count) '
      "VALUES ('g1', 'd1', 't_whale', 3)",
    );
  });
  tearDown(tearDownTestDatabase);

  final species = appQueryRegistry.entityFor(QuerySubject.species);
  final parser = QueryParser(
    appQueryRegistry,
    species,
    ParseContext(
      prefs: kMetricPrefs,
      now: DateTime(2026, 9, 28),
      names: const MapNameResolver({}),
    ),
  );

  Future<Set<String>> ids(String text) async {
    final parsed = parser.parse(text);
    expect(parsed, isA<ParseOk>(), reason: '$parsed');
    final node = (parsed as ParseOk).node;
    expect(validateQuery(node, species, appQueryRegistry), isEmpty);
    final q = compileQuery(node, species, appQueryRegistry);
    final rows = await db
        .customSelect(
          q.idSubquery(),
          variables: [for (final p in q.params) Variable(p)],
        )
        .get();
    // Only this test's rows; the seeded catalog is not the subject here.
    return {
      for (final r in rows)
        if (r.read<String>('id').startsWith('t_')) r.read<String>('id'),
    };
  }

  test(
    'category, built-in, sightings, sites and dives are queryable',
    () async {
      expect(await ids('category = mammal'), {'t_whale'});
      expect(await ids('builtIn = true'), {'t_coral'});
      expect(await ids('sightings.count >= 3'), {'t_whale'});
      expect(await ids('expectedSites:any'), {'t_coral'});
      expect(await ids('dives.maxDepth > 10'), {'t_whale'});
      expect(await ids('"anthozoa"'), {'t_coral'});
      expect(await ids('"testus"'), {'t_whale'});
    },
  );

  test('sightings.count matches exact counts only (issue #4337)', () async {
    // A Seen or REEF-group sighting stores count 1 but has no number, so it
    // matches neither `= 1` nor a range; an exact 1 still matches.
    Future<void> sql(String s) => db.customStatement(s);
    await sql(
      'INSERT INTO species (id, common_name, category, is_built_in) VALUES '
      "('t_jack', 'Test Jack', 'fish', 0), "
      "('t_grouper', 'Test Grouper', 'fish', 0)",
    );
    await sql(
      'INSERT INTO sightings (id, dive_id, species_id, count, abundance) '
      "VALUES ('g2', 'd1', 't_jack', 1, 'few'), "
      "('g3', 'd1', 't_grouper', 1, NULL)",
    );

    expect(await ids('sightings.count = 1'), {'t_grouper'});
    expect(await ids('sightings.count >= 1'), {'t_whale', 't_grouper'});
  });

  // Issue #656: a built-in species is named and described in the diver's
  // language, so a name or description condition matches its translation
  // too, in any app language, as free-text search does (#2884).
  group('built-in translations', () {
    Future<Set<String>> catalogIds(String text) async {
      final parsed = parser.parse(text);
      expect(parsed, isA<ParseOk>(), reason: '$parsed');
      final node = (parsed as ParseOk).node;
      final q = compileQuery(node, species, appQueryRegistry);
      final rows = await db
          .customSelect(
            q.idSubquery(),
            variables: [for (final p in q.params) Variable(p)],
          )
          .get();
      return {
        for (final r in rows)
          if (const {
            'sp_whale_shark',
            'sp_nurse_shark',
            't_whale',
          }.contains(r.read<String>('id')))
            r.read<String>('id'),
      };
    }

    setUp(() async {
      await db.customStatement(
        'INSERT OR IGNORE INTO species (id, common_name, category, '
        'description, is_built_in) VALUES '
        "('sp_whale_shark', 'Whale Shark', 'shark', "
        "'Largest fish in the ocean, gentle filter feeder with distinctive spotted pattern.', 1), "
        "('sp_nurse_shark', 'Nurse Shark', 'shark', "
        "'Slow-moving bottom dweller often found resting under coral ledges.', 1)",
      );
    });

    test('name contains a translation', () async {
      expect(await catalogIds('name:walhai'), {'sp_whale_shark'});
      expect(await catalogIds('name:"requin-baleine"'), {'sp_whale_shark'});
      // The stored English name still matches.
      expect(await catalogIds('name:whale'), {'sp_whale_shark', 't_whale'});
    });

    test('name equals or lists a whole translation', () async {
      expect(await catalogIds('name = Walhai'), {'sp_whale_shark'});
      expect(await catalogIds('name = Wal'), isEmpty);
      expect(await catalogIds('name in [Walhai, "Atlantischer Ammenhai"]'), {
        'sp_whale_shark',
        'sp_nurse_shark',
      });
    });

    test('name not equal leaves out the translation', () async {
      expect(await catalogIds('name != Walhai'), {'sp_nurse_shark', 't_whale'});
    });

    test('description contains a translation', () async {
      expect(await catalogIds('description:filtrierer'), {'sp_whale_shark'});
    });

    // As on screen (#3669): a renamed built-in is the diver's own name, so
    // the catalog's translation no longer names it.
    test('a renamed built-in is not matched by its old translation', () async {
      await db.customStatement(
        "UPDATE species SET common_name = 'Spotty', description = 'Mine' "
        "WHERE id = 'sp_whale_shark'",
      );
      expect(await catalogIds('name = Walhai'), isEmpty);
      expect(await catalogIds('name != Walhai'), {
        'sp_whale_shark',
        'sp_nurse_shark',
        't_whale',
      });
      expect(await catalogIds('description:filtrierer'), isEmpty);
    });

    test('a custom species is never matched by a translation', () async {
      await db.customStatement(
        'INSERT INTO species (id, common_name, category, is_built_in) '
        "VALUES ('t_walhai', 'Whale Shark', 'shark', 0)",
      );
      expect(await catalogIds('name = Walhai'), {'sp_whale_shark'});
    });
  });
}
