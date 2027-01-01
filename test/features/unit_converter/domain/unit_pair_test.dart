import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/unit_converter/domain/converter_category.dart';
import 'package:submersion/features/unit_converter/domain/unit_pair.dart';

const _plain = [
  ConverterCategory.depth,
  ConverterCategory.pressure,
  ConverterCategory.temperature,
  ConverterCategory.weight,
  ConverterCategory.gasVolume,
  ConverterCategory.altitude,
  ConverterCategory.distance,
];

void main() {
  group('unitPairFor', () {
    test('converts the numbers a diver meets', () {
      expect(
        unitPairFor(ConverterCategory.pressure).toMetric(3000),
        closeTo(206.84, 0.01),
      );
      expect(
        unitPairFor(ConverterCategory.depth).toMetric(95),
        closeTo(28.96, 0.01),
      );
      expect(
        unitPairFor(ConverterCategory.temperature).toImperial(-2),
        closeTo(28.4, 0.01),
      );
      expect(
        unitPairFor(ConverterCategory.temperature).toMetric(78),
        closeTo(25.56, 0.01),
      );
      expect(
        unitPairFor(ConverterCategory.altitude).toImperial(-430),
        closeTo(-1410.76, 0.01),
      );
      expect(
        unitPairFor(ConverterCategory.weight).toMetric(14),
        closeTo(6.35, 0.01),
      );
    });

    test('allows negatives only for temperature and altitude', () {
      for (final c in _plain) {
        expect(
          unitPairFor(c).allowNegative,
          c == ConverterCategory.temperature || c == ConverterCategory.altitude,
          reason: c.name,
        );
      }
    });

    test('every plain pair round-trips', () {
      for (final c in _plain) {
        final pair = unitPairFor(c);
        for (final x in [-40.0, 0.0, 1.5, 207.0, 6000.0]) {
          expect(
            pair.toMetric(pair.toImperial(x)),
            closeTo(x, 1e-9),
            reason: '${c.name} $x',
          );
        }
      }
    });

    test('labels each side with the app unit symbols', () {
      final pressure = unitPairFor(ConverterCategory.pressure);
      expect(pressure.metricSymbol, PressureUnit.bar.symbol);
      expect(pressure.imperialSymbol, PressureUnit.psi.symbol);
    });

    test('knows which side is the diver own unit', () {
      const settings = AppSettings(pressureUnit: PressureUnit.psi);
      expect(
        unitPairFor(ConverterCategory.pressure).isMetricYours(settings),
        isFalse,
      );
      expect(
        unitPairFor(ConverterCategory.depth).isMetricYours(settings),
        settings.depthUnit == DepthUnit.meters,
      );
    });

    test('has no plain pair for the dive-aware categories', () {
      expect(
        () => unitPairFor(ConverterCategory.cylinder),
        throwsArgumentError,
      );
      expect(() => unitPairFor(ConverterCategory.sacRmv), throwsArgumentError);
    });
  });

  group('ConverterCategory ids', () {
    test('round-trip through fromId', () {
      for (final c in ConverterCategory.values) {
        expect(ConverterCategory.fromId(c.id), c);
      }
      expect(ConverterCategory.fromId('sac-rmv'), ConverterCategory.sacRmv);
      expect(ConverterCategory.gasVolume.id, 'gas-volume');
    });

    test('unknown or missing ids give null', () {
      expect(ConverterCategory.fromId('nonsense'), isNull);
      expect(ConverterCategory.fromId(null), isNull);
    });
  });
}
