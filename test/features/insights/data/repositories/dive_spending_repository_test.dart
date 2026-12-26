import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/insights/data/repositories/dive_spending_repository.dart';
import 'package:submersion/features/insights/domain/dive_spending.dart';

import '../../../../helpers/test_database.dart';

/// What the Dive spending report reads (issue #5286): paid lines, fills
/// with a cost (package fills left out) and dives' own costs, never planned
/// lines or planned dives.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('d1', 'Me', 0, 0), ('d2', 'Other', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO trips (id, name, start_date, end_date, created_at, '
      "updated_at, diver_id) VALUES ('t1', 'Red Sea', 0, 0, 0, 0, 'd1')",
    );
  });
  tearDown(tearDownTestDatabase);

  Future<void> line(String id, String status, {String diver = 'd1'}) =>
      db.customStatement(
        'INSERT INTO trip_costs (id, trip_id, diver_id, kind, quantity, '
        'unit_amount, currency, status, paid_on, created_at, updated_at) '
        "VALUES ('$id', 't1', '$diver', 'custom', 2, 100, 'EUR', '$status', "
        '1000, 0, 0)',
      );

  Future<void> dive(String id, {double? cost, bool planned = false}) =>
      db.customStatement(
        'INSERT INTO dives (id, diver_id, dive_date_time, trip_id, cost, '
        'cost_currency, is_planned, created_at, updated_at) '
        "VALUES ('$id', 'd1', 5000, 't1', ${cost ?? 'NULL'}, 'EUR', "
        '${planned ? 1 : 0}, 0, 0)',
      );

  test('paid lines, costed fills and dive costs; nothing planned', () async {
    await line('paid', 'paid');
    await line('planned', 'planned');
    await line('theirs', 'paid', diver: 'd2');
    await db.customStatement(
      'INSERT INTO trip_cylinders (id, trip_id, label, created_at, '
      "updated_at) VALUES ('cyl', 't1', 'A', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO trip_cylinder_events (id, trip_cylinder_id, kind, '
      'occurred_at, cost, currency, is_package, created_at, updated_at) '
      "VALUES ('f1', 'cyl', 'fill', 3000, 8, 'EUR', 0, 0, 0), "
      "('f2', 'cyl', 'fill', 3000, 30, 'EUR', 1, 0, 0)",
    );
    await dive('own', cost: 45);
    await dive('plain');
    await dive('plan', cost: 99, planned: true);

    final data = await DiveSpendingRepository().load('d1');
    expect(data.sources.map((s) => s.amount), unorderedEquals([200, 8, 45]));
    expect(data.sources.firstWhere((s) => s.amount == 45).diveId, 'own');
    expect(data.loggedDivesByTrip['t1'], 2);
  });

  group('a dive on a cost line', () {
    Future<void> package(String status) async {
      await db.customStatement(
        'INSERT INTO trip_costs (id, trip_id, diver_id, kind, quantity, '
        'unit_amount, currency, status, dives_each, created_at, updated_at) '
        "VALUES ('boats', 't1', 'd1', 'divePackage', 4, 121.8, 'EUR', "
        "'$status', 2, 0, 0)",
      );
      await db.customStatement(
        'INSERT INTO trip_cost_dives (id, trip_cost_id, dive_id, created_at) '
        "VALUES ('l1', 'boats', 'on', 0), ('l2', 'boats', 'plain', 0)",
      );
    }

    setUp(() async {
      await dive('on', cost: 60.9);
      await dive('plain');
      await dive('off', cost: 45);
    });

    test('is not a second source once the line is paid', () async {
      await package('paid');
      final data = await DiveSpendingRepository().load('d1');
      expect(
        {for (final s in data.sources) s.diveId: s.amount},
        {null: closeTo(487.2, 1e-9), 'off': 45},
      );
      final line = data.sources.firstWhere((s) => s.diveId == null);
      expect(line.divesCovered, 8);
      expect(line.lineDiveIds, unorderedEquals(['on', 'plain']));
    });

    test('still counts its own cost while the line is planned', () async {
      await package('planned');
      final data = await DiveSpendingRepository().load('d1');
      expect(
        {for (final s in data.sources) s.diveId: s.amount},
        {'on': 60.9, 'off': 45},
      );
    });

    test('counts its own cost again once it leaves the trip', () async {
      await package('paid');
      await db.customStatement(
        "UPDATE dives SET trip_id = NULL WHERE id = 'on'",
      );
      final data = await DiveSpendingRepository().load('d1');
      expect(data.sources.map((s) => s.diveId), contains('on'));
      expect(data.sources.firstWhere((s) => s.diveId == null).lineDiveIds, [
        'plain',
      ]);
    });

    test('ticks the report when it is put on or taken off', () async {
      await package('paid');
      final tick = expectLater(
        DiveSpendingRepository().watchChanges(),
        emits(anything),
      );
      await db.delete(db.tripCostDives).go();
      await tick;
    });
  });

  group('fill cards (#6093)', () {
    /// A gear item of diver [owner]. Dates are stored as the local midnight
    /// the date picker gives.
    Future<void> item(
      String id, {
      String type = 'fillCard',
      String owner = 'd1',
      double? price = 75,
      DateTime? bought,
      String status = 'active',
      String? center,
    }) => db.customStatement(
      'INSERT INTO equipment (id, diver_id, name, type, status, is_active, '
      'purchase_price, purchase_currency, purchase_date, '
      'seller_dive_center_id, created_at, updated_at) '
      "VALUES ('$id', '$owner', '$id', '$type', '$status', 1, "
      "${price ?? 'NULL'}, 'EUR', ${bought?.millisecondsSinceEpoch ?? 'NULL'}, "
      "${center == null ? 'NULL' : "'$center'"}, "
      '${DateTime(2025, 7, 1, 12).millisecondsSinceEpoch}, 0)',
    );

    test(
      'a card counts once, on the day and at the shop it was bought',
      () async {
        await db.customStatement(
          'INSERT INTO dive_centers (id, name, created_at, updated_at) '
          "VALUES ('c1', 'Dive Shack', 0, 0)",
        );
        // New Year's Day where the diver is, whatever UTC says.
        await item('card', bought: DateTime(2026), center: 'c1');

        final source = (await DiveSpendingRepository().load(
          'd1',
        )).sources.single;
        expect(source.amount, 75);
        expect(source.currency, 'EUR');
        expect(
          (source.date.year, source.date.month, source.date.day),
          (2026, 1, 1),
        );
        expect(source.centerId, 'c1');
        expect(source.tripId, isNull);
        expect(source.diveId, isNull);
      },
    );

    test('with no purchase date it counts when it was added', () async {
      await item('card');
      final source = (await DiveSpendingRepository().load('d1')).sources.single;
      expect((source.date.year, source.date.month), (2025, 7));
    });

    test('a spent card still counts; others\', wanted and other gear do '
        'not', () async {
      await item('retired', price: 10, status: 'retired');
      await item('sold', price: 20, status: 'sold');
      await item('wanted', price: 40, status: 'wanted');
      await item('unpriced', price: null);
      await item('free', price: 0);
      await item('theirs', price: 80, owner: 'd2');
      await item('reg', price: 500, type: 'regulator');
      // Shared with the diver: its owner paid for it.
      await db.customStatement(
        'INSERT INTO equipment_shares (id, equipment_id, diver_id, '
        "created_at) VALUES ('s', 'theirs', 'd1', 0)",
      );

      final data = await DiveSpendingRepository().load('d1');
      expect(data.sources.map((s) => s.amount), unorderedEquals([10, 20]));
    });

    test('its price is in the total and not in the per-dive figure', () async {
      await item('card');
      await db.customStatement(
        'INSERT INTO dives (id, diver_id, dive_date_time, cost, '
        'cost_currency, created_at, updated_at) '
        "VALUES ('own', 'd1', 0, 50, 'EUR', 0, 0)",
      );

      final data = await DiveSpendingRepository().load('d1');
      final eur = buildDiveSpending(
        sources: data.sources,
        loggedDivesByTrip: data.loggedDivesByTrip,
        parentOfTrip: data.parentOfTrip,
        defaultCurrency: 'EUR',
      ).byCurrency.single;
      expect(eur.total, 125);
      expect(eur.perDive, 50);
    });

    test('ticks the report when a price changes', () async {
      await item('card');
      final ticks = <void>[];
      final sub = DiveSpendingRepository().watchChanges().listen(ticks.add);
      addTearDown(sub.cancel);
      await (db.update(db.equipment)..where((t) => t.id.equals('card'))).write(
        const EquipmentCompanion(purchasePrice: Value(90)),
      );
      await pumpEventQueue();
      expect(ticks, isNotEmpty);
    });
  });
}
