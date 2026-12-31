import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_conversion_repository.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/buddies/domain/entities/legacy_buddy_conversion.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';

import '../../../../helpers/test_database.dart';
import '../../../media/data/repositories/species_photo_fixtures.dart';

/// Sold gear keeps its buyer's name when the buddy or centre that bought it
/// goes (issue #6254), as it keeps its seller's.
void main() {
  late AppDatabase db;
  const stale = 1000;

  setUp(() async {
    db = await setUpTestDatabase();
    await insertTestDiver('me');
    await insertTestBuddy(id: 'anna', name: 'Anna Berg', diverId: 'me');
    await insertTestBuddy(id: 'sam', name: 'Sam Holm', diverId: 'me');
    await db.customStatement(
      'INSERT INTO dive_centers (id, diver_id, name, created_at, updated_at) '
      "VALUES ('anchor', 'me', 'Anchor Dive', 0, 0)",
    );
  });
  tearDown(tearDownTestDatabase);

  Future<void> insertItem({
    String? buyer,
    String? buyerCenter,
    String? seller,
    String? sellerCenter,
    String? buyerName,
  }) async {
    await db
        .into(db.equipment)
        .insert(
          EquipmentCompanion.insert(
            id: 'reg',
            diverId: const Value('me'),
            name: 'Reg',
            type: 'regulator',
            status: const Value('sold'),
            buyerBuddyId: Value(buyer),
            buyerDiveCenterId: Value(buyerCenter),
            sellerBuddyId: Value(seller),
            sellerDiveCenterId: Value(sellerCenter),
            createdAt: stale,
            updatedAt: stale,
          ),
        );
    if (buyerName != null) {
      await db
          .into(db.equipmentAttributes)
          .insert(
            EquipmentAttributesCompanion.insert(
              id: 'attr_reg_buyer',
              equipmentId: 'reg',
              attrKey: 'buyer',
              valueText: Value(buyerName),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
    }
  }

  Future<EquipmentData> item() =>
      (db.select(db.equipment)..where((t) => t.id.equals('reg'))).getSingle();

  Future<Map<String, String?>> names() async => {
    for (final row in await db.select(db.equipmentAttributes).get())
      row.attrKey: row.valueText,
  };

  Future<void> expectTyped(String buyer) async {
    final row = await item();
    expect(row.buyerBuddyId, isNull);
    expect(row.buyerDiveCenterId, isNull);
    expect(row.updatedAt, greaterThan(stale));
    expect((await names())['buyer'], buyer);
    final pending = {
      for (final r in await db.select(db.syncRecords).get())
        (r.entityType, r.recordId),
    };
    expect(pending, contains(('equipment', 'reg')));
    expect(pending, contains(('equipmentAttributes', 'attr_reg_buyer')));
  }

  group('delete paths keep the buyer', () {
    test('deleteBuddy', () async {
      await insertItem(buyer: 'anna', buyerName: 'Anna');
      await BuddyRepository().deleteBuddy('anna');
      await expectTyped('Anna Berg');
    });

    test('bulkDeleteBuddies', () async {
      await insertItem(buyer: 'sam');
      await BuddyRepository().bulkDeleteBuddies(['anna', 'sam']);
      await expectTyped('Sam Holm');
    });

    test('undoing a legacy buddy conversion', () async {
      await insertItem(buyer: 'anna');
      await BuddyConversionRepository().undo(
        const ConversionReceipt(diverId: 'me', createdBuddyIds: ['anna']),
      );
      await expectTyped('Anna Berg');
    });

    for (final (what, buddy, center, name) in [
      ('buddy', 'anna', null, 'Anna Berg'),
      ('centre', null, 'anchor', 'Anchor Dive'),
    ]) {
      test('deleteDiver: another profile\'s gear keeps the $what', () async {
        await insertTestDiver('you');
        await insertItem(buyer: buddy, buyerCenter: center);
        await db.customStatement("UPDATE equipment SET diver_id = 'you'");
        await DiverRepository().deleteDiver('me');
        await expectTyped(name);
      });
    }

    test('deleteDiveCenter', () async {
      await insertItem(buyerCenter: 'anchor');
      await DiveCenterRepository().deleteDiveCenter('anchor');
      await expectTyped('Anchor Dive');
    });

    test('a buddy who both sold and bought it is kept as both', () async {
      await insertItem(buyer: 'anna', seller: 'anna');
      await BuddyRepository().deleteBuddy('anna');
      await expectTyped('Anna Berg');
      expect((await item()).sellerBuddyId, isNull);
      expect((await names())['retailer'], 'Anna Berg');
    });

    test('a deleted buyer leaves the centre that sold it linked', () async {
      await insertItem(buyer: 'anna', sellerCenter: 'anchor');
      await BuddyRepository().deleteBuddy('anna');
      expect((await item()).sellerDiveCenterId, 'anchor');
    });
  });

  group('buddy merge', () {
    Future<BuddyMergeResult> merge() async {
      final repo = BuddyRepository();
      final survivor = (await repo.getBuddyById('anna'))!;
      return (await repo.mergeBuddies(
        mergedBuddy: survivor,
        buddyIds: ['anna', 'sam'],
      ))!;
    }

    test('moves the buyer to the survivor, and undo puts it back', () async {
      await insertItem(buyer: 'sam', buyerName: 'Sam', seller: 'sam');

      final result = await merge();
      expect((await item()).buyerBuddyId, 'anna');
      expect((await item()).sellerBuddyId, 'anna');
      expect(await names(), {'buyer': 'Anna Berg', 'retailer': 'Anna Berg'});

      await BuddyRepository().undoMerge(result.snapshot!);
      expect((await item()).buyerBuddyId, 'sam');
      expect((await item()).sellerBuddyId, 'sam');
      expect(await names(), {'buyer': 'Sam'});
    });
  });
}
