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

  test('every inland type is one the app has', () {
    expect(kBuiltInSiteTypeIds, containsAll(kInlandSiteTypeIds));
  });
}
