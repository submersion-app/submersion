import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/services/export/csv/codec/csv_export_units.dart';
import 'package:submersion/core/services/export/csv/csv_dives_writer.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import 'csv_test_fixtures.dart';

const imperial = AppSettings(
  depthUnit: DepthUnit.feet,
  temperatureUnit: TemperatureUnit.fahrenheit,
  pressureUnit: PressureUnit.psi,
  volumeUnit: VolumeUnit.cubicFeet,
  weightUnit: WeightUnit.pounds,
  dateFormat: DateFormatPreference.mmddyyyy,
  timeFormat: TimeFormat.twelveHour,
);

/// Row [row] of [csv] as a header -> cell map.
Map<String, String> rowOf(String csv, int row) {
  final rows = const CsvToListConverter(
    eol: '\n',
    shouldParseNumbers: false,
  ).convert(csv.replaceAll('\r\n', '\n'));
  final headers = rows.first.cast<String>();
  return {
    for (var i = 0; i < headers.length; i++) headers[i]: '${rows[row][i]}',
  };
}

void main() {
  test('imperial My units converts every unit column and names it', () {
    final csv = CsvDivesWriter(
      CsvExportUnits.fromSettings(imperial),
    ).write(goldenDives());
    final r = rowOf(csv, 1);
    expect(r['Date (MM/DD/YYYY)'], '03/15/2025');
    expect(r['Time (12-hour)'], '9:05 AM');
    expect(r['Max Depth (ft)'], '100.0');
    expect(r['Avg Depth (ft)'], '59.9');
    expect(r['Water Temp (°F)'], '80');
    expect(r['Air Temp (°F)'], '85');
    expect(r['Visibility (ft)'], '69.9');
    expect(r['Start Pressure (psi)'], '3000');
    expect(r['End Pressure (psi)'], '732');
    expect(r['Tank Volume (cuft)'], '77.4');
    expect(r['Working Pressure (psi)'], '3000');
    expect(r['Wind Speed (kts)'], '8.2');
    expect(r['Bottom Time (min)'], '41');
    expect(r['O2 %'], '32');
    expect(r['custom:Formula'], "'=1+1");
  });

  test('Working Pressure appears only in My units', () {
    final metric = CsvDivesWriter(CsvExportUnits.metric).write(goldenDives());
    expect(metric.split('\n').first, isNot(contains('Working Pressure')));
  });

  test('Metric writer keeps the historical headers and values', () {
    final csv = CsvDivesWriter(CsvExportUnits.metric).write(goldenDives());
    expect(rowOf(csv, 1)['Max Depth (m)'], '30.5');
    expect(rowOf(csv, 1)['Date'], '2025-03-15');
  });

  test('free text beginning with a formula character is neutralised', () {
    // Spreadsheets evaluate a cell starting with = + - @ as a formula
    // (CSV injection), so every free-text cell gets the guard quote that
    // custom fields always had. Numbers are never touched.
    final dive = goldenDives().first.copyWith(
      name: '=HYPERLINK("x")',
      notes: '-bring torch',
      buddy: '@ana',
      diveComputerSerial: '+001',
      weatherDescription: '=1+1',
      boatName: '=cmd',
      waterTemp: -1.6,
    );
    final r = rowOf(CsvDivesWriter(CsvExportUnits.metric).write([dive]), 1);
    expect(r['Name'], '\'=HYPERLINK("x")');
    expect(r['Notes'], "'-bring torch");
    expect(r['Buddy'], "'@ana");
    expect(r['Serial Number'], "'+001");
    expect(r['Weather Description'], "'=1+1");
    expect(r['Boat Name'], "'=cmd");
    expect(r['Water Temp (°C)'], '-2');
  });

  test('Runtime is what the dive measured, never its bottom time', () {
    final entry = DateTime.utc(2026, 7, 1, 10);
    Map<String, String> row(Dive dive) =>
        rowOf(CsvDivesWriter(CsvExportUnits.metric).write([dive]), 1);

    final stamped = Dive(
      id: 'stamped',
      dateTime: entry,
      entryTime: entry,
      exitTime: entry.add(const Duration(minutes: 40)),
      bottomTime: const Duration(minutes: 30),
    );
    expect(row(stamped)['Runtime (min)'], '40');
    expect(row(stamped)['Bottom Time (min)'], '30');

    final logged = Dive(
      id: 'logged',
      dateTime: entry,
      bottomTime: const Duration(minutes: 30),
    );
    expect(row(logged)['Runtime (min)'], '');

    // The export reads the list form of a dive, which carries no samples.
    final sampled = Dive(
      id: 'sampled',
      dateTime: entry,
      profileSpan: const Duration(minutes: 20),
    );
    expect(row(sampled)['Runtime (min)'], '20');
  });

  test('a measured dive writes no range beside its measurement (#3226)', () {
    // Visibility 21.3 m plus a stale range, as an old device's sync leaves.
    final dive = goldenDives().first.copyWith(
      visibilityMinMeters: 6,
      visibilityMaxMeters: 12,
    );
    final r = rowOf(CsvDivesWriter(CsvExportUnits.metric).write([dive]), 1);
    expect(r['Visibility (m)'], '21.3');
    expect(r['Visibility Min (m)'], '');
    expect(r['Visibility Max (m)'], '');
  });

  test('swell writes a height or a range, never both (#5197)', () {
    final base = goldenDives().first;
    final measured = rowOf(
      CsvDivesWriter(
        CsvExportUnits.metric,
      ).write([base.copyWith(swellHeight: 0.8, swellMinMeters: 0.5)]),
      1,
    );
    expect(measured['Swell Height (m)'], '0.8');
    expect(measured['Swell Min (m)'], '');
    expect(measured['Swell Max (m)'], '');

    final banded = rowOf(
      CsvDivesWriter(CsvExportUnits.metric).write([
        base.copyWith(
          clearSwellHeight: true,
          swellMinMeters: 0.5,
          swellMaxMeters: 1.25,
        ),
      ]),
      1,
    );
    expect(banded['Swell Height (m)'], '');
    expect(banded['Swell Min (m)'], '0.5');
    expect(banded['Swell Max (m)'], '1.25');
  });

  test('swell columns follow the depth unit in My units (#5197)', () {
    final r = rowOf(
      CsvDivesWriter(
        CsvExportUnits.fromSettings(imperial),
      ).write([goldenDives().first.copyWith(swellHeight: 1)]),
      1,
    );
    expect(r['Swell Height (ft)'], '3.3');
    expect(r.containsKey('Swell Min (ft)'), isTrue);
  });

  test('the gas columns skip a suit inflation bottle listed first (#4243)', () {
    final dive = goldenDives().first;
    final withSuit = dive.copyWith(
      tanks: [
        const DiveTank(
          id: 'suit',
          volume: 0.85,
          startPressure: 200,
          endPressure: 150,
          gasMix: GasMix(o2: 21),
          role: TankRole.suitInflation,
        ),
        ...dive.tanks,
      ],
    );
    final units = CsvExportUnits.fromSettings(imperial);

    final plain = rowOf(CsvDivesWriter(units).write([dive]), 1);
    final r = rowOf(CsvDivesWriter(units).write([withSuit]), 1);
    for (final column in [
      'O2 %',
      'Start Pressure (psi)',
      'End Pressure (psi)',
    ]) {
      expect(r[column], plain[column], reason: column);
    }
  });
}
