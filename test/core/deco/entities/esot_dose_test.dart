import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/deco/entities/esot_dose.dart';

void main() {
  group('EsotDose recovery (DMAC 35 Rev. 1)', () {
    test('decays with the exposure-dependent rate', () {
      const dose = EsotDose(dose: 346, exposureHours: 160 / 60);
      final after = dose.afterInterval(const Duration(hours: 5));
      final expected = 346 * math.exp(-0.439 * math.pow(0.906, 160 / 60) * 5);
      expect(after.dose, closeTo(expected, 0.01));
      expect(after.dose, closeTo(64, 1));
      expect(after.exposureHours, closeTo(160 / 60, 1e-9));
    });

    test('resets after 12 hours, flags included', () {
      const dose = EsotDose(
        dose: 300,
        exposureHours: 2,
        isMinimum: true,
        includesRebreather: true,
      );
      expect(dose.afterInterval(const Duration(hours: 12)), EsotDose.zero);
      expect(dose.afterInterval(const Duration(hours: 30)), EsotDose.zero);
    });

    test('keeps a dose and its flags just under 12 hours', () {
      const dose = EsotDose(
        dose: 300,
        exposureHours: 2,
        isMinimum: true,
        includesRebreather: true,
      );
      final after = dose.afterInterval(const Duration(hours: 11, minutes: 59));
      expect(after.dose, greaterThan(0));
      expect(after.isMinimum, isTrue);
      expect(after.includesRebreather, isTrue);
    });

    test('a zero or negative interval leaves the dose unchanged', () {
      const dose = EsotDose(dose: 200, exposureHours: 1);
      expect(dose.afterInterval(Duration.zero), dose);
      expect(dose.afterInterval(const Duration(minutes: -3)), dose);
    });
  });

  group('EsotDose.plusDive', () {
    test('adds dose and exposure hours', () {
      final dose = EsotDose.zero.plusDive(
        esot: 120,
        exposure: const Duration(minutes: 90),
      );
      expect(dose.dose, 120);
      expect(dose.exposureHours, 1.5);
      expect(dose.isMinimum, isFalse);
      expect(dose.includesRebreather, isFalse);
    });

    test('marks an unknown dose as a minimum and a rebreather dive', () {
      final dose = EsotDose.zero
          .plusDive(
            esot: 0,
            exposure: const Duration(minutes: 60),
            unknownDose: true,
          )
          .plusDive(
            esot: 50,
            exposure: const Duration(minutes: 30),
            rebreather: true,
          );
      expect(dose.isMinimum, isTrue);
      expect(dose.includesRebreather, isTrue);
      expect(dose.dose, 50);
      expect(dose.exposureHours, 1.5);
    });

    test('later dives decay more slowly as the chain exposure grows', () {
      const interval = Duration(hours: 3);
      final twoDives = EsotDose.zero
          .plusDive(esot: 200, exposure: const Duration(hours: 1))
          .afterInterval(interval)
          .plusDive(esot: 200, exposure: const Duration(hours: 1));
      final secondAlone = EsotDose.zero.plusDive(
        esot: twoDives.dose,
        exposure: const Duration(hours: 1),
      );
      final keptByChain = twoDives.afterInterval(interval).dose / twoDives.dose;
      final keptAlone =
          secondAlone.afterInterval(interval).dose / secondAlone.dose;
      expect(twoDives.exposureHours, 2);
      expect(keptByChain, greaterThan(keptAlone));
      expect(
        keptByChain,
        closeTo(math.exp(-0.439 * math.pow(0.906, 2) * 3), 1e-9),
      );
    });
  });

  test('DMAC constants', () {
    expect(EsotDose.recoveryR, 0.439);
    expect(EsotDose.recoveryS, 0.906);
    expect(EsotDose.singleExposureLimit, 660);
    expect(EsotDose.resetInterval, const Duration(hours: 12));
  });
}
