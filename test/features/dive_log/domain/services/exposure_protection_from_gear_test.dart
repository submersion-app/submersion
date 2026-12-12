import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/exposure_protection_from_gear.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';

EquipmentItem _suit(
  String id,
  EquipmentType type, {
  String? style,
  double? mm,
  bool custom = false,
}) => EquipmentItem(
  id: id,
  name: 'Suit $id',
  type: type,
  attributes: [
    if (mm != null)
      EquipmentAttribute(
        id: '$id-mm',
        equipmentId: id,
        key: EquipmentAttrKeys.thicknessMm,
        valueNum: mm,
      ),
    if (style != null)
      EquipmentAttribute(
        id: '$id-style',
        equipmentId: id,
        key: EquipmentAttrKeys.suitStyle,
        isCustom: custom,
        valueText: style,
      ),
  ],
);

/// A suit in a dive's gear decides its exposure protection (issue #5144).
void main() {
  final bare = Dive(id: 'd', dateTime: DateTime.utc(2026, 4, 1, 9));
  Dive wearing(List<EquipmentItem> items, {ExposureProtection? own}) =>
      bare.copyWith(gear: looseGear(items), exposureProtection: own);

  group('a single suit', () {
    test('a drysuit is a drysuit', () {
      final d = wearing([_suit('a', EquipmentType.drysuit)]);
      expect(d.gearExposureProtection, ExposureProtection.drysuit);
    });

    test('a wetsuit takes its style', () {
      for (final (style, want) in [
        ('shorty', ExposureProtection.shorty),
        ('semi_dry', ExposureProtection.semiDry),
        ('full', ExposureProtection.wetsuit),
        ('two_piece', ExposureProtection.wetsuit),
        (' semi_dry ', ExposureProtection.semiDry),
        (null, ExposureProtection.wetsuit),
      ]) {
        final d = wearing([_suit('a', EquipmentType.wetsuit, style: style)]);
        expect(d.gearExposureProtection, want, reason: '$style');
      }
    });

    test('a custom field named like the style is not the style', () {
      final d = wearing([
        _suit('a', EquipmentType.wetsuit, style: 'shorty', custom: true),
      ]);
      expect(d.gearExposureProtection, ExposureProtection.wetsuit);
    });

    test('gear with no suit decides nothing', () {
      final d = wearing([
        const EquipmentItem(id: 'h', name: 'Hood', type: EquipmentType.hood),
      ]);
      expect(d.exposureSuit, isNull);
      expect(d.gearExposureProtection, isNull);
    });
  });

  group('several suits', () {
    test('the warmest wins, whatever the gear order', () {
      final shorty = _suit('s', EquipmentType.wetsuit, style: 'shorty');
      final full = _suit('w', EquipmentType.wetsuit, style: 'full');
      final semi = _suit('m', EquipmentType.wetsuit, style: 'semi_dry');
      final dry = _suit('d', EquipmentType.drysuit);
      expect(wearing([shorty, dry, full]).exposureSuit, dry);
      expect(wearing([full, semi, shorty]).exposureSuit, semi);
      expect(wearing([shorty, full]).exposureSuit, full);
      // Of two suits of one kind, the thicker, as the Insights chart picks.
      final full3 = _suit('w3', EquipmentType.wetsuit, style: 'full', mm: 3);
      final full7 = _suit('w7', EquipmentType.wetsuit, style: 'full', mm: 7);
      expect(wearing([full3, full7]).exposureSuit, full7);
      expect(wearing([full7, full3]).exposureSuit, full7);
      expect(wearing([full, full3]).exposureSuit, full3);
      expect(
        wearing([semi, dry]).gearExposureProtection,
        ExposureProtection.drysuit,
      );
    });
  });

  group('the effective protection', () {
    test('the gear wins over the dive\'s own pick', () {
      final d = wearing([
        _suit('a', EquipmentType.drysuit),
      ], own: ExposureProtection.shorty);
      expect(d.effectiveExposureProtection, ExposureProtection.drysuit);
      expect(d.exposureProtection, ExposureProtection.shorty);
    });

    test('with no suit in the gear the dive\'s own pick shows', () {
      final d = wearing(const [], own: ExposureProtection.none);
      expect(d.effectiveExposureProtection, ExposureProtection.none);
      expect(bare.effectiveExposureProtection, isNull);
    });
  });
}
