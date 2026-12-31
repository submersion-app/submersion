import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/site_type_seed.dart';
import 'package:submersion/features/dive_sites/domain/services/inland_site_types.dart';

void main() {
  test('an inland type stands in for a water type that is not recorded', () {
    expect(waterTypeOrInland(null, ['cave', 'cenote']), WaterType.fresh);
    expect(waterTypeOrInland(null, ['reef']), isNull);
    expect(waterTypeOrInland(null, const []), isNull);
  });

  test('a recorded water type stands', () {
    expect(waterTypeOrInland(WaterType.salt, ['cenote']), WaterType.salt);
    expect(waterTypeOrInland(WaterType.brackish, ['lake']), WaterType.brackish);
  });

  test('fresh water is enclosed at any inland type but a lake', () {
    for (final water in [WaterType.fresh, null]) {
      for (final type in ['quarry', 'river', 'spring', 'cenote', 'pool']) {
        expect(isEnclosedWater(water, ['wreck', type]), isTrue, reason: type);
      }
      expect(isEnclosedWater(water, ['lake']), isFalse);
      expect(isEnclosedWater(water, ['lake', 'quarry']), isFalse);
      expect(isEnclosedWater(water, ['wreck']), isFalse);
      expect(isEnclosedWater(water, const []), isFalse);
    }
  });

  test('salt water is enclosed where it cannot open into the sea', () {
    for (final water in [WaterType.salt, WaterType.brackish]) {
      // The Grevelingen is a salt lake behind a dam, beside the North Sea.
      for (final type in ['lake', 'quarry', 'cenote', 'pool']) {
        expect(isEnclosedWater(water, ['cave', type]), isTrue, reason: type);
      }
      for (final type in ['river', 'spring', 'reef']) {
        expect(isEnclosedWater(water, [type]), isFalse, reason: type);
      }
      expect(isEnclosedWater(water, const []), isFalse);
    }
  });

  test('every inland type is one the app has', () {
    expect(kBuiltInSiteTypeIds, containsAll(kInlandSiteTypeIds));
  });
}
