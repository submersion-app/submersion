import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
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

/// A dive's weather conditions (issue #5578) leave a Submersion CSV and come
/// back, in either mode, by an imperial or a metric diver.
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
      test('CSV round trip keeps {fog, storm}', () async {
        final dives = [
          Dive(
            id: 'stormy',
            diveNumber: 41,
            dateTime: DateTime.utc(2026, 4, 1, 9),
            weatherConditions: {WeatherCondition.storm, WeatherCondition.fog},
          ),
          Dive(
            id: 'calm',
            diveNumber: 42,
            dateTime: DateTime.utc(2026, 4, 2, 9),
          ),
        ];
        final csv = CsvDivesWriter(units).write(dives);
        expect(csv, contains('Fog; Storm'));
        await importCsv(csv);

        expect((await back(41)).weatherConditions, {
          WeatherCondition.fog,
          WeatherCondition.storm,
        });
        expect((await back(42)).weatherConditions, isEmpty);
      });
    });
  }
}
