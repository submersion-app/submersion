import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/trip_cost_dive_identity.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/trips/data/repositories/trip_cost_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/presentation/editing/trip_costs_sitting.dart';

import '../../../../helpers/test_database.dart';

/// Which dives used a cost line (issue #5959): what counts, how a dive moves
/// between lines, and what sync is told.
void main() {
  late AppDatabase db;
  late TripCostRepository repository;

  Future<void> run(String sql) => db.customStatement(sql);

  Future<void> dive(
    String id, {
    String diver = 'd1',
    String trip = 't1',
    int at = 0,
    bool planned = false,
    bool draft = false,
  }) => run(
    'INSERT INTO dives (id, diver_id, trip_id, dive_date_time, is_planned, '
    'is_draft, created_at, updated_at, hlc) '
    "VALUES ('$id', '$diver', '$trip', $at, ${planned ? 1 : 0}, "
    "${draft ? 1 : 0}, 0, 0, 'untouched')",
  );

  setUp(() async {
    db = await setUpTestDatabase();
    repository = TripCostRepository();
    for (final d in ['d1', 'd2']) {
      await run(
        'INSERT INTO divers (id, name, created_at, updated_at) '
        "VALUES ('$d', '$d', 0, 0)",
      );
    }
    for (final (id, parent) in [
      ('t1', 'NULL'),
      ('side', "'t1'"),
      ('other', 'NULL'),
    ]) {
      await run(
        'INSERT INTO trips (id, name, start_date, end_date, created_at, '
        "updated_at, diver_id, parent_trip_id) "
        "VALUES ('$id', '$id', 0, 0, 0, 0, 'd1', $parent)",
      );
    }
    await dive('late', at: 2000);
    await dive('early', at: 1000);
    await dive('onSide', trip: 'side', at: 3000);
  });
  tearDown(tearDownTestDatabase);

  TripCost line({
    String id = 'a',
    String tripId = 't1',
    List<String> dives = const [],
    int? divesEach = 2,
    double quantity = 4,
    PriceKind kind = PriceKind.divePackage,
  }) => TripCost(
    id: id,
    tripId: tripId,
    diverId: 'd1',
    kind: kind,
    description: 'Boat dives',
    quantity: quantity,
    unitAmount: 121.8,
    currency: 'USD',
    status: TripCostStatus.paid,
    divesEach: divesEach,
    diveIds: dives,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  Future<List<String>> divesOf(String id) async =>
      (await repository.getById(id))!.diveIds;

  Future<int> count(String sql) async =>
      (await db.customSelect(sql).getSingle()).read<int>('n');

  Future<int> tombstones(String diveId) => count(
    "SELECT COUNT(*) AS n FROM deletion_log WHERE entity_type = "
    "'tripCostDives' AND record_id = '${tripCostDiveId(diveId)}'",
  );

  test('a line reads back its count, course and dives, oldest first', () async {
    await run(
      'INSERT INTO courses (id, diver_id, name, agency, start_date, '
      "created_at, updated_at) VALUES ('co', 'd1', 'AOW', 'padi', 0, 0, 0)",
    );
    final made = await repository.create(
      line(dives: ['late', 'early']).copyWith(courseId: 'co'),
    );
    expect(made.divesEach, 2);
    expect(made.courseId, 'co');
    expect(made.diveIds, ['early', 'late']);
    final listed = await repository.getForTrip('t1', diverId: 'd1');
    expect(listed.single.diveIds, ['early', 'late']);
  });

  test("a side trip's dive counts for the larger trip's line, not the other "
      'way round', () async {
    await repository.create(line(dives: ['onSide']));
    expect(await divesOf('a'), ['onSide']);
    await repository.create(line(id: 'b', tripId: 'side', dives: ['early']));
    expect(await divesOf('b'), isEmpty);
  });

  test("another profile's, a planned and a draft dive do not count", () async {
    await dive('theirs', diver: 'd2');
    await dive('planned', planned: true);
    await dive('draft', draft: true);
    await repository.create(line(dives: ['theirs', 'planned', 'draft']));
    expect(await divesOf('a'), isEmpty);
    expect(await repository.getForDive('theirs'), isNull);
  });

  test('a dive moved to another trip stops counting, survives a save of the '
      'line and counts again when it comes back', () async {
    await repository.create(line(dives: ['early', 'late']));
    await run("UPDATE dives SET trip_id = 'other' WHERE id = 'early'");
    final now = (await repository.getById('a'))!;
    expect(now.diveIds, ['late']);
    expect(await repository.getForDive('early'), isNull);

    await repository.update(now.copyWith(notes: 'half price'));
    expect(await tombstones('early'), 0);
    await run("UPDATE dives SET trip_id = 't1' WHERE id = 'early'");
    expect(await divesOf('a'), ['early', 'late']);
  });

  for (final firstTo in [true, false]) {
    test('a dive put on B leaves A, ${firstTo ? 'B' : 'A'} written '
        'first', () async {
      final a = await repository.create(line(dives: ['early', 'late']));
      final b = await repository.create(line(id: 'b'));
      final writes = [
        () => repository.update(b.copyWith(diveIds: ['early'])),
        () => repository.update(a.copyWith(diveIds: ['late'])),
      ];
      for (final write in firstTo ? writes : writes.reversed) {
        await write();
      }
      expect(await divesOf('a'), ['late']);
      expect(await divesOf('b'), ['early']);
      expect(await tombstones('early'), 0);
    });
  }

  test('taking a dive off logs its deletion, and putting it back clears '
      'that', () async {
    final a = await repository.create(line(dives: ['early', 'late']));
    await repository.update(a.copyWith(diveIds: ['late']));
    expect(await divesOf('a'), ['late']);
    expect(await tombstones('early'), 1);
    await repository.update(a);
    expect(await divesOf('a'), ['early', 'late']);
    expect(await tombstones('early'), 0);
  });

  group('a trip edit opened before the dives changed elsewhere', () {
    late TripCost opened;
    late TripCost other;

    setUp(() async {
      await dive('third', at: 4000);
      opened = await repository.create(line(dives: ['early', 'late']));
      other = await repository.create(line(id: 'b'));
    });

    /// Saves the edit: the lines as it read them, with [edited] in place.
    Future<void> save(TripCost edited) async {
      final trip = (await TripRepository().getTripById('t1'))!;
      await tripCostsList(
        repository: repository,
        viewer: () async => 'd1',
      ).write!(trip, [opened, other], [edited, other]);
    }

    test('keeps a dive added since', () async {
      await repository.update(
        opened.copyWith(diveIds: ['early', 'late', 'third']),
      );
      await save(opened.copyWith(notes: 'half price'));
      expect(await divesOf('a'), ['early', 'late', 'third']);
      expect(await tombstones('third'), 0);
    });

    test('leaves a dive moved since on its new line', () async {
      await repository.update(other.copyWith(diveIds: ['early']));
      await save(opened.copyWith(notes: 'half price'));
      expect(await divesOf('a'), ['late']);
      expect(await divesOf('b'), ['early']);
    });

    test('saves without a dive deleted since', () async {
      await run("DELETE FROM dives WHERE id = 'early'");
      await save(opened.copyWith(notes: 'half price'));
      expect((await repository.getById('a'))!.notes, 'half price');
      expect(await divesOf('a'), ['late']);
    });

    test('saves without a dive chosen in it and deleted since', () async {
      await run("DELETE FROM dives WHERE id = 'third'");
      await save(opened.copyWith(diveIds: ['early', 'late', 'third']));
      expect(await divesOf('a'), ['early', 'late']);
    });

    test('leaves a dive chosen in it with the trip it has moved to '
        'since', () async {
      final there = await repository.create(line(id: 'c', tripId: 'other'));
      await run("UPDATE dives SET trip_id = 'other' WHERE id = 'third'");
      await repository.update(there.copyWith(diveIds: ['third']));
      await save(opened.copyWith(diveIds: ['early', 'late', 'third']));
      expect(await divesOf('c'), ['third']);
      expect(await divesOf('a'), ['early', 'late']);
    });

    test('still writes the dives it adds and takes off', () async {
      await save(opened.copyWith(diveIds: ['late', 'third']));
      expect(await divesOf('a'), ['late', 'third']);
      expect(await tombstones('early'), 1);
    });
  });

  group('a trip edit opened before the line changed elsewhere', () {
    late TripCost opened;

    setUp(() async {
      opened = await repository.create(line(dives: ['early']));
      await repository.update(
        opened.copyWith(unitAmount: 99, quantity: 5, diveIds: ['early']),
      );
    });

    test('keeps the newer line when only its dives were chosen', () async {
      await run("UPDATE trip_costs SET hlc = 'theirs'");
      await repository.update(
        opened.copyWith(diveIds: ['early', 'late']),
        loaded: opened,
      );
      final saved = (await repository.getById('a'))!;
      expect((saved.unitAmount, saved.quantity), (99, 5));
      expect(saved.diveIds, ['early', 'late']);
      expect(
        await count("SELECT COUNT(*) AS n FROM trip_costs WHERE hlc='theirs'"),
        1,
      );
    });

    test('writes only the fields it changed', () async {
      await repository.update(
        opened.copyWith(notes: 'half price', sortOrder: 3),
        loaded: opened,
      );
      final saved = (await repository.getById('a'))!;
      expect((saved.unitAmount, saved.quantity), (99, 5));
      expect((saved.notes, saved.sortOrder), ('half price', 3));
    });

    test('keeps the dives of a line that has come to cover some', () async {
      final fee = await repository.create(
        line(id: 'fee', kind: PriceKind.boatFee),
      );
      await repository.update(
        fee.copyWith(kind: PriceKind.divePackage, diveIds: ['late']),
      );
      await repository.update(fee.copyWith(sortOrder: 2), loaded: fee);
      expect(await divesOf('fee'), ['late']);
    });
  });

  test('a line that stops covering dives releases them all', () async {
    final a = await repository.create(line(dives: ['early', 'late']));
    // Not counted now, and must not come back if the line covers dives again.
    await run("UPDATE dives SET trip_id = 'other' WHERE id = 'early'");
    await repository.update(a.copyWith(kind: PriceKind.boatFee));
    expect(await db.select(db.tripCostDives).get(), isEmpty);
    expect(await tombstones('early'), 1);
    expect(await tombstones('late'), 1);
  });

  test('assigning marks the link pending and neither the dive nor the '
      'line', () async {
    final a = await repository.create(line());
    await run("DELETE FROM sync_records");
    await run("UPDATE trip_costs SET hlc = 'line'");
    await repository.update(a.copyWith(diveIds: ['early']));

    final pending = await db
        .customSelect(
          "SELECT entity_type AS e FROM sync_records "
          "WHERE sync_status = 'pending'",
        )
        .get();
    expect([for (final r in pending) r.read<String>('e')], ['tripCostDives']);
    expect(
      await count("SELECT COUNT(*) AS n FROM trip_costs WHERE hlc = 'line'"),
      1,
    );
    expect(
      await count(
        "SELECT COUNT(*) AS n FROM dives WHERE id = 'early' "
        "AND hlc = 'untouched'",
      ),
      1,
    );
    final link = await db.select(db.tripCostDives).getSingle();
    expect(link.hlc, isNotNull);
  });

  for (final (name, delete) in [
    ('the line', () async => TripCostRepository().delete('a')),
    (
      'the trip',
      () async {
        await TripRepository().deleteTrip('t1');
      },
    ),
  ]) {
    test('deleting $name logs a deletion for each link', () async {
      await repository.create(line(dives: ['early', 'late']));
      await delete();
      expect(await db.select(db.tripCostDives).get(), isEmpty);
      expect(await tombstones('early'), 1);
      expect(await tombstones('late'), 1);
    });
  }

  test("getForDive finds the dive's line with all its dives", () async {
    await repository.create(line(dives: ['early', 'onSide']));
    final found = (await repository.getForDive('onSide'))!;
    expect(found.id, 'a');
    expect(found.diveIds, ['early', 'onSide']);
    expect(await repository.getForDive('late'), isNull);
  });

  test("getForCourse finds the course's lines on every trip", () async {
    await run(
      'INSERT INTO courses (id, diver_id, name, agency, start_date, '
      "created_at, updated_at) VALUES ('co', 'd1', 'AOW', 'padi', 0, 0, 0)",
    );
    TripCost course(String id, String trip) => line(
      id: id,
      tripId: trip,
      kind: PriceKind.course,
      divesEach: null,
    ).copyWith(courseId: 'co');
    await repository.create(course('dep', 'other'));
    await repository.create(course('bal', 't1'));
    await repository.create(line(id: 'boat'));
    final lines = await repository.getForCourse('co');
    expect({for (final l in lines) l.id}, {'dep', 'bal'});
  });

  test('a link written elsewhere ticks watchChanges', () async {
    await repository.create(line());
    final tick = expectLater(repository.watchChanges(), emits(anything));
    await db
        .into(db.tripCostDives)
        .insert(
          TripCostDivesCompanion.insert(
            id: tripCostDiveId('early'),
            tripCostId: 'a',
            diveId: 'early',
            createdAt: 0,
          ),
        );
    await tick;
  });
}
