import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/trips/data/repositories/trip_cost_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';

import '../../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late TripCostRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = TripCostRepository();
    for (final d in ['d1', 'd2']) {
      await db.customStatement(
        'INSERT INTO divers (id, name, created_at, updated_at) '
        "VALUES ('$d', '$d', 0, 0)",
      );
    }
    await db.customStatement(
      'INSERT INTO trips (id, name, start_date, end_date, created_at, '
      "updated_at, diver_id) VALUES ('t1', 'Red Sea', 0, 0, 0, 0, 'd1')",
    );
    await db.customStatement(
      'INSERT INTO trips (id, name, start_date, end_date, created_at, '
      "updated_at, diver_id, parent_trip_id) "
      "VALUES ('side', 'Dahab days', 0, 0, 0, 0, 'd1', 't1')",
    );
  });
  tearDown(tearDownTestDatabase);

  TripCost cost({
    String id = '',
    String tripId = 't1',
    String diverId = 'd1',
    TripCostStatus status = TripCostStatus.paid,
    double unitAmount = 400,
    DateTime? paidOn,
    String notes = '',
  }) => TripCost(
    id: id,
    tripId: tripId,
    diverId: diverId,
    kind: PriceKind.divePackage,
    description: '10-dive package',
    notes: notes,
    unitAmount: unitAmount,
    currency: 'EUR',
    status: status,
    paidOn: paidOn,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  Future<int> count(String sql, List<String> args) async =>
      (await db
              .customSelect(
                sql,
                variables: [for (final a in args) Variable<String>(a)],
              )
              .getSingle())
          .read<int>('n');

  test('create stores the line, marks it pending and keeps paidOn', () async {
    final paidOn = DateTime.utc(2026, 11, 3);
    final created = await repository.create(cost(paidOn: paidOn));
    expect(created.id, isNotEmpty);
    expect(created.total, 400);
    expect(created.paidOn, paidOn);
    expect(
      await count(
        "SELECT COUNT(*) AS n FROM sync_records WHERE entity_type = "
        "'tripCosts' AND record_id = ? AND sync_status = 'pending'",
        [created.id],
      ),
      1,
    );
  });

  test('create and reload preserves a price description in notes', () async {
    final created = await repository.create(
      cost(id: 'price-line', notes: 'Includes BCD and regulator'),
    );

    final reloaded = (await repository.getForTrip('t1', diverId: 'd1')).single;
    expect(reloaded.id, created.id);
    expect(reloaded.notes, 'Includes BCD and regulator');
  });

  test('other diver lines are hidden', () async {
    await repository.create(cost(id: 'mine'));
    await repository.create(cost(id: 'theirs', diverId: 'd2'));
    expect(
      (await repository.getForTrip('t1', diverId: 'd1')).map((c) => c.id),
      ['mine'],
    );
    expect(
      (await repository.getForTrip('t1', diverId: 'd2')).map((c) => c.id),
      ['theirs'],
    );
  });

  test(
    'a trip counts its side trips lines, a side trip only its own',
    () async {
      await repository.create(cost(id: 'parent'));
      await repository.create(cost(id: 'child', tripId: 'side'));
      expect(
        (await repository.getForTrip('t1', diverId: 'd1')).map((c) => c.id),
        unorderedEquals(['parent', 'child']),
      );
      expect(
        (await repository.getForTrip('side', diverId: 'd1')).map((c) => c.id),
        ['child'],
      );
      expect(
        (await repository.getForTrip(
          't1',
          diverId: 'd1',
          includeSideTrips: false,
        )).map((c) => c.id),
        ['parent'],
      );
    },
  );

  test('update marks a planned line paid', () async {
    final created = await repository.create(
      cost(id: 'p', status: TripCostStatus.planned),
    );
    final paidOn = DateTime.utc(2026, 11, 5);
    await repository.update(
      created.copyWith(status: TripCostStatus.paid, paidOn: paidOn),
    );
    final read = await repository.getById('p');
    expect(read!.status, TripCostStatus.paid);
    expect(read.paidOn, paidOn);
  });

  test('deleting the trip tombstones its lines', () async {
    await repository.create(cost(id: 'k1'));
    await repository.create(cost(id: 'k2', diverId: 'd2'));
    await TripRepository().deleteTrip('t1');
    expect(await repository.getById('k1'), isNull);
    expect(
      await count(
        "SELECT COUNT(*) AS n FROM deletion_log WHERE entity_type = "
        "'tripCosts' AND record_id IN (?, ?)",
        ['k1', 'k2'],
      ),
      2,
    );
  });

  test('delete removes one line and tombstones it', () async {
    await repository.create(cost(id: 'k1'));
    await repository.delete('k1');
    expect(await repository.getById('k1'), isNull);
  });
}
