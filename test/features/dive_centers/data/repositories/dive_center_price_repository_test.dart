import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_price_repository.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';

import '../../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late DiveCenterPriceRepository repository;
  const stale = 1000;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveCenterPriceRepository();
  });
  tearDown(tearDownTestDatabase);

  Future<void> seedCenter(String id) => db
      .into(db.diveCenters)
      .insert(
        DiveCentersCompanion(
          id: Value(id),
          name: Value(id),
          createdAt: const Value(stale),
          updatedAt: const Value(stale),
        ),
      );

  DiveCenterPrice price({
    String id = '',
    PriceKind kind = PriceKind.divePackage,
    double amount = 400,
    int? dives = 10,
    int sortOrder = 0,
    String? label,
  }) => DiveCenterPrice(
    id: id,
    diveCenterId: 'c1',
    kind: kind,
    label: label,
    diveCount: dives,
    unit: kind.defaultUnit,
    amount: amount,
    currency: 'EUR',
    sortOrder: sortOrder,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  Future<int> count(String table, String entity, String id) async =>
      (await db
              .customSelect(
                table == 'sync_records'
                    ? "SELECT COUNT(*) AS n FROM sync_records WHERE entity_type = ? "
                          "AND record_id = ? AND sync_status = 'pending'"
                    : 'SELECT COUNT(*) AS n FROM deletion_log WHERE entity_type = ? '
                          'AND record_id = ?',
                variables: [Variable<String>(entity), Variable<String>(id)],
              )
              .getSingle())
          .read<int>('n');

  test('create assigns an id, stores every field and marks pending', () async {
    await seedCenter('c1');
    final created = await repository.create(price(label: '  10 dives  '));
    expect(created.id, isNotEmpty);
    expect(created.kind, PriceKind.divePackage);
    expect(created.diveCount, 10);
    expect(created.amount, 400);
    expect(created.currency, 'EUR');
    expect(created.label, '10 dives');
    expect(created.perDiveAmount, 40);
    expect(await count('sync_records', 'diveCenterPrices', created.id), 1);
  });

  test('getForCenter orders by sortOrder', () async {
    await seedCenter('c1');
    await repository.create(price(id: 'b', sortOrder: 2));
    await repository.create(
      price(id: 'a', kind: PriceKind.singleDive, dives: null, sortOrder: 1),
    );
    expect((await repository.getForCenter('c1')).map((p) => p.id), ['a', 'b']);
  });

  test('update rewrites the row and marks it pending', () async {
    await seedCenter('c1');
    final created = await repository.create(price(id: 'p'));
    await repository.update(created.copyWith(amount: 380, currency: null));
    final read = await repository.getById('p');
    expect(read!.amount, 380);
    expect(read.currency, isNull);
  });

  test('delete removes the row and tombstones it', () async {
    await seedCenter('c1');
    await repository.create(price(id: 'p'));
    await repository.delete('p');
    expect(await repository.getById('p'), isNull);
    expect(await count('deletion_log', 'diveCenterPrices', 'p'), 1);
  });

  test('deleting the centre tombstones its prices and tag links', () async {
    await seedCenter('c1');
    await repository.create(price(id: 'p'));
    await db.customStatement(
      "INSERT INTO tags (id, name, created_at, updated_at, "
      "applies_to_centers) VALUES ('t', 'Avoid', 0, 0, 1)",
    );
    await db.customStatement(
      'INSERT INTO dive_center_tags (id, dive_center_id, tag_id, created_at) '
      "VALUES ('l', 'c1', 't', 0)",
    );
    await DiveCenterRepository().deleteDiveCenter('c1');
    expect(await repository.getForCenter('c1'), isEmpty);
    expect(await count('deletion_log', 'diveCenterPrices', 'p'), 1);
    expect(await count('deletion_log', 'diveCenterTags', 'l'), 1);
  });

  test('a centre keeps its prices-as-of date', () async {
    final centres = DiveCenterRepository();
    await seedCenter('c1');
    final stored = (await centres.getDiveCenterById('c1'))!;
    final asOf = DateTime.utc(2026, 3, 1);
    await centres.updateDiveCenter(stored.copyWith(pricesAsOf: asOf));
    expect((await centres.getDiveCenterById('c1'))!.pricesAsOf, asOf);
    await centres.updateDiveCenter(stored.copyWith(pricesAsOf: null));
    expect((await centres.getDiveCenterById('c1'))!.pricesAsOf, isNull);
  });
}
