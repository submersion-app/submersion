import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/bulk_edit/bulk_edit_field_set.dart';

void main() {
  test('buildScalarCompanion includes only enabled fields', () {
    final c = buildScalarCompanion({
      BulkField.diveCenter,
      BulkField.rating,
    }, BulkScalarInputs(diveCenterId: 'dc1', rating: 5, waterType: 'salt'));
    expect(c.diveCenterId.present, isTrue);
    expect(c.rating.present, isTrue);
    expect(c.waterType.present, isFalse); // not enabled
  });

  test('an enabled field set to null clears that column', () {
    final c = buildScalarCompanion({BulkField.diveCenter}, BulkScalarInputs());
    expect(c.diveCenterId.present, isTrue);
    expect(c.diveCenterId.value, isNull);
  });

  test('diluentGas gate sets both o2 and he columns', () {
    final c = buildScalarCompanion({
      BulkField.diluentGas,
    }, BulkScalarInputs(diluentO2: 21, diluentHe: 35));
    expect(c.diluentO2.present, isTrue);
    expect(c.diluentHe.present, isTrue);
    expect(c.diluentO2.value, 21);
    expect(c.diluentHe.value, 35);
  });

  test('cost currency is kept only as a three-letter code (#5286)', () {
    final good = buildScalarCompanion({
      BulkField.costCurrency,
    }, BulkScalarInputs(costCurrency: ' eur '));
    expect(good.costCurrency.value, 'EUR');
    final bad = buildScalarCompanion({
      BulkField.costCurrency,
    }, BulkScalarInputs(costCurrency: 'euro'));
    expect(bad.costCurrency.value, isNull);
  });

  test('the weather conditions gate writes its column (#5578)', () {
    final set = buildScalarCompanion({
      BulkField.weatherConditions,
    }, BulkScalarInputs(weatherConditions: '["haze"]'));
    expect(set.weatherConditions.value, '["haze"]');
    final cleared = buildScalarCompanion({
      BulkField.weatherConditions,
    }, BulkScalarInputs());
    expect(cleared.weatherConditions.present, isTrue);
    expect(cleared.weatherConditions.value, isNull);
  });

  test('the exposure protection gate writes its column (#5144)', () {
    final set = buildScalarCompanion({
      BulkField.exposureProtection,
    }, BulkScalarInputs(exposureProtection: 'drysuit'));
    expect(set.exposureProtection.value, 'drysuit');
    final cleared = buildScalarCompanion({
      BulkField.exposureProtection,
    }, BulkScalarInputs());
    expect(cleared.exposureProtection.present, isTrue);
    expect(cleared.exposureProtection.value, isNull);
  });

  test('an empty enabled set yields an all-absent companion', () {
    final c = buildScalarCompanion({}, BulkScalarInputs());
    expect(c.toColumns(false), isEmpty);
  });

  test(
    'every scalar BulkField maps a column (all switch branches covered)',
    () {
      final inputs = BulkScalarInputs(
        diveCenterId: 'dc',
        tripId: 't',
        rating: 4,
        isFavorite: true,
        waterType: 'salt',
        visibilityMeters: 6.0,
        currentDirection: 'none',
        currentStrength: 'mild',
        swellHeight: 1.0,
        entryMethod: 'shore',
        exitMethod: 'shore',
        altitude: 0,
        surfacePressure: 1.0,
        surfaceIntervalSeconds: 600,
        gradientFactorLow: 30,
        gradientFactorHigh: 70,
        decoAlgorithm: 'zhl16c',
        decoConservatism: 2,
        diveComputerModel: 'x',
        windSpeed: 5,
        windDirection: 'n',
        cloudCover: 'clear',
        precipitation: 'none',
        humidity: 50,
        weatherDescription: 'sunny',
        diveMode: 'oc',
        setpointLow: 0.7,
        setpointHigh: 1.3,
        setpointDeco: 1.4,
        diluentO2: 21,
        diluentHe: 0,
        scrubberType: 'sofnolime',
        scrubberDuration: 180,
        notes: 'hi',
      );
      final c = buildScalarCompanion(BulkField.values.toSet(), inputs);
      // A representative column from every group is written.
      expect(c.surfaceIntervalSeconds.present, isTrue);
      expect(c.gradientFactorLow.present, isTrue);
      expect(c.decoAlgorithm.present, isTrue);
      expect(c.diveComputerModel.present, isTrue);
      expect(c.windSpeed.present, isTrue);
      expect(c.cloudCover.present, isTrue);
      expect(c.diveMode.present, isTrue);
      expect(c.setpointDeco.present, isTrue);
      expect(c.scrubberType.present, isTrue);
      expect(c.scrubberDurationMinutes.present, isTrue);
      expect(c.notes.present, isTrue);
      // The My role gate rides DiverRolesOp (#1221), never this column.
      expect(c.diverRole.present, isFalse);
    },
  );

  test('the diverRole gate writes no scalar column (#1221)', () {
    // A role set lives in dive_diver_roles; the bulk form sends it as a
    // DiverRolesOp, so the companion must leave diver_role alone.
    final c = buildScalarCompanion({BulkField.diverRole}, BulkScalarInputs());
    expect(c.diverRole.present, isFalse);
    expect(c.toColumns(false), isEmpty);
  });

  test('the boat and surface gates write their columns (#3229)', () {
    final c = buildScalarCompanion(
      {
        BulkField.diveOperator,
        BulkField.boatName,
        BulkField.boatCaptain,
        BulkField.surfaceConditions,
      },
      BulkScalarInputs(
        diveOperator: 'Buddy Dive',
        boatName: 'Bonaire Breeze',
        boatCaptain: null,
        surfaceConditions: 'Calm',
      ),
    );
    expect(c.diveOperator.value, 'Buddy Dive');
    expect(c.boatName.value, 'Bonaire Breeze');
    // Enabled and empty clears the column.
    expect(c.boatCaptain.present, isTrue);
    expect(c.boatCaptain.value, isNull);
    expect(c.surfaceConditions.value, 'Calm');
  });

  test('a bulk range writes both ends and clears measurement and bucket '
      '(issue #3226)', () {
    final c = buildScalarCompanion({
      BulkField.visibility,
    }, BulkScalarInputs(visibilityMinMeters: 6, visibilityMaxMeters: 12));
    expect(c.visibilityMinMeters, const Value<double?>(6));
    expect(c.visibilityMaxMeters, const Value<double?>(12));
    expect(c.visibilityMeters, const Value<double?>(null));
    expect(c.visibility, const Value<String?>(null));
  });

  test('a bulk swell range writes both ends and clears the height '
      '(issue #5197)', () {
    final c = buildScalarCompanion({
      BulkField.swellHeight,
    }, BulkScalarInputs(swellMinMeters: 0.1, swellMaxMeters: 0.5));
    expect(c.swellMinMeters, const Value<double?>(0.1));
    expect(c.swellMaxMeters, const Value<double?>(0.5));
    expect(c.swellHeight, const Value<double?>(null));
  });

  test('a bulk swell height clears a range (issue #5197)', () {
    final c = buildScalarCompanion({
      BulkField.swellHeight,
    }, BulkScalarInputs(swellHeight: 0.7, swellMinMeters: 0.1));
    expect(c.swellHeight, const Value<double?>(0.7));
    expect(c.swellMinMeters, const Value<double?>(null));
    expect(c.swellMaxMeters, const Value<double?>(null));
  });

  test('a bulk cost writes its currency with it (#5286)', () {
    final c = buildScalarCompanion({
      BulkField.cost,
    }, BulkScalarInputs(cost: 45, costCurrency: 'eur'));
    expect(c.cost.value, 45);
    expect(c.costCurrency.present, isTrue);
    expect(c.costCurrency.value, 'EUR');
  });

  test('the temperature gates write their columns (#5888)', () {
    final set = buildScalarCompanion({
      BulkField.airTemp,
      BulkField.waterTemp,
    }, BulkScalarInputs(airTemp: 25, waterTemp: -2));
    expect(set.airTemp.value, 25);
    expect(set.waterTemp.value, -2);
    final cleared = buildScalarCompanion({
      BulkField.airTemp,
      BulkField.waterTemp,
    }, BulkScalarInputs());
    expect(cleared.airTemp.present, isTrue);
    expect(cleared.airTemp.value, isNull);
    expect(cleared.waterTemp.present, isTrue);
    expect(cleared.waterTemp.value, isNull);
  });
}
