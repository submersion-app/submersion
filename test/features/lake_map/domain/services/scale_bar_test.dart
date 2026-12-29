import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/lake_map/domain/services/scale_bar.dart';

void main() {
  String? label(double meters, DistanceUnit unit) =>
      scaleBarStep(meters, unit)?.label;

  test(
    'takes the longest round length that fits, in metres and kilometres',
    () {
      const km = DistanceUnit.kilometers;
      expect(label(4.9, km), '2 m');
      expect(label(5, km), '5 m');
      expect(label(199, km), '100 m');
      expect(label(999, km), '500 m');
      expect(label(1000, km), '1 km');
      expect(label(26000, km), '20 km');
      expect(scaleBarStep(199, km)!.meters, 100);
    },
  );

  test('uses feet and miles for a diver in miles', () {
    const mi = DistanceUnit.miles;
    expect(label(100, mi), '200 ft');
    expect(scaleBarStep(100, mi)!.meters, closeTo(60.96, 0.01));
    expect(label(1609, mi), '5000 ft');
    expect(label(1610, mi), '1 mi');
    expect(scaleBarStep(1610, mi)!.meters, closeTo(1609.344, 0.001));
  });

  test('has nothing to say without an extent', () {
    for (final meters in [0.0, -1.0, double.nan, double.infinity]) {
      expect(scaleBarStep(meters, DistanceUnit.kilometers), isNull);
    }
  });
}
