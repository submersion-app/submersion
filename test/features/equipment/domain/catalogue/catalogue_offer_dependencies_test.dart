import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_offer_dependencies.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// A catalogue review never applies a DIN thread the save would drop
/// (issue #5808): the thread row goes with a DIN connection.
void main() {
  const dst = EquipmentCatalogueRecord(
    id: 'apeks-dst',
    manufacturer: 'Apeks',
    model: 'DST',
    type: EquipmentType.firstStage,
    attributes: {'connection': 'din', 'din_thread': 'm26x2'},
  );

  EquipmentItem firstStage({String? connection}) => EquipmentItem(
    id: 'e1',
    name: 'Stage reg',
    type: EquipmentType.firstStage,
    brand: 'Apeks',
    model: 'DST',
    attributes: [
      if (connection != null)
        EquipmentAttribute(
          id: 'a-connection',
          equipmentId: 'e1',
          key: 'connection',
          valueText: connection,
        ),
    ],
  );

  CatalogueOfferRow row(CatalogueOffer offer, String field) =>
      offer.rows.firstWhere((r) => r.fieldName == field);

  test('an empty item starts with both connection and thread ticked', () {
    final offer = offerFor(firstStage(), dst);
    expect(row(offer, 'connection').startTicked, isTrue);
    expect(row(offer, 'din_thread').startTicked, isTrue);
  });

  test('a yoke item does not start with the thread ticked', () {
    final offer = offerFor(firstStage(connection: 'yoke'), dst);
    expect(row(offer, 'connection').startTicked, isFalse);
    expect(row(offer, 'din_thread').startTicked, isFalse);
  });

  test('a DIN item starts with the thread ticked and no connection row', () {
    final offer = offerFor(firstStage(connection: 'din'), dst);
    expect(offer.rows.any((r) => r.fieldName == 'connection'), isFalse);
    expect(row(offer, 'din_thread').startTicked, isTrue);
  });

  group('a record that states a thread but no connection', () {
    const threadOnly = EquipmentCatalogueRecord(
      id: 'thread-only',
      manufacturer: 'Apeks',
      model: 'DST',
      type: EquipmentType.firstStage,
      attributes: {'din_thread': 'm26x2'},
    );

    bool offersThread(EquipmentItem item) =>
        offerFor(item, threadOnly).rows.any((r) => r.fieldName == 'din_thread');

    test('offers it to a DIN item', () {
      expect(offersThread(firstStage(connection: 'din')), isTrue);
    });

    test('does not offer it to a yoke item', () {
      expect(offersThread(firstStage(connection: 'yoke')), isFalse);
    });

    test('does not offer it to an item with no connection', () {
      expect(offersThread(firstStage()), isFalse);
    });
  });

  test('a DIN item keeps the thread when the record says yoke', () {
    // The record's own connection would not meet the thread, but the
    // item's DIN connection does while the Connection row stays unticked.
    const yokeRecord = EquipmentCatalogueRecord(
      id: 'yoke-record',
      manufacturer: 'Apeks',
      model: 'DST',
      type: EquipmentType.firstStage,
      attributes: {'connection': 'yoke', 'din_thread': 'g58_300'},
    );
    final offer = offerFor(firstStage(connection: 'din'), yokeRecord);
    expect(row(offer, 'connection').startTicked, isFalse);
    expect(row(offer, 'din_thread').startTicked, isTrue);
  });

  group('catalogueTicksToggled', () {
    final offer = offerFor(firstStage(connection: 'yoke'), dst);

    test('ticking the thread also ticks a DIN connection row', () {
      expect(catalogueTicksToggled(offer, const {}, 'din_thread'), {
        'din_thread',
        'connection',
      });
    });

    test('unticking the connection also unticks the thread', () {
      expect(
        catalogueTicksToggled(offer, const {
          'connection',
          'din_thread',
        }, 'connection'),
        isEmpty,
      );
    });

    test('unticking the thread leaves the connection ticked', () {
      expect(
        catalogueTicksToggled(offer, const {
          'connection',
          'din_thread',
        }, 'din_thread'),
        {'connection'},
      );
    });

    test('a field with no dependency toggles alone', () {
      expect(catalogueTicksToggled(offer, const {}, 'connection'), {
        'connection',
      });
    });

    test('ticking a yoke connection unticks the thread it would drop', () {
      const yokeRecord = EquipmentCatalogueRecord(
        id: 'yoke-record',
        manufacturer: 'Apeks',
        model: 'DST',
        type: EquipmentType.firstStage,
        attributes: {'connection': 'yoke', 'din_thread': 'g58_300'},
      );
      final dinOffer = offerFor(firstStage(connection: 'din'), yokeRecord);
      expect(
        catalogueTicksToggled(dinOffer, const {'din_thread'}, 'connection'),
        {'connection'},
      );
    });

    test('ticking the thread unticks a yoke connection that would drop it', () {
      const yokeRecord = EquipmentCatalogueRecord(
        id: 'yoke-record',
        manufacturer: 'Apeks',
        model: 'DST',
        type: EquipmentType.firstStage,
        attributes: {'connection': 'yoke', 'din_thread': 'g58_300'},
      );
      final dinOffer = offerFor(firstStage(connection: 'din'), yokeRecord);
      // The item's own DIN connection stays, which keeps the thread.
      expect(
        catalogueTicksToggled(dinOffer, const {'connection'}, 'din_thread'),
        {'din_thread'},
      );
    });
  });
}
