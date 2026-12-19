import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/unit_converter/domain/common_values.dart';
import 'package:submersion/features/unit_converter/domain/converter_category.dart';

void main() {
  const expected = {
    ConverterCategory.depth: ([5, 18, 30, 40], [15, 60, 100, 130]),
    ConverterCategory.pressure: ([50, 200, 232, 300], [725, 3000, 3442, 4351]),
    ConverterCategory.temperature: ([4, 10, 20, 28], [39, 50, 68, 82]),
    ConverterCategory.weight: ([2, 4, 6, 8], [4, 10, 14, 20]),
    ConverterCategory.gasVolume: ([1000, 2000, 2400, 3000], [40, 63, 80, 100]),
    ConverterCategory.altitude: (
      [300, 700, 1000, 2000],
      [1000, 2300, 3000, 6000],
    ),
    ConverterCategory.distance: ([1, 5, 10, 50], [1, 3, 5, 25]),
  };

  for (final MapEntry(key: category, value: (metric, imperial))
      in expected.entries) {
    test('${category.name} in metric and imperial', () {
      expect(commonValuesFor(category, metric: true), metric);
      expect(commonValuesFor(category, metric: false), imperial);
    });
  }

  test('cylinder and SAC / RMV have no common values', () {
    for (final c in [ConverterCategory.cylinder, ConverterCategory.sacRmv]) {
      expect(() => commonValuesFor(c, metric: true), throwsArgumentError);
    }
  });
}
