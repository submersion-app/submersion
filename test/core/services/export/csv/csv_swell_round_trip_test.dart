import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/domain/ranges/metre_range.dart';
import 'package:submersion/core/services/export/csv/codec/csv_export_units.dart';
import 'package:submersion/core/services/export/csv/csv_dives_writer.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/import_wizard/data/adapters/universal_adapter.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/parsers/parser_registry.dart';
import 'package:submersion/features/universal_import/data/services/format_detector.dart';

import '../../../../helpers/test_database.dart';
import '../uddf/uddf_raw_data_round_trip_test.dart'
    show buildRepositories, createTestDiver;
import 'csv_dives_writer_test.dart' show imperial;

/// A dive's swell (issue #5197) leaves a Submersion CSV and comes back, in
/// either mode, by an imperial or a metric diver: a height at the precision
/// the file wrote, a band pick's range exactly.
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(() async => tearDownTestDatabase());

  final cases = <String, CsvExportUnits>{
    'Metric mode': CsvExportUnits.metric,
    'My units, imperial diver': CsvExportUnits.fromSettings(imperial),
    'My units, metric diver': CsvExportUnits.fromSettings(
      const AppSettings(
        dateFormat: DateFormatPreference.ddmmyyyy,
        timeFormat: TimeFormat.twentyFourHour,
      ),
    ),
  };

  Future<void> importCsv(String csv) async {
    final bytes = Uint8List.fromList(utf8.encode(csv));
    expect(
      const FormatDetector().detect(bytes).format,
      ImportFormat.submersionDivesCsv,
    );
    final payload = await parserForFormat(
      ImportFormat.submersionDivesCsv,
    ).parse(bytes);
    expect(payload.warnings, isEmpty);
    final data = UniversalAdapter.payloadToUddfResult(payload);
    await UddfEntityImporter().import(
      data: data,
      selections: UddfImportSelections.selectAll(data),
      repositories: buildRepositories(),
      diverId: await createTestDiver(),
      retainSourceDiveNumbers: true,
    );
  }

  Future<Dive> back(int number) async {
    final repo = DiveRepository();
    final all = await repo.getAllDives();
    final summary = all.firstWhere((d) => d.diveNumber == number);
    return (await repo.getDiveById(summary.id))!;
  }

  for (final MapEntry(key: label, value: units) in cases.entries) {
    group(label, () {
      test('swell heights and ranges come back', () async {
        final dives = [
          Dive(
            id: 'swell-height',
            diveNumber: 31,
            dateTime: DateTime.utc(2026, 4, 1, 9),
            swellHeight: 0.8,
          ),
          Dive(
            id: 'swell-medium',
            diveNumber: 32,
            dateTime: DateTime.utc(2026, 4, 2, 9),
            swellMinMeters: 0.5,
            swellMaxMeters: 1.25,
          ),
          Dive(
            id: 'swell-high',
            diveNumber: 33,
            dateTime: DateTime.utc(2026, 4, 3, 9),
            swellMinMeters: 1.25,
          ),
          // A hand-edited inverted range imports as no range.
          Dive(
            id: 'swell-inverted',
            diveNumber: 34,
            dateTime: DateTime.utc(2026, 4, 4, 9),
            swellMinMeters: 1.25,
            swellMaxMeters: 0.5,
          ),
        ];
        await importCsv(CsvDivesWriter(units).write(dives));

        final measured = await back(31);
        // A height is written at one decimal in the export unit, so in feet
        // it comes back to that precision (2.6 ft); a range end is exact.
        expect(measured.swellHeight, closeTo(0.8, 0.02));
        expect(measured.swellRange, isNull);
        expect(
          (await back(32)).swellRange,
          const MetreRange(minM: 0.5, maxM: 1.25),
        );
        expect((await back(33)).swellRange, const MetreRange(minM: 1.25));
        expect((await back(34)).swellRange, isNull);
      });

      test('a height that is not a finite number imports as none', () async {
        // The file reads "Infinity", which parses as a number; stored, it
        // would reach the band of every screen that shows the dive.
        await importCsv(
          CsvDivesWriter(units).write([
            Dive(
              id: 'swell-infinite',
              diveNumber: 35,
              dateTime: DateTime.utc(2026, 4, 5, 9),
              swellHeight: double.infinity,
            ),
          ]),
        );
        final dive = await back(35);
        expect(dive.swellHeight, isNull);
        expect(dive.swellRange, isNull);
      });
    });
  }
}
