import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';

import '../../../../helpers/test_database.dart';
import '../../../../helpers/unique_ids.dart';

void main() {
  late InsightsRepository repository;
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = InsightsRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  Future<String> insertDiver({String? id, String name = 'Test Diver'}) async {
    final diverId = id ?? uniqueTestId('diver');
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.divers)
        .insert(
          DiversCompanion(
            id: Value(diverId),
            name: Value(name),
            medicalNotes: const Value(''),
            notes: const Value(''),
            isDefault: const Value(false),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    return diverId;
  }

  Future<String> insertDive({
    String? id,
    String? diverId,
    int? entryTimeMs,
    int? exitTimeMs,
    int? surfaceIntervalSeconds,
  }) async {
    final diveId = id ?? uniqueTestId('dive');
    final now = DateTime.now().millisecondsSinceEpoch;
    final diveDateTime = entryTimeMs ?? now;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: Value(diveId),
            diverId: Value(diverId),
            diveDateTime: Value(diveDateTime),
            entryTime: Value(entryTimeMs),
            exitTime: Value(exitTimeMs),
            surfaceIntervalSeconds: Value(surfaceIntervalSeconds),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    return diveId;
  }

  // ---------------------------------------------------------------------------
  // getSurfaceIntervalStats — regression for issue #235
  // ---------------------------------------------------------------------------

  group('getSurfaceIntervalStats', () {
    test(
      'computes stats from explicit surface_interval_seconds when present',
      () async {
        await insertDive(id: 'dive-si-1', surfaceIntervalSeconds: 3600);
        await insertDive(id: 'dive-si-2', surfaceIntervalSeconds: 7200);

        final stats = await repository.getSurfaceIntervalStats();

        expect(stats.avgMinutes, isNotNull);
        expect(stats.avgMinutes, closeTo(90.0, 0.1)); // avg of 60 and 120 min
        expect(stats.minMinutes, closeTo(60.0, 0.1));
        expect(stats.maxMinutes, closeTo(120.0, 0.1));
      },
    );

    test(
      'computes stats from entry/exit timestamps when surface_interval_seconds is null',
      () async {
        final diverId = await insertDiver(id: 'diver-si-test');

        // Dive 1: entry at T=0, exit at T=30min
        final base = DateTime(2024, 6, 1).millisecondsSinceEpoch;
        await insertDive(
          id: 'dive-ts-1',
          diverId: diverId,
          entryTimeMs: base,
          exitTimeMs: base + 30 * 60 * 1000,
          surfaceIntervalSeconds: null,
        );

        // Dive 2: entry at T=2h — surface interval = 2h - 30min = 90min = 5400s
        await insertDive(
          id: 'dive-ts-2',
          diverId: diverId,
          entryTimeMs: base + 2 * 60 * 60 * 1000,
          exitTimeMs: base + 2 * 60 * 60 * 1000 + 45 * 60 * 1000,
          surfaceIntervalSeconds: null,
        );

        final stats = await repository.getSurfaceIntervalStats();

        expect(stats.avgMinutes, isNotNull);
        expect(stats.avgMinutes, closeTo(90.0, 1.0));
        expect(stats.minMinutes, closeTo(90.0, 1.0));
        expect(stats.maxMinutes, closeTo(90.0, 1.0));
      },
    );

    test('mixes explicit and computed surface intervals', () async {
      final diverId = await insertDiver(id: 'diver-mixed');
      final base = DateTime(2024, 7, 1).millisecondsSinceEpoch;

      // Dive 1: exit at T+1h, no surface interval stored
      await insertDive(
        id: 'dive-mix-1',
        diverId: diverId,
        entryTimeMs: base,
        exitTimeMs: base + 60 * 60 * 1000,
        surfaceIntervalSeconds: null,
      );

      // Dive 2: entry at T+3h; computed SI = 2h = 120 min
      await insertDive(
        id: 'dive-mix-2',
        diverId: diverId,
        entryTimeMs: base + 3 * 60 * 60 * 1000,
        exitTimeMs: base + 4 * 60 * 60 * 1000,
        surfaceIntervalSeconds: null,
      );

      // Dive 3: explicit SI of 60 min (3600 s)
      await insertDive(
        id: 'dive-mix-3',
        diverId: diverId,
        entryTimeMs: base + 6 * 60 * 60 * 1000,
        surfaceIntervalSeconds: 3600,
      );

      final stats = await repository.getSurfaceIntervalStats();

      // Intervals: 120 min (computed), 60 min (explicit) => avg=90, min=60, max=120
      expect(stats.avgMinutes, isNotNull);
      expect(stats.avgMinutes, closeTo(90.0, 1.0));
      expect(stats.minMinutes, closeTo(60.0, 1.0));
      expect(stats.maxMinutes, closeTo(120.0, 1.0));
    });

    test(
      'returns null stats when no computable surface intervals exist',
      () async {
        // Single dive — no previous dive to compute interval from
        final singleDiverId = await insertDiver(id: 'diver-single');
        await insertDive(
          id: 'dive-alone',
          diverId: singleDiverId,
          entryTimeMs: DateTime(2024, 8, 1).millisecondsSinceEpoch,
          exitTimeMs: DateTime(2024, 8, 1).millisecondsSinceEpoch + 3600000,
          surfaceIntervalSeconds: null,
        );

        final stats = await repository.getSurfaceIntervalStats();

        // Single dive has no prior exit_time to reference, so no interval
        expect(stats.avgMinutes, isNull);
        expect(stats.minMinutes, isNull);
        expect(stats.maxMinutes, isNull);
      },
    );

    test(
      "measures from the diver's own previous dive, like the detail page",
      () async {
        final a = await insertDiver(id: 'diver-a');
        final b = await insertDiver(id: 'diver-b');
        final base = DateTime(2024, 9, 1).millisecondsSinceEpoch;
        await insertDive(
          id: 'a1',
          diverId: a,
          entryTimeMs: base,
          exitTimeMs: base + 30 * 60 * 1000,
        );
        await insertDive(
          id: 'b1',
          diverId: b,
          entryTimeMs: base + 60 * 60 * 1000,
          exitTimeMs: base + 90 * 60 * 1000,
        );
        await insertDive(
          id: 'a2',
          diverId: a,
          entryTimeMs: base + 120 * 60 * 1000,
        );

        final stats = await repository.getSurfaceIntervalStats(diverId: a);

        // a2 measures from a1's exit (90 min), not b1's (30 min).
        expect(stats.minMinutes, closeTo(90.0, 0.1));
        expect(stats.maxMinutes, closeTo(90.0, 0.1));
      },
    );

    test('a previous dive excluded from statistics is skipped', () async {
      final base = DateTime(2024, 10, 1).millisecondsSinceEpoch;
      await insertDive(
        id: 'kept',
        entryTimeMs: base,
        exitTimeMs: base + 30 * 60 * 1000,
      );
      await insertDive(
        id: 'excluded',
        entryTimeMs: base + 60 * 60 * 1000,
        exitTimeMs: base + 90 * 60 * 1000,
      );
      await (db.update(db.dives)..where((t) => t.id.equals('excluded'))).write(
        const DivesCompanion(excludedFromStats: Value(true)),
      );
      await insertDive(id: 'next', entryTimeMs: base + 120 * 60 * 1000);

      final stats = await repository.getSurfaceIntervalStats();

      expect(stats.maxMinutes, closeTo(90.0, 0.1));
    });

    test('returns null stats when no dives exist', () async {
      final stats = await repository.getSurfaceIntervalStats();

      expect(stats.avgMinutes, isNull);
      expect(stats.minMinutes, isNull);
      expect(stats.maxMinutes, isNull);
    });
  });

  // ---------------------------------------------------------------------------
  // getSurfaceIntervalPerDive: Dive focus series (issue #5999)
  // ---------------------------------------------------------------------------

  group('getSurfaceIntervalPerDive', () {
    Future<Map<String, double>> series({String? diverId}) async => {
      for (final p in await repository.getSurfaceIntervalPerDive(
        diverId: diverId,
      ))
        p.diveId!: p.value,
    };

    test('a dive with no stored interval gets the gap from the previous dive, '
        'as the dive page shows it', () async {
      final base = DateTime(2023, 1, 1).millisecondsSinceEpoch;
      const day = 24 * 60 * 60 * 1000;
      await insertDive(
        id: 'first',
        entryTimeMs: base,
        exitTimeMs: base + 30 * 60 * 1000,
      );
      // 90 days after the first dive's exit, nothing stored.
      await insertDive(
        id: 'long-gap',
        entryTimeMs: base + 30 * 60 * 1000 + 90 * day,
        exitTimeMs: base + 30 * 60 * 1000 + 90 * day + 20 * 60 * 1000,
      );

      final values = await series();

      expect(values.keys, ['long-gap']);
      expect(values['long-gap'], closeTo(90 * 24 * 60.0, 0.1));
    });

    test('a stored interval wins over the computed gap', () async {
      final base = DateTime(2023, 2, 1).millisecondsSinceEpoch;
      await insertDive(
        id: 'first',
        entryTimeMs: base,
        exitTimeMs: base + 30 * 60 * 1000,
      );
      await insertDive(
        id: 'stored',
        entryTimeMs: base + 5 * 60 * 60 * 1000,
        surfaceIntervalSeconds: 600,
      );

      expect((await series())['stored'], closeTo(10.0, 0.1));
    });

    test('an overlapping dive keeps a zero gap, as the dive page shows it, '
        'though the stats card leaves it out', () async {
      final base = DateTime(2023, 2, 15).millisecondsSinceEpoch;
      await insertDive(
        id: 'first',
        entryTimeMs: base,
        exitTimeMs: base + 60 * 60 * 1000,
      );
      // Starts 30 minutes into the first dive.
      await insertDive(id: 'overlap', entryTimeMs: base + 30 * 60 * 1000);

      expect(await series(), {'overlap': 0.0});
      expect((await repository.getSurfaceIntervalStats()).minMinutes, isNull);
    });

    test('the first dive, with no previous dive, is absent', () async {
      await insertDive(
        id: 'alone',
        entryTimeMs: DateTime(2023, 3, 1).millisecondsSinceEpoch,
      );

      expect(await series(), isEmpty);
    });

    test("measures from the diver's own previous dive", () async {
      final a = await insertDiver(id: 'diver-a');
      final b = await insertDiver(id: 'diver-b');
      final base = DateTime(2023, 4, 1).millisecondsSinceEpoch;
      await insertDive(
        id: 'a1',
        diverId: a,
        entryTimeMs: base,
        exitTimeMs: base + 30 * 60 * 1000,
      );
      await insertDive(
        id: 'b1',
        diverId: b,
        entryTimeMs: base + 60 * 60 * 1000,
        exitTimeMs: base + 90 * 60 * 1000,
      );
      await insertDive(
        id: 'a2',
        diverId: a,
        entryTimeMs: base + 120 * 60 * 1000,
      );

      final values = await series(diverId: a);

      expect(values.keys, ['a2']);
      expect(values['a2'], closeTo(90.0, 0.1));
    });

    test('a previous dive excluded from statistics is skipped, '
        'like the surface interval stats', () async {
      final base = DateTime(2023, 5, 1).millisecondsSinceEpoch;
      await insertDive(
        id: 'kept',
        entryTimeMs: base,
        exitTimeMs: base + 30 * 60 * 1000,
      );
      await insertDive(
        id: 'excluded',
        entryTimeMs: base + 60 * 60 * 1000,
        exitTimeMs: base + 90 * 60 * 1000,
      );
      await (db.update(db.dives)..where((t) => t.id.equals('excluded'))).write(
        const DivesCompanion(excludedFromStats: Value(true)),
      );
      await insertDive(id: 'next', entryTimeMs: base + 120 * 60 * 1000);

      final values = await series();

      // The excluded dive is out of the series itself, and 'next' measures
      // from 'kept' (90 min), not from 'excluded' (30 min).
      expect(values.keys, ['next']);
      expect(values['next'], closeTo(90.0, 0.1));
    });

    test('a dive whose only previous dive is excluded from statistics '
        'has no gap, like the surface interval stats', () async {
      final base = DateTime(2023, 6, 1).millisecondsSinceEpoch;
      await insertDive(
        id: 'excluded',
        entryTimeMs: base,
        exitTimeMs: base + 30 * 60 * 1000,
      );
      await (db.update(db.dives)..where((t) => t.id.equals('excluded'))).write(
        const DivesCompanion(excludedFromStats: Value(true)),
      );
      await insertDive(id: 'next', entryTimeMs: base + 120 * 60 * 1000);

      expect(await series(), isEmpty);
      expect((await repository.getSurfaceIntervalStats()).maxMinutes, isNull);
    });
  });
}
