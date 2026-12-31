import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';

import '../../../../helpers/test_database.dart';
import '../records/record_harness.dart';
import 'child_write_harness.dart';

/// A centre's prices and tags, a trip's cost lines and a dive's own cost
/// (issue #5286), written by an agent as the app writes them.
void main() {
  late AppDatabase db;
  late ChildWriteHarness h;

  Future<String> made(String entity, Map<String, Object?> fields) async =>
      (await h.run([createOp(entity, fields)])).created.single.id;

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    h = ChildWriteHarness(db);
    await h.seed();
  });
  tearDown(() => tearDownTestDatabase());

  test('a single dive price on a centre is created and read back', () async {
    final centerId = await made('centers', {'name': 'Blue Ocean'});
    final priceId = await made('center_prices', {
      'center_id': centerId,
      'kind': 'singleDive',
      'amount': 45,
      'currency': 'eur',
    });
    final doc = (await h.one('center_prices', priceId))!;
    expect(doc['amount'], 45.0);
    expect(doc['currency'], 'EUR');
    expect(doc['unit'], 'perDive');
    final center = (await h.records.one(
      'centers',
      centerId,
      diverId: kDiverA,
      include: ['prices'],
    ))!;
    expect((center['prices'] as List).single['id'], priceId);
  });

  test('a price or cost line made without an order goes last', () async {
    // Lists the page saved are numbered from 0; a new row joins the end.
    final centerId = await made('centers', {'name': 'Blue Ocean'});
    final first = await made('center_prices', {
      'center_id': centerId,
      'kind': 'singleDive',
      'amount': 45,
      'sort_order': 0,
    });
    final second = await made('center_prices', {
      'center_id': centerId,
      'kind': 'nitrox',
      'amount': 8,
      'sort_order': 1,
    });
    final third = await made('center_prices', {
      'center_id': centerId,
      'kind': 'boatFee',
      'amount': 20,
    });
    final center = (await h.records.one(
      'centers',
      centerId,
      diverId: kDiverA,
      include: ['prices'],
    ))!;
    expect(
      [for (final p in center['prices'] as List) p['id']],
      [first, second, third],
    );

    final tripId = await made('trips', {
      'name': 'Red Sea',
      'start_date': '2024-03-10',
      'end_date': '2024-03-12',
    });
    final saved = [
      for (final d in ['Package', 'Nitrox'])
        await made('trip_costs', {
          'trip_id': tripId,
          'description': d,
          'unit_amount': 10,
        }),
    ];
    for (final (i, id) in saved.indexed) {
      await (db.update(db.tripCosts)..where((t) => t.id.equals(id))).write(
        TripCostsCompanion(sortOrder: Value(i)),
      );
    }
    final added = await made('trip_costs', {
      'trip_id': tripId,
      'description': 'Park fee',
      'unit_amount': 10,
    });
    final rows =
        await (db.select(db.tripCosts)..orderBy([
              (t) => OrderingTerm.asc(t.sortOrder),
              (t) => OrderingTerm.asc(t.createdAt),
            ]))
            .get();
    expect([for (final r in rows) r.id], [...saved, added]);
  });

  test('a package without a dive count is refused', () async {
    final centerId = await made('centers', {'name': 'Blue Ocean'});
    final plan = await h.preview([
      createOp('center_prices', {
        'center_id': centerId,
        'kind': 'divePackage',
        'amount': 400,
      }),
    ]);
    expect(plan.items.single.block!.reason, BlockReason.invalidValue);
  });

  test(
    'a paid trip cost line belongs to the caller and dates itself',
    () async {
      final tripId = await made('trips', {
        'name': 'Red Sea',
        'start_date': '2024-03-10',
        'end_date': '2024-03-12',
      });
      final lineId = await made('trip_costs', {
        'trip_id': tripId,
        'description': '10-dive package',
        'kind': 'divePackage',
        'unit_amount': 400,
        'currency': 'EUR',
      });
      final doc = (await h.one('trip_costs', lineId))!;
      expect(doc['status'], 'paid');
      expect(doc['paid_on'], '2024-03-10');
      expect(doc['total'], 400.0);
      final row = await (db.select(
        db.tripCosts,
      )..where((t) => t.id.equals(lineId))).getSingle();
      expect(row.diverId, kDiverA);
      expect(await h.one('trip_costs', lineId, diverId: kDiverB), isNull);
    },
  );

  test('a dive gets its own cost', () async {
    await h.run([
      updateOp('dives', 'd1', {'cost': 45, 'cost_currency': 'EUR'}),
    ]);
    final doc = (await h.one('dives', 'd1'))!;
    expect(doc['cost'], 45.0);
    expect(doc['cost_currency'], 'EUR');
  });

  test('a centre takes centre tags and refuses others', () async {
    final centerId = await made('centers', {'name': 'Blue Ocean'});
    final avoid = await made('tags', {
      'name': 'Avoid',
      'scopes': ['centers'],
    });
    final diveOnly = await made('tags', {
      'name': 'Night',
      'scopes': ['dives'],
    });
    Map<String, Object?> tag(String id) => {
      'op': 'update',
      'entity': 'centers',
      'id': centerId,
      'relations': {
        'tags': {
          'add': [id],
        },
      },
    };
    await h.run([tag(avoid)]);
    final doc = (await h.records.one(
      'centers',
      centerId,
      diverId: kDiverA,
      include: ['tags'],
    ))!;
    expect((doc['tags'] as List).single['id'], avoid);

    final plan = await h.preview([tag(diveOnly)]);
    expect(plan.items.single.block!.reason, BlockReason.invalidValue);
  });

  test('agent dates are stored as their calendar day', () async {
    final centerId = await made('centers', {'name': 'Blue Ocean'});
    await h.run([
      updateOp('centers', centerId, {'prices_as_of': '2026-03-01'}),
    ]);
    expect((await h.one('centers', centerId))!['prices_as_of'], '2026-03-01');
    final tripId = await made('trips', {
      'name': 'Red Sea',
      'start_date': '2024-03-10',
      'end_date': '2024-03-12',
    });
    final lineId = await made('trip_costs', {
      'trip_id': tripId,
      'unit_amount': 25,
      'paid_on': '2024-03-11',
    });
    expect((await h.one('trip_costs', lineId))!['paid_on'], '2024-03-11');
  });
}
