import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';

import '../../../helpers/test_database.dart';

/// A gear sale (v780, issue #6254) in sync: price, currency and buyer links
/// travel with the equipment row, and an older peer's row leaves them alone.
void main() {
  late AppDatabase db;
  late SyncDataSerializer serializer;

  const sale = {
    'buyerBuddyId': 'anna',
    'buyerDiveCenterId': null,
    'salePrice': 250.0,
    'saleCurrency': 'EUR',
  };

  Map<String, dynamic> item({
    Map<String, Object?> sale = const {},
    int updatedAt = 2,
  }) => {
    'id': 'reg',
    'name': 'Reg',
    'type': 'regulator',
    'status': 'sold',
    'purchaseCurrency': 'USD',
    'notes': '',
    'isActive': false,
    'createdAt': 1,
    'updatedAt': updatedAt,
    'hlc': null,
    ...sale,
  };

  setUp(() async {
    db = await setUpTestDatabase();
    serializer = SyncDataSerializer();
    await db
        .into(db.buddies)
        .insert(
          BuddiesCompanion.insert(
            id: 'anna',
            name: 'Anna',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await serializer.upsertRecord('equipment', item(sale: sale));
  });
  tearDown(tearDownTestDatabase);

  Future<Map<String, Object?>> storedSale() async {
    final row = await serializer.fetchRecord('equipment', 'reg');
    return {for (final key in sale.keys) key: row?[key]};
  }

  test('a pulled row carries the sale', () async {
    expect(await storedSale(), sale);
  });

  test('explicit nulls clear it', () async {
    await serializer.upsertRecord(
      'equipment',
      item(sale: {for (final key in sale.keys) key: null}),
    );
    expect(await storedSale(), {for (final key in sale.keys) key: null});
  });

  test('a row from a peer before v780 keeps the local sale', () async {
    await serializer.upsertRecords('equipment', [item(updatedAt: 3)]);
    expect(await storedSale(), sale);
  });

  test('a tombstoned buyer clears the link, not the item', () {
    final refs = SyncService.parentRefs['equipment'];
    expect(
      refs,
      contains((field: 'buyerBuddyId', parent: 'buddies', nullable: true)),
    );
    expect(
      refs,
      contains((
        field: 'buyerDiveCenterId',
        parent: 'diveCenters',
        nullable: true,
      )),
    );
  });
}
