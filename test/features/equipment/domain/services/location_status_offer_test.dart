import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_location.dart';
import 'package:submersion/features/equipment/domain/services/location_status_offer.dart';

void main() {
  const statuses = EquipmentStatus.values;

  test('a service shop offers In Service except from In Service, '
      'Retired or Sold', () {
    for (final status in statuses) {
      final expected =
          {
            EquipmentStatus.inService,
            EquipmentStatus.retired,
            EquipmentStatus.sold,
            EquipmentStatus.wanted,
            EquipmentStatus.rental,
          }.contains(status)
          ? null
          : EquipmentStatus.inService;
      expect(
        offeredStatusAfterMove(EquipmentLocationKind.serviceShop, status),
        expected,
        reason: status.name,
      );
    }
  });

  test(
    'a person offers Loaned Out except from Loaned Out, Retired or Sold',
    () {
      for (final status in statuses) {
        final expected =
            {
              EquipmentStatus.loaned,
              EquipmentStatus.retired,
              EquipmentStatus.sold,
              EquipmentStatus.wanted,
              EquipmentStatus.rental,
            }.contains(status)
            ? null
            : EquipmentStatus.loaned;
        expect(
          offeredStatusAfterMove(EquipmentLocationKind.person, status),
          expected,
          reason: status.name,
        );
      }
    },
  );

  test('storage offers Active only from In Service, Loaned Out or Lost', () {
    for (final status in statuses) {
      final expected =
          {
            EquipmentStatus.inService,
            EquipmentStatus.loaned,
            EquipmentStatus.lost,
          }.contains(status)
          ? EquipmentStatus.active
          : null;
      expect(
        offeredStatusAfterMove(EquipmentLocationKind.storage, status),
        expected,
        reason: status.name,
      );
    }
  });

  test('a dive center offers Active only from In Service, Loaned Out or '
      'Lost, so gear left there keeps its status', () {
    for (final status in statuses) {
      final expected =
          {
            EquipmentStatus.inService,
            EquipmentStatus.loaned,
            EquipmentStatus.lost,
          }.contains(status)
          ? EquipmentStatus.active
          : null;
      expect(
        offeredStatusAfterMove(EquipmentLocationKind.diveCenter, status),
        expected,
        reason: status.name,
      );
    }
  });

  test('other and no location offer Active to loaned gear (#3790)', () {
    expect(
      offeredStatusAfterMove(
        EquipmentLocationKind.other,
        EquipmentStatus.loaned,
      ),
      EquipmentStatus.active,
    );
    expect(
      offeredStatusAfterMove(null, EquipmentStatus.loaned),
      EquipmentStatus.active,
    );
  });

  test('other and no location offer nothing to any other status', () {
    for (final status in statuses) {
      if (status == EquipmentStatus.loaned) continue;
      expect(
        offeredStatusAfterMove(EquipmentLocationKind.other, status),
        isNull,
      );
      expect(offeredStatusAfterMove(null, status), isNull);
    }
  });

  test('rental gear is not tracked by place, so no move offers it a status '
      '(#5838)', () {
    for (final kind in [...EquipmentLocationKind.values, null]) {
      expect(
        offeredStatusAfterMove(kind, EquipmentStatus.rental),
        isNull,
        reason: '$kind',
      );
    }
  });

  test('wanted gear is not owned yet, so no move offers it a status', () {
    for (final kind in [...EquipmentLocationKind.values, null]) {
      expect(
        offeredStatusAfterMove(kind, EquipmentStatus.wanted),
        isNull,
        reason: '$kind',
      );
    }
  });
}
