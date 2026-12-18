import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/unit_converter/domain/cylinder_conversion.dart';

void main() {
  group('ratedCuftFor', () {
    test('a rated preset gives its published rating', () {
      expect(ratedCuftFor(11.1, 206.843), 77.4);
    });

    test('3000 psi typed by a cuft diver still matches the AL80', () {
      final bar = PressureUnit.psi.convert(3000, PressureUnit.bar);
      expect(ratedCuftFor(11.1, bar), 77.4);
    });

    test('an unrated cylinder takes the ideal-gas figure', () {
      expect(ratedCuftFor(12.0, 200), closeTo(84.75, 0.01));
    });
  });

  group('waterLitersFor', () {
    test('a rated figure reads back as the preset water volume', () {
      expect(waterLitersFor(77.4, 206.843), 11.1);
    });

    test('any other figure takes the ideal-gas inverse', () {
      expect(waterLitersFor(80, 206.843), closeTo(10.95, 0.01));
    });
  });

  group('litersPerBar', () {
    test('a rated preset uses rated capacity over working pressure', () {
      expect(litersPerBar(11.1, 206.843), closeTo(10.60, 0.01));
    });

    test('an unrated cylinder is its water volume', () {
      expect(litersPerBar(12.0, 200), closeTo(12.0, 1e-9));
    });
  });

  group('presetMatching', () {
    test('matches unrated presets too, for the caption', () {
      expect(presetMatching(12.0, 200)?.name, 'steel12');
    });

    test('no preset near the values gives null', () {
      expect(presetMatching(9.0, 300), isNull);
    });
  });

  group('cylinder choices', () {
    test('default follows the diver volume unit', () {
      expect(defaultCylinder(VolumeUnit.cubicFeet).name, 'al80');
      expect(defaultCylinder(VolumeUnit.liters).name, 'steel12');
    });

    test('the diver own list comes first', () {
      expect(cylinderChoices(VolumeUnit.liters).map((p) => p.name).toList(), [
        'steel10',
        'steel12',
        'steel15',
        'al63',
        'al80',
        'hp100',
        'al100',
        'hp120',
      ]);
      expect(
        cylinderChoices(VolumeUnit.cubicFeet).map((p) => p.name).toList(),
        [
          'al63',
          'al80',
          'hp100',
          'al100',
          'hp120',
          'steel10',
          'steel12',
          'steel15',
        ],
      );
    });

    test('every choice agrees with the dive log tank size display', () {
      const formatter = UnitFormatter(
        AppSettings(volumeUnit: VolumeUnit.cubicFeet),
      );
      for (final p in cylinderChoices(VolumeUnit.cubicFeet)) {
        expect(
          formatter.formatTankVolume(
            p.volumeLiters,
            p.workingPressureBar,
            cuftDecimals: 1,
          ),
          '${ratedCuftFor(p.volumeLiters, p.workingPressureBar).toStringAsFixed(1)} cuft',
          reason: p.name,
        );
      }
    });
  });
}
