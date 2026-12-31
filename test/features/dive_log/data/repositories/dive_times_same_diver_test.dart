import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// A surface interval, and the exposure history behind it, reads one diver's
/// dives (#3923): a buddy's paired dive is not the diver's previous dive.
void main() {
  late AppDatabase db;
  late DiveRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveRepository();
    final now = DateTime.utc(2026).millisecondsSinceEpoch;
    for (final diver in ['alice', 'bob']) {
      await db
          .into(db.divers)
          .insert(
            DiversCompanion(
              id: Value(diver),
              name: Value(diver),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
    }
  });
  tearDown(() async => tearDownTestDatabase());

  Future<void> seed(String id, String? diverId, DateTime start) =>
      repository.createDive(
        domain.Dive(
          id: id,
          diverId: diverId,
          dateTime: start,
          entryTime: start,
          runtime: const Duration(minutes: 30),
        ),
      );

  final nine = DateTime.utc(2026, 10, 30, 9);
  final eleven = DateTime.utc(2026, 10, 30, 11);
  final noon = DateTime.utc(2026, 10, 30, 12);

  test('getDiveTimes carries the owner', () async {
    await seed('owned', 'alice', nine);
    await seed('unassigned', null, eleven);

    expect((await repository.getDiveTimes('owned'))?.diverId, 'alice');
    expect((await repository.getDiveTimes('unassigned'))?.diverId, isNull);
  });

  group('getPreviousDiveTimes', () {
    test('walks past another diver\'s later dive', () async {
      await seed('alice-prior', 'alice', nine);
      await seed('bob-prior', 'bob', eleven);
      await seed('alice-current', 'alice', noon);

      final own = await repository.getPreviousDiveTimes('alice-current');

      expect(own?.id, 'alice-prior');
    });

    test('finds nothing when only another diver dived before', () async {
      await seed('bob-prior', 'bob', eleven);
      await seed('alice-current', 'alice', noon);

      expect(await repository.getPreviousDiveTimes('alice-current'), isNull);
    });

    test('unassigned dives share a history that stays apart from an assigned '
        'diver\'s', () async {
      await seed('solo-prior', null, nine);
      await seed('bob-prior', 'bob', eleven);
      await seed('solo-current', null, noon);
      await seed('bob-current', 'bob', noon.add(const Duration(hours: 1)));

      final solo = await repository.getPreviousDiveTimes('solo-current');
      final bob = await repository.getPreviousDiveTimes('bob-current');

      expect(solo?.id, 'solo-prior');
      expect(bob?.id, 'bob-prior');

      // The SQL path pairs NULL owners with IS too: with `=` the unassigned
      // dive's table and Insights interval would go blank.
      const soloGap = Duration(hours: 2, minutes: 30);
      expect((await repository.getSurfaceIntervals())['solo-current'], soloGap);
      expect(await repository.getSurfaceIntervalsFor(['solo-current']), {
        'solo-current': soloGap,
      });
    });
  });

  group('getSurfaceInterval', () {
    test('measures from the diver\'s own last dive', () async {
      await seed('alice-prior', 'alice', nine);
      await seed('bob-prior', 'bob', eleven);
      await seed('alice-current', 'alice', noon);

      expect(
        await repository.getSurfaceInterval('alice-current'),
        const Duration(hours: 2, minutes: 30),
      );
    });

    // Two divers log the same dive; the buddy's copy starts a minute or two
    // earlier. It must not make the diver's surface interval zero.
    test(
      'a buddy\'s paired dive just before is not the previous dive',
      () async {
        await seed('alice-prior', 'alice', nine);
        await seed('bob-paired', 'bob', noon);
        await seed(
          'alice-paired',
          'alice',
          noon.add(const Duration(minutes: 2)),
        );

        expect(
          await repository.getSurfaceInterval('alice-paired'),
          const Duration(hours: 2, minutes: 32),
        );
        expect(
          (await repository.getSurfaceIntervals())['alice-paired'],
          const Duration(hours: 2, minutes: 32),
        );
        expect((await repository.getSurfaceIntervalsFor(['alice-paired'])), {
          'alice-paired': const Duration(hours: 2, minutes: 32),
        });
      },
    );

    test('the first dive of a diver has none, whatever others dived', () async {
      await seed('bob-paired', 'bob', noon);
      await seed('alice-paired', 'alice', noon.add(const Duration(minutes: 2)));

      expect(await repository.getSurfaceInterval('alice-paired'), isNull);
      expect((await repository.getSurfaceIntervals())['alice-paired'], isNull);
    });
  });

  group('getDiveTimesInRange', () {
    final start = DateTime.utc(2026, 10, 30);
    final end = DateTime.utc(2026, 10, 31);

    setUp(() async {
      await seed('alice-dive', 'alice', nine);
      await seed('bob-dive', 'bob', eleven);
      await seed('solo-dive', null, noon);
    });

    test('keeps the named diver\'s dives', () async {
      final dives = await repository.getDiveTimesInRange(
        start,
        end,
        diverId: 'alice',
      );

      expect(dives.map((d) => d.id), ['alice-dive']);
    });

    test('a null diver means the unassigned dives, not every diver', () async {
      final dives = await repository.getDiveTimesInRange(
        start,
        end,
        diverId: null,
      );

      expect(dives.map((d) => d.id), ['solo-dive']);
    });
  });
}
