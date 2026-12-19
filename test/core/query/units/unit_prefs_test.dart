import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/query/domain/query_value.dart';
import 'package:submersion/core/query/registry/query_field.dart';
import 'package:submersion/core/query/units/unit_prefs.dart';

void main() {
  const imperial = UnitPrefs(
    depth: DepthUnit.feet,
    temperature: TemperatureUnit.fahrenheit,
    pressure: PressureUnit.psi,
    weight: WeightUnit.pounds,
    volume: VolumeUnit.cubicFeet,
  );

  test('an explicit unit wins over the preference', () {
    expect(
      groundToStorage(30, QueryUnit.m, FieldDimension.depth, imperial),
      30,
    );
  });

  test('a bare number takes the preference for its dimension', () {
    expect(
      groundToStorage(100, null, FieldDimension.depth, imperial),
      closeTo(30.48, 0.001),
    );
    expect(
      groundToStorage(50, null, FieldDimension.temperature, imperial),
      closeTo(10, 0.001),
    );
    expect(
      groundToStorage(10, null, FieldDimension.weight, imperial),
      closeTo(4.5359, 0.001),
    );
  });

  test('a unitless dimension is never converted', () {
    expect(groundToStorage(32, null, FieldDimension.percent, imperial), 32);
    expect(
      groundToStorage(32, QueryUnit.ft, FieldDimension.percent, imperial),
      32,
    );
  });

  test('display converts back to the typed unit or the preference', () {
    final (v1, u1) = storageToDisplay(
      30.48,
      QueryUnit.ft,
      FieldDimension.depth,
      kMetricPrefs,
    );
    expect(v1, closeTo(100, 0.001));
    expect(u1, QueryUnit.ft);
    final (v2, u2) = storageToDisplay(30, null, FieldDimension.depth, imperial);
    expect(v2, closeTo(98.425, 0.001));
    expect(u2, isNull);
  });

  test('every dimension grounds and displays in both unit systems', () {
    const cases = <(FieldDimension, QueryUnit, QueryUnit, double, double)>[
      // dimension, metric unit, imperial unit, one imperial, in storage
      (FieldDimension.depth, QueryUnit.m, QueryUnit.ft, 100, 30.48),
      (FieldDimension.temperature, QueryUnit.c, QueryUnit.f, 50, 10),
      (FieldDimension.pressure, QueryUnit.bar, QueryUnit.psi, 145.038, 10),
      (FieldDimension.weight, QueryUnit.kg, QueryUnit.lb, 22.0462, 10),
      (FieldDimension.volume, QueryUnit.l, QueryUnit.cuft, 0.353147, 10),
      (
        FieldDimension.pressureRate,
        QueryUnit.barMin,
        QueryUnit.psiMin,
        14.5038,
        1,
      ),
    ];
    for (final (dim, metric, imp, typedImperial, storage) in cases) {
      expect(dimensionOfUnit(metric), dim);
      expect(dimensionOfUnit(imp), dim);
      // Explicit imperial suffix grounds to storage whatever the prefs say.
      expect(
        groundToStorage(typedImperial, imp, dim, kMetricPrefs),
        closeTo(storage, 0.01),
        reason: '$dim ground',
      );
      // A metric suffix is the identity.
      expect(groundToStorage(storage, metric, dim, imperial), storage);
      // Bare numbers take the preference; display echoes the typed unit.
      expect(
        groundToStorage(typedImperial, null, dim, imperial),
        closeTo(storage, 0.01),
        reason: '$dim bare imperial',
      );
      final (shown, unit) = storageToDisplay(storage, imp, dim, kMetricPrefs);
      expect(shown, closeTo(typedImperial, 0.01), reason: '$dim display');
      expect(unit, imp);
      final (bare, noUnit) = storageToDisplay(storage, null, dim, imperial);
      expect(bare, closeTo(typedImperial, 0.01), reason: '$dim bare display');
      expect(noUnit, isNull);
    }
    expect(dimensionOfUnit(QueryUnit.min), FieldDimension.minutes);
    expect(
      storageToDisplay(12, QueryUnit.min, FieldDimension.minutes, imperial),
      (12.0, null),
    );
  });

  test('a rate field shows its unit per minute', () {
    expect(displaySuffix(FieldDimension.pressureRate, kMetricPrefs), 'bar/min');
    expect(displaySuffix(FieldDimension.pressureRate, imperial), 'psi/min');
    expect(displaySuffix(FieldDimension.percent, kMetricPrefs), '%');
    expect(displaySuffix(FieldDimension.depth, imperial), 'ft');
    expect(displaySuffix(FieldDimension.count, kMetricPrefs), isNull);
  });

  test('rate suffixes are letters only, as the number token allows', () {
    expect(QueryUnit.fromSuffix('barmin'), QueryUnit.barMin);
    expect(QueryUnit.fromSuffix('PSIMIN'), QueryUnit.psiMin);
    expect(
      unitForDimension(FieldDimension.pressureRate, imperial),
      QueryUnit.psiMin,
    );
  });
  group('altitude dimension (#5783)', () {
    const feetAltitude = UnitPrefs(
      depth: DepthUnit.meters,
      temperature: TemperatureUnit.celsius,
      pressure: PressureUnit.bar,
      weight: WeightUnit.kilograms,
      volume: VolumeUnit.liters,
      altitude: AltitudeUnit.feet,
    );

    test('follows the altitude setting, not the depth one', () {
      expect(
        unitForDimension(FieldDimension.altitude, kMetricPrefs),
        QueryUnit.m,
      );
      expect(
        unitForDimension(FieldDimension.altitude, feetAltitude),
        QueryUnit.ft,
      );
      // Depth in feet, altitude left in metres.
      expect(unitForDimension(FieldDimension.altitude, imperial), QueryUnit.m);
    });

    test('a bare number takes the altitude unit; a typed one wins', () {
      expect(
        groundToStorage(2625, null, FieldDimension.altitude, feetAltitude),
        closeTo(800.1, 0.01),
      );
      expect(
        groundToStorage(
          800,
          QueryUnit.m,
          FieldDimension.altitude,
          feetAltitude,
        ),
        800,
      );
    });

    test('shows a stored altitude in the diver unit', () {
      final (shown, unit) = storageToDisplay(
        800,
        null,
        FieldDimension.altitude,
        feetAltitude,
      );
      expect(shown, closeTo(2624.67, 0.01));
      expect(unit, isNull);
      expect(displaySuffix(FieldDimension.altitude, feetAltitude), 'ft');
    });

    test('takes length units only', () {
      expect(unitFitsDimension(QueryUnit.ft, FieldDimension.altitude), isTrue);
      expect(unitFitsDimension(QueryUnit.m, FieldDimension.altitude), isTrue);
      expect(unitFitsDimension(QueryUnit.c, FieldDimension.altitude), isFalse);
      expect(unitFitsDimension(QueryUnit.m, FieldDimension.depth), isTrue);
      expect(unitFitsDimension(QueryUnit.m, FieldDimension.weight), isFalse);
    });
  });
}
