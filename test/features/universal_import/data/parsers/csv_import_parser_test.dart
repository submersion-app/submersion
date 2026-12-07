import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/export/csv/dive_csv_columns.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/import_wizard/data/adapters/import_notice_grouper.dart';
import 'package:submersion/features/import_wizard/domain/models/import_notice.dart';
import 'package:submersion/features/universal_import/data/csv/models/import_configuration.dart';
import 'package:submersion/features/universal_import/data/csv/pipeline/csv_pipeline.dart';
import 'package:submersion/features/universal_import/data/csv/presets/built_in_presets.dart';
import 'package:submersion/features/universal_import/data/csv/presets/csv_preset.dart';
import 'package:submersion/features/universal_import/data/csv/presets/preset_registry.dart';
import 'package:submersion/features/universal_import/data/models/field_mapping.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_options.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/models/import_warning.dart';
import 'package:submersion/features/universal_import/data/parsers/csv_import_parser.dart';

void main() {
  late CsvImportParser parser;

  setUp(() {
    parser = CsvImportParser();
  });

  Uint8List csvBytes(String csv) => Uint8List.fromList(utf8.encode(csv));

  group('supportedFormats', () {
    test('supports CSV', () {
      expect(parser.supportedFormats, [ImportFormat.csv]);
    });
  });

  group('parse - basic CSV', () {
    test('parses valid MacDive-style CSV', () async {
      const csv =
          'Date,Time,Max. Depth,Bottom Time,Location\n'
          '2024-01-15,10:00,25.5,45,Blue Hole\n'
          '2024-01-16,14:30,18.0,30,Shark Reef\n';

      final result = await parser.parse(
        csvBytes(csv),
        options: const ImportOptions(
          sourceApp: SourceApp.macdive,
          format: ImportFormat.csv,
        ),
      );

      expect(result.entities, isNotEmpty);
      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives.length, 2);
    });

    test('extracts unique site names', () async {
      const csv =
          'Date,Time,Location\n'
          '2024-01-15,10:00,Blue Hole\n'
          '2024-01-16,14:30,Shark Reef\n'
          '2024-01-17,09:00,Blue Hole\n';

      final result = await parser.parse(
        csvBytes(csv),
        options: const ImportOptions(
          sourceApp: SourceApp.generic,
          format: ImportFormat.csv,
        ),
      );

      final sites = result.entitiesOf(ImportEntityType.sites);
      expect(sites.length, 2); // Blue Hole, Shark Reef (deduplicated)
    });

    test('returns error for empty file', () async {
      final result = await parser.parse(csvBytes(''));
      expect(
        result.warnings.any((w) => w.severity == ImportWarningSeverity.error),
        isTrue,
      );
    });

    test('returns error for headers-only CSV', () async {
      final result = await parser.parse(csvBytes('Date,Depth,Duration\n'));
      expect(
        result.warnings.any((w) => w.severity == ImportWarningSeverity.error),
        isTrue,
      );
    });

    test('skips rows without valid dateTime', () async {
      const csv =
          'Date,Max Depth\n'
          ',25.5\n' // missing date
          '2024-01-15,18.0\n';

      final result = await parser.parse(
        csvBytes(csv),
        options: const ImportOptions(
          sourceApp: SourceApp.generic,
          format: ImportFormat.csv,
        ),
      );

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives.length, 1);
    });

    test('skips empty rows', () async {
      const csv =
          'Date,Max Depth\n'
          ',\n'
          '2024-01-15,25.5\n';

      final result = await parser.parse(
        csvBytes(csv),
        options: const ImportOptions(
          sourceApp: SourceApp.generic,
          format: ImportFormat.csv,
        ),
      );

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives.length, 1);
    });
  });

  group('parse - gas mixes (#4007)', () {
    GasMix gasOf(Map<String, dynamic> dive, [int tank = 0]) =>
        (dive['tanks'] as List)[tank]['gasMix'] as GasMix;

    test('a Submersion file that missed its signature is capped', () async {
      final headers = DiveCsvColumns.fixed
          .where((h) => h != DiveCsvColumns.notes)
          .toList();
      String row(Map<String, String> cells) =>
          headers.map((h) => cells[h] ?? '').join(',');
      final result = await parser.parse(
        csvBytes(
          '${headers.join(',')}\n'
          '${row({DiveCsvColumns.date: '2025-03-16', DiveCsvColumns.time: '09:05', DiveCsvColumns.o2Percent: '11', DiveCsvColumns.hePercent: '90'})}\n',
        ),
      );
      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(gasOf(dive), const GasMix(o2: 11, he: 89));
      expect(
        result.warnings
            .where((w) => w.code == ImportWarningCode.gasMixesCapped)
            .single
            .sourceRow,
        2,
      );
    });

    test('auto-mapping reads helium, and only helium', () async {
      final result = await parser.parse(
        csvBytes(
          'Date,Time,Max Depth (m),Oxygen,Helium,Weather,Height\n'
          '2025-03-15,09:05,20,18,45,Sunny,5\n',
        ),
      );
      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(gasOf(dive), const GasMix(o2: 18, he: 45));
    });

    for (final header in [
      'He',
      'He %',
      'He%',
      'He (%)',
      'He [%]',
      'Helium',
      'Helium %',
      'Helium Percent',
    ]) {
      test('auto-mapping reads "$header" as helium', () async {
        final result = await parser.parse(
          csvBytes(
            'Date,Time,Max Depth (m),Oxygen,$header\n'
            '2025-03-15,09:05,20,18,45\n',
          ),
        );
        final dive = result.entitiesOf(ImportEntityType.dives).single;
        expect(gasOf(dive), const GasMix(o2: 18, he: 45));
      });
    }

    for (final header in ['He (bar)', 'He [bar]', 'Helium (psi)']) {
      test('auto-mapping leaves "$header" out of the gas', () async {
        final result = await parser.parse(
          csvBytes(
            'Date,Time,Max Depth (m),Oxygen,$header\n'
            '2025-03-15,09:05,20,18,45\n',
          ),
        );
        final dive = result.entitiesOf(ImportEntityType.dives).single;
        expect(gasOf(dive), const GasMix(o2: 18));
      });
    }

    test('auto-mapping leaves a helium cost out of the gas', () async {
      final result = await parser.parse(
        csvBytes(
          'Date,Time,Max Depth (m),Oxygen,He Cost,Helium Price\n'
          '2025-03-15,09:05,20,18,12.5,30\n',
        ),
      );
      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(gasOf(dive), const GasMix(o2: 18));
    });

    test('helium alone is a tank, so capping it warns', () async {
      final result = await parser.parse(
        csvBytes(
          'Date,Time,Max Depth (m),He %\n'
          '2025-03-15,09:05,20,90\n',
        ),
      );
      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(gasOf(dive), const GasMix(o2: 21, he: 79));
      expect(
        result.warnings.where(
          (w) => w.code == ImportWarningCode.gasMixesCapped,
        ),
        hasLength(1),
      );
    });

    test('two capped tanks on one dive make one warning', () async {
      const mapping = FieldMapping(
        name: 'Numbered',
        sourceApp: SourceApp.generic,
        columns: [
          ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
          ColumnMapping(sourceColumn: 'V1', targetField: 'tankVolume_1'),
          ColumnMapping(sourceColumn: 'O1', targetField: 'o2Percent_1'),
          ColumnMapping(sourceColumn: 'H1', targetField: 'hePercent_1'),
          ColumnMapping(sourceColumn: 'V2', targetField: 'tankVolume_2'),
          ColumnMapping(sourceColumn: 'O2', targetField: 'o2Percent_2'),
          ColumnMapping(sourceColumn: 'H2', targetField: 'hePercent_2'),
        ],
      );
      final result = await CsvImportParser(customMapping: mapping).parse(
        csvBytes(
          'Date,V1,O1,H1,V2,O2,H2\n'
          '2025-03-15,12,11,90,12,21,85\n'
          '2025-03-16,12,18,45,12,18,45\n',
        ),
      );
      final dive = result.entitiesOf(ImportEntityType.dives).first;
      expect(gasOf(dive), const GasMix(o2: 11, he: 89));
      expect(gasOf(dive, 1), const GasMix(o2: 21, he: 79));

      final warning = result.warnings.singleWhere(
        (w) => w.code == ImportWarningCode.gasMixesCapped,
      );
      expect(warning.sourceRow, 2);
      expect(
        groupImportNotices(
          result.warnings,
          2,
        ).singleWhere((n) => n.kind == ImportNoticeKind.gasMixesCapped).count,
        1,
      );
    });

    test(
      'a numbered gas with no volume is a tank, so capping it warns',
      () async {
        const mapping = FieldMapping(
          name: 'Numbered',
          sourceApp: SourceApp.generic,
          columns: [
            ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
            ColumnMapping(sourceColumn: 'V1', targetField: 'tankVolume_1'),
            ColumnMapping(sourceColumn: 'O1', targetField: 'o2Percent_1'),
            ColumnMapping(sourceColumn: 'H1', targetField: 'hePercent_1'),
            ColumnMapping(sourceColumn: 'O2', targetField: 'o2Percent_2'),
            ColumnMapping(sourceColumn: 'H2', targetField: 'hePercent_2'),
          ],
        );
        final result = await CsvImportParser(customMapping: mapping).parse(
          csvBytes(
            'Date,V1,O1,H1,O2,H2\n'
            '2025-03-15,12,18,45,11,90\n',
          ),
        );
        final dive = result.entitiesOf(ImportEntityType.dives).single;
        expect(gasOf(dive, 1), const GasMix(o2: 11, he: 89));
        expect(
          result.warnings.where(
            (w) => w.code == ImportWarningCode.gasMixesCapped,
          ),
          hasLength(1),
        );
      },
    );

    test('an auto-mapped total over 100 is capped', () async {
      final result = await parser.parse(
        csvBytes(
          'Dive Number,Date,Time,Max Depth (m),O2 %,He %\n'
          '1,2025-03-15,09:05,20,21,35\n'
          '2,2025-03-16,09:05,20,11,90\n',
        ),
      );
      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(gasOf(dives[0]), const GasMix(o2: 21, he: 35));
      expect(gasOf(dives[1]), const GasMix(o2: 11, he: 89));

      final warning = result.warnings.singleWhere(
        (w) => w.code == ImportWarningCode.gasMixesCapped,
      );
      expect(warning.severity, ImportWarningSeverity.warning);
      expect(warning.sourceRow, 3);
      expect(warning.itemIndex, 1);
      expect(warning.field, 'hePercent');
      expect(
        warning.message,
        'Row 3 has O2 11 % and He 90 %, over 100 % together; '
        'He was reduced to 89 %',
      );
    });

    test('each numbered tank is capped on its own', () async {
      const mapping = FieldMapping(
        name: 'Numbered',
        sourceApp: SourceApp.generic,
        columns: [
          ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
          ColumnMapping(sourceColumn: 'V1', targetField: 'tankVolume_1'),
          ColumnMapping(sourceColumn: 'O1', targetField: 'o2Percent_1'),
          ColumnMapping(sourceColumn: 'H1', targetField: 'hePercent_1'),
          ColumnMapping(sourceColumn: 'V2', targetField: 'tankVolume_2'),
          ColumnMapping(sourceColumn: 'O2', targetField: 'o2Percent_2'),
          ColumnMapping(sourceColumn: 'H2', targetField: 'hePercent_2'),
        ],
      );
      final result = await CsvImportParser(customMapping: mapping).parse(
        csvBytes(
          'Date,V1,O1,H1,V2,O2,H2\n'
          '2025-03-15,12,18,45,12,11,90\n',
        ),
      );
      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(gasOf(dive), const GasMix(o2: 18, he: 45));
      expect(gasOf(dive, 1), const GasMix(o2: 11, he: 89));
      expect(
        result.warnings
            .where((w) => w.code == ImportWarningCode.gasMixesCapped)
            .single
            .field,
        'hePercent',
      );
    });

    test('a row dropped for its date raises no gas warning', () async {
      final result = await parser.parse(
        csvBytes(
          'Dive Number,Date,Time,Max Depth (m),O2 %,He %\n'
          '1,not a date,09:05,20,11,90\n'
          '2,2025-03-16,09:05,20,21,35\n',
        ),
      );
      expect(
        result.warnings.where(
          (w) => w.code == ImportWarningCode.gasMixesCapped,
        ),
        isEmpty,
      );
    });

    test('a capped row keeps its file row after a dropped row', () async {
      final result = await parser.parse(
        csvBytes(
          'Dive Number,Date,Time,Max Depth (m),O2 %,He %\n'
          '1,not a date,09:05,20,21,35\n'
          '2,2025-03-16,09:05,20,11,90\n',
        ),
      );
      final warning = result.warnings.singleWhere(
        (w) => w.code == ImportWarningCode.gasMixesCapped,
      );
      expect(warning.sourceRow, 3);
      expect(warning.message, startsWith('Row 3 has'));
    });

    test('a total of exactly 100 is left alone', () async {
      final result = await parser.parse(
        csvBytes(
          'Dive Number,Date,Time,Max Depth (m),O2 %,He %\n'
          '1,2025-03-15,09:05,20,10.5,89.5\n',
        ),
      );
      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(gasOf(dive), const GasMix(o2: 10.5, he: 89.5));
      expect(
        result.warnings.where(
          (w) => w.code == ImportWarningCode.gasMixesCapped,
        ),
        isEmpty,
      );
    });
  });

  group('parse - custom mapping', () {
    test('uses custom mapping when provided', () async {
      const csv =
          'my_date,my_depth,my_dur\n'
          '2024-01-15,25.5,45\n';

      const customMapping = FieldMapping(
        name: 'Custom',
        sourceApp: SourceApp.generic,
        columns: [
          ColumnMapping(sourceColumn: 'my_date', targetField: 'date'),
          ColumnMapping(sourceColumn: 'my_depth', targetField: 'maxDepth'),
          ColumnMapping(sourceColumn: 'my_dur', targetField: 'duration'),
        ],
      );

      final customParser = CsvImportParser(customMapping: customMapping);
      final result = await customParser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives.length, 1);
      expect(dives.first['maxDepth'], 25.5);
    });
  });

  group('parse - metadata', () {
    test('includes parsing metadata', () async {
      const csv =
          'Date,Max Depth\n'
          '2024-01-15,25.5\n';

      final result = await parser.parse(
        csvBytes(csv),
        options: const ImportOptions(
          sourceApp: SourceApp.generic,
          format: ImportFormat.csv,
        ),
      );

      expect(result.metadata, isNotEmpty);
      expect(result.metadata['totalRows'], 1);
      expect(result.metadata['parsedDives'], 1);
    });
  });

  group('parse - type inference', () {
    test('infers numeric depth', () async {
      const csv =
          'Date,Max Depth\n'
          '2024-01-15,25.5\n';

      final result = await parser.parse(
        csvBytes(csv),
        options: const ImportOptions(
          sourceApp: SourceApp.generic,
          format: ImportFormat.csv,
        ),
      );

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['maxDepth'], isA<double>());
    });

    test('infers dive number as int', () async {
      const csv =
          'Date,Dive Number\n'
          '2024-01-15,42\n';

      final result = await parser.parse(
        csvBytes(csv),
        options: const ImportOptions(
          sourceApp: SourceApp.generic,
          format: ImportFormat.csv,
        ),
      );

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['diveNumber'], isA<int>());
      expect(dives.first['diveNumber'], 42);
    });
  });

  group('parse - date/time combining', () {
    test('combines separate date and time columns', () async {
      const csv =
          'Date,Time,Max Depth\n'
          '2024-01-15,14:30,25.5\n';

      final result = await parser.parse(
        csvBytes(csv),
        options: const ImportOptions(
          sourceApp: SourceApp.generic,
          format: ImportFormat.csv,
        ),
      );

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      final dateTime = dives.first['dateTime'] as DateTime;
      expect(dateTime.year, 2024);
      expect(dateTime.month, 1);
      expect(dateTime.day, 15);
      expect(dateTime.hour, 14);
      expect(dateTime.minute, 30);
    });

    test('produces UTC DateTimes (utc-as-wall-time convention)', () async {
      const csv =
          'Date,Time,Max Depth\n'
          '2024-01-15,14:30,25.5\n';

      final result = await parser.parse(
        csvBytes(csv),
        options: const ImportOptions(
          sourceApp: SourceApp.generic,
          format: ImportFormat.csv,
        ),
      );

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      final dateTime = dives.first['dateTime'] as DateTime;
      expect(
        dateTime.isUtc,
        isTrue,
        reason: 'CSV import must produce UTC DateTimes for wall-time storage',
      );
      expect(dateTime, DateTime.utc(2024, 1, 15, 14, 30));
    });

    test('date-only CSV produces UTC DateTime at noon', () async {
      // Note: The pipeline's TimeResolver defaults to hour 12 when no time
      // column is present (to provide a reasonable midday default).
      const csv =
          'Date,Max Depth\n'
          '2024-01-15,25.5\n';

      final result = await parser.parse(
        csvBytes(csv),
        options: const ImportOptions(
          sourceApp: SourceApp.generic,
          format: ImportFormat.csv,
        ),
      );

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      final dateTime = dives.first['dateTime'] as DateTime;
      expect(dateTime.isUtc, isTrue);
      expect(dateTime.year, 2024);
      expect(dateTime.month, 1);
      expect(dateTime.day, 15);
      expect(dateTime.hour, 12);
      expect(dateTime.minute, 0);
    });

    test('times are not shifted by local UTC offset (issue #60)', () async {
      // This is the exact scenario from issue #60: a user at UTC+4 imports
      // a CSV with time "11:22" and it should remain 11:22, not become 15:22.
      const csv =
          'Dive,Date,Time,Depth,Duration,,,Notes\n'
          '3,1998-08-05,11:22,15,45,,,\n';

      final result = await parser.parse(
        csvBytes(csv),
        options: const ImportOptions(
          sourceApp: SourceApp.generic,
          format: ImportFormat.csv,
        ),
      );

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      final dateTime = dives.first['dateTime'] as DateTime;
      expect(dateTime.isUtc, isTrue);
      expect(
        dateTime.hour,
        11,
        reason: 'Time must not be shifted by UTC offset',
      );
      expect(dateTime.minute, 22);
    });

    test('all dives in multi-row CSV produce UTC DateTimes', () async {
      const csv =
          'Date,Time,Max Depth\n'
          '2024-01-15,08:00,20\n'
          '2024-01-15,14:30,25\n'
          '2024-01-16,09:45,18\n';

      final result = await parser.parse(
        csvBytes(csv),
        options: const ImportOptions(
          sourceApp: SourceApp.generic,
          format: ImportFormat.csv,
        ),
      );

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, hasLength(3));
      for (final dive in dives) {
        final dt = dive['dateTime'] as DateTime;
        expect(dt.isUtc, isTrue, reason: 'Every dive must have UTC dateTime');
      }
      expect((dives[0]['dateTime'] as DateTime).hour, 8);
      expect((dives[1]['dateTime'] as DateTime).hour, 14);
      expect((dives[2]['dateTime'] as DateTime).hour, 9);
    });

    test('custom mapping with date field produces UTC', () async {
      const csv =
          'dive_date,dive_time,depth\n'
          '2024-06-20,16:45,30\n';

      const customMapping = FieldMapping(
        name: 'Custom UTC',
        sourceApp: SourceApp.generic,
        columns: [
          ColumnMapping(sourceColumn: 'dive_date', targetField: 'date'),
          ColumnMapping(sourceColumn: 'dive_time', targetField: 'time'),
          ColumnMapping(sourceColumn: 'depth', targetField: 'maxDepth'),
        ],
      );

      final customParser = CsvImportParser(customMapping: customMapping);
      final result = await customParser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      final dateTime = dives.first['dateTime'] as DateTime;
      expect(dateTime.isUtc, isTrue);
      expect(dateTime, DateTime.utc(2024, 6, 20, 16, 45));
    });

    test('time with seconds produces UTC', () async {
      const csv =
          'Date,Time,Max Depth\n'
          '2024-01-15,14:30:45,25.5\n';

      final result = await parser.parse(
        csvBytes(csv),
        options: const ImportOptions(
          sourceApp: SourceApp.generic,
          format: ImportFormat.csv,
        ),
      );

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      final dateTime = dives.first['dateTime'] as DateTime;
      expect(dateTime.isUtc, isTrue);
      expect(dateTime.hour, 14);
      expect(dateTime.minute, 30);
    });
  });

  // Issues #1828 and #1829, end to end from the file's bytes.
  group('parse: day-first, two-digit and unreadable dates', () {
    const options = ImportOptions(
      sourceApp: SourceApp.generic,
      format: ImportFormat.csv,
    );

    List<DateTime> diveDates(ImportPayload payload) => [
      for (final dive in payload.entitiesOf(ImportEntityType.dives))
        dive['dateTime'] as DateTime,
    ];

    test('a UK logbook imports every row in day-first order', () async {
      const csv =
          'Date,Time,Max Depth\n'
          '03/04/1991,09:00,20\n'
          '15/04/1991,10:00,18\n';

      final payload = await parser.parse(csvBytes(csv), options: options);

      expect(diveDates(payload), [
        DateTime.utc(1991, 4, 3, 9),
        DateTime.utc(1991, 4, 15, 10),
      ]);
    });

    test('a two-digit year is not stored as the year 91', () async {
      const csv =
          'Date,Time,Max Depth\n'
          '4/15/91,09:00,20\n';

      final payload = await parser.parse(csvBytes(csv), options: options);

      expect(diveDates(payload).single.year, 1991);
    });

    test('an unreadable row is reported with its spreadsheet row', () async {
      // The blank line is row 3, so the unreadable row is row 4.
      const csv =
          'Date,Time,Max Depth\n'
          '2024-01-15,10:00,20\n'
          '\n'
          'Spring 2024,11:00,18\n';

      final payload = await parser.parse(csvBytes(csv), options: options);

      expect(diveDates(payload), hasLength(1));
      final skipped = payload.warnings.where(
        (w) => w.code == ImportWarningCode.unreadableDate,
      );
      expect(skipped.single.sourceRow, 4);
    });
  });

  group('parse - new pipeline features', () {
    test('each dive has a generated UUID', () async {
      const csv =
          'Date,Time,Max Depth\n'
          '2024-01-15,10:00,25.5\n';

      final result = await parser.parse(
        csvBytes(csv),
        options: const ImportOptions(
          sourceApp: SourceApp.generic,
          format: ImportFormat.csv,
        ),
      );

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['id'], isA<String>());
      expect((dives.first['id'] as String).isNotEmpty, isTrue);
    });

    test('accepts timeInterpretation parameter', () async {
      const csv =
          'Date,Time,Max Depth\n'
          '2024-01-15,14:30,25.5\n';

      final result = await parser.parse(
        csvBytes(csv),
        options: const ImportOptions(
          sourceApp: SourceApp.generic,
          format: ImportFormat.csv,
        ),
        timeInterpretation: TimeInterpretation.utc,
      );

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      final dateTime = dives.first['dateTime'] as DateTime;
      expect(dateTime.isUtc, isTrue);
      // For utc interpretation, the value should be stored as-is.
      expect(dateTime.hour, 14);
      expect(dateTime.minute, 30);
    });

    test('accepts specificUtcOffset parameter', () async {
      const csv =
          'Date,Time,Max Depth\n'
          '2024-01-15,14:30,25.5\n';

      final result = await parser.parse(
        csvBytes(csv),
        options: const ImportOptions(
          sourceApp: SourceApp.generic,
          format: ImportFormat.csv,
        ),
        timeInterpretation: TimeInterpretation.specificOffset,
        specificUtcOffset: const Duration(hours: 4),
      );

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      final dateTime = dives.first['dateTime'] as DateTime;
      expect(dateTime.isUtc, isTrue);
      // Wall-clock time is preserved as UTC (app convention).
      expect(dateTime.hour, 14);
      expect(dateTime.minute, 30);
    });

    test('accepts customMappingOverride parameter', () async {
      const csv =
          'MyDate,MyDepth\n'
          '2024-01-15,25.5\n';

      const customMapping = FieldMapping(
        name: 'Override',
        sourceApp: SourceApp.generic,
        columns: [
          ColumnMapping(sourceColumn: 'MyDate', targetField: 'date'),
          ColumnMapping(sourceColumn: 'MyDepth', targetField: 'maxDepth'),
        ],
      );

      final result = await parser.parse(
        csvBytes(csv),
        customMappingOverride: customMapping,
      );

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['maxDepth'], 25.5);
    });

    test('detects MacDive preset from headers', () async {
      // Uses MacDive's exact header names so the detector picks up the preset.
      const csv =
          'Dive No,Date,Time,Location,Max. Depth,Avg. Depth,Bottom Time,'
          'Water Temp,Air Temp,Visibility,Dive Type,Rating,Notes,Buddy,'
          'Dive Master\n'
          '1,2024-01-15,10:00,Blue Hole,25.5,18.0,45,27.0,28.0,Good,'
          'Recreation,5,Saw a turtle,Alice,Bob\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      // Metadata should reflect the detected source app.
      expect(result.metadata['sourceApp'], 'macdive');
    });
  });

  group('auto-mapping from headers', () {
    test('maps "Dive Master" header to diveMaster field', () async {
      const csv =
          'Date,Dive Master\n'
          '2024-01-15,Captain Jack\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['diveMaster'], 'Captain Jack');
    });

    test('maps "Wind Speed" header to windSpeed field', () async {
      const csv =
          'Date,Wind Speed\n'
          '2024-01-15,15\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['windSpeed'], isNotNull);
    });

    test('maps "Current" to no specific field (unknown column)', () async {
      // "Current" by itself does not match any keyword pattern, so it should
      // be ignored by the auto-mapper and not appear in output.
      const csv =
          'Date,Current\n'
          '2024-01-15,Strong\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      // "Current" has no keyword match, so it should not be mapped.
      expect(dives.first.containsKey('current'), isFalse);
    });

    test('maps "Surface Conditions" to no specific field', () async {
      // "Surface Conditions" does not match any keyword pattern.
      const csv =
          'Date,Surface Conditions\n'
          '2024-01-15,Calm\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first.containsKey('surfaceConditions'), isFalse);
    });

    test('maps compound header "water temperature" to waterTemp', () async {
      const csv =
          'Date,Water Temperature\n'
          '2024-01-15,27.0\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['waterTemp'], 27.0);
    });

    test('maps compound header "air temp" to airTemp', () async {
      const csv =
          'Date,Air Temp\n'
          '2024-01-15,30.0\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['airTemp'], 30.0);
    });

    test('maps compound header "max depth" to maxDepth', () async {
      const csv =
          'Date,Max Depth\n'
          '2024-01-15,35.5\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['maxDepth'], 35.5);
    });

    test('maps "avg depth" to avgDepth', () async {
      const csv =
          'Date,Avg Depth\n'
          '2024-01-15,18.2\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['avgDepth'], 18.2);
    });

    test('maps "divemaster" (single word) to diveMaster', () async {
      const csv =
          'Date,Divemaster\n'
          '2024-01-15,Bob\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['diveMaster'], 'Bob');
    });

    test('maps buddy header to buddy field', () async {
      const csv =
          'Date,Buddy\n'
          '2024-01-15,Alice\n';

      final result = await parser.parse(csvBytes(csv));

      // A mapped buddy column imports as a linked buddy record (#1830).
      final buddies = result.entitiesOf(ImportEntityType.buddies);
      expect(buddies.map((b) => b['name']), ['Alice']);
      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['buddyRefs'], [buddies.single['id']]);
    });

    test('maps visibility header to visibility field', () async {
      const csv =
          'Date,Visibility\n'
          '2024-01-15,Good\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      // The value may be lowercased by the transform pipeline.
      expect(dives.first['visibility'], isNotNull);
    });

    test('maps start pressure and end pressure via auto-mapping', () async {
      // The auto-mapper maps these headers to startPressure/endPressure,
      // but DiveExtractor does not include them in the dive entity output.
      // This test verifies the parse completes without error.
      const csv =
          'Date,Start Pressure,End Pressure\n'
          '2024-01-15,200,50\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
    });

    test('maps tank volume via auto-mapping', () async {
      const csv =
          'Date,Tank Volume\n'
          '2024-01-15,12\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
    });

    test('maps o2 header via auto-mapping', () async {
      const csv =
          'Date,O2\n'
          '2024-01-15,32\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
    });

    test('maps computer header via auto-mapping', () async {
      const csv =
          'Date,Computer\n'
          '2024-01-15,Suunto D5\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
    });

    test('maps suit header via auto-mapping', () async {
      const csv =
          'Date,Suit\n'
          '2024-01-15,Wetsuit 5mm\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
    });

    test('maps weight header to weight field', () async {
      const csv =
          'Date,Weight\n'
          '2024-01-15,8\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['weight'], isNotNull);
    });

    test('maps tags header via auto-mapping', () async {
      const csv =
          'Date,Tags\n'
          '2024-01-15,reef drift\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
    });

    test('maps gps header via auto-mapping and keeps the coordinates when '
        'there is no site column (#2212)', () async {
      const csv =
          'Date,GPS\n'
          '2024-01-15,27.5 -80.3\n';

      final result = await parser.parse(csvBytes(csv));

      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(dive['latitude'], 27.5);
      expect(dive['longitude'], -80.3);

      final site = result.entitiesOf(ImportEntityType.sites).single;
      expect(site['name'], '27.500000, -80.300000');
      expect(site['latitude'], 27.5);
      expect(site['longitude'], -80.3);
      expect(dive['siteId'], site['id']);
    });

    test('maps weather headers (cloud, precipitation, humidity)', () async {
      const csv =
          'Date,Cloud Cover,Precipitation,Humidity\n'
          '2024-01-15,Partly Cloudy,None,75\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['cloudCover'], isNotNull);
      expect(dives.first['precipitation'], isNotNull);
      expect(dives.first['humidity'], isNotNull);
    });

    test('maps weather description header', () async {
      const csv =
          'Date,Weather Description\n'
          '2024-01-15,Sunny and warm\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['weatherDescription'], 'Sunny and warm');
    });

    test('maps wind direction header to the enum name', () async {
      const csv =
          'Date,Wind Direction\n'
          '2024-01-15,North-East\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['windDirection'], 'northEast');
    });

    test('reports a wind direction it cannot read', () async {
      const csv =
          'Date,Wind Direction\n'
          '2024-01-15,NNW\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives.first.containsKey('windDirection'), isFalse);
      final warning = result.warnings.single;
      expect(warning.severity, ImportWarningSeverity.info);
      expect(warning.field, 'windDirection');
      expect(warning.message, contains('"NNW"'));
    });

    test('maps computer, serial and firmware headers to the dive computer '
        'fields', () async {
      const csv =
          'Date,Dive Computer,Serial Number,Firmware\n'
          '2024-01-15,Perdix 2,SN12345,v2.1\n';

      final result = await parser.parse(csvBytes(csv));

      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(dive['diveComputerModel'], 'Perdix 2');
      expect(dive['diveComputerSerial'], 'SN12345');
      expect(dive['diveComputerFirmware'], 'v2.1');
    });

    test('maps rating header', () async {
      const csv =
          'Date,Rating\n'
          '2024-01-15,5\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['rating'], isNotNull);
    });

    test('maps notes header', () async {
      const csv =
          'Date,Notes\n'
          '2024-01-15,Great dive with turtles\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['notes'], 'Great dive with turtles');
    });

    test('maps location/site headers to siteName', () async {
      const csv =
          'Date,Location\n'
          '2024-01-15,Blue Hole\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['siteName'], 'Blue Hole');
    });

    test('maps site header to siteName', () async {
      const csv =
          'Date,Site\n'
          '2024-01-15,Shark Reef\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['siteName'], 'Shark Reef');
    });

    test('maps duration and bottom time headers', () async {
      const csv =
          'Date,Duration\n'
          '2024-01-15,45\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['duration'], isNotNull);
    });

    test('maps bottom time header to duration', () async {
      const csv =
          'Date,Bottom Time\n'
          '2024-01-15,45\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['duration'], isNotNull);
    });

    test('maps runtime header to runtime', () async {
      const csv =
          'Date,Runtime\n'
          '2024-01-15,50\n';

      final result = await parser.parse(csvBytes(csv));

      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(dive['runtime'], const Duration(minutes: 50));
      expect(dive.containsKey('duration'), isFalse);
    });

    test('keeps bottom time and runtime apart (#1814)', () async {
      const csv =
          'Date,Bottom Time (min),Runtime (min)\n'
          '2024-01-15,45,50\n';

      final result = await parser.parse(csvBytes(csv));

      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(dive['duration'], const Duration(minutes: 45));
      expect(dive['runtime'], const Duration(minutes: 50));
      expect(result.warnings, isEmpty);
    });

    test('first column claiming a field keeps it and a warning names the '
        'dropped one (#1814)', () async {
      const csv =
          'Date,Site,Location\n'
          '2024-01-15,Blue Hole,Gozo\n';

      final result = await parser.parse(csvBytes(csv));

      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(dive['siteName'], 'Blue Hole');
      final warning = result.warnings.single;
      expect(warning.severity, ImportWarningSeverity.warning);
      expect(warning.field, 'siteName');
      expect(warning.message, contains('"Location"'));
      expect(warning.message, contains('"Site"'));
      // The import summary names the dropped column in its own card.
      expect(warning.code, ImportWarningCode.columnsNotImported);
      expect(warning.names, ['Location']);
    });

    test('maps "Dive Name" and "Title" headers to the dive name', () async {
      for (final header in ['Dive Name', 'Title']) {
        final result = await parser.parse(
          csvBytes('Date,$header\n2024-01-15,Wreck day\n'),
        );

        final dive = result.entitiesOf(ImportEntityType.dives).single;
        expect(dive['name'], 'Wreck day', reason: header);
      }
    });

    test('maps a visibility in metres to visibilityMeters, beside the '
        'rating bucket', () async {
      const csv =
          'Date,Visibility (m),Visibility Rating\n'
          '2024-01-15,15.0,Good\n';

      final result = await parser.parse(csvBytes(csv));

      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(dive['visibilityMeters'], 15.0);
      expect(dive['visibility'], 'good');
      expect(result.warnings, isEmpty);
    });

    test('maps visibility min and max to the range, not the measurement '
        '(issue #3226)', () async {
      const csv =
          'Date,Visibility (m),Visibility Min (m),Visibility Max (m)\n'
          '2024-01-15,,6.0,12.0\n';

      final result = await parser.parse(csvBytes(csv));

      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(dive['visibilityMinMeters'], 6.0);
      expect(dive['visibilityMaxMeters'], 12.0);
      expect(dive.containsKey('visibilityMeters'), isFalse);
      expect(result.warnings, isEmpty);
    });

    test('maps swell height, min and max in metres (issue #5197)', () async {
      const csv =
          'Date,Swell Height (m),Swell Min (m),Swell Max (m)\n'
          '2024-01-15,0.8,,\n'
          '2024-01-16,,0.5,1.25\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives.first['swellHeight'], 0.8);
      expect(dives.last['swellMinMeters'], 0.5);
      expect(dives.last['swellMaxMeters'], 1.25);
    });

    test('leaves swell in feet unmapped rather than storing feet as '
        'metres (issue #5197)', () async {
      const csv =
          'Date,Swell Height (ft),Swell Min (ft)\n'
          '2024-01-15,3,2\n';

      final result = await parser.parse(csvBytes(csv));

      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(dive.containsKey('swellHeight'), isFalse);
      expect(dive.containsKey('swellMinMeters'), isFalse);
    });

    test('leaves a non-metre visibility range unmapped rather than storing '
        'feet as metres (review #4)', () async {
      const csv =
          'Date,Visibility Min (ft),Visibility Max (ft)\n'
          '2024-01-15,20,40\n';

      final result = await parser.parse(csvBytes(csv));

      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(dive.containsKey('visibilityMinMeters'), isFalse);
      expect(dive.containsKey('visibilityMaxMeters'), isFalse);
      expect(dive.containsKey('visibilityMeters'), isFalse);
    });

    test('keeps a bare or non-metre visibility on the bucket field', () async {
      for (final header in ['Visibility', 'Visibility (ft)']) {
        final result = await parser.parse(
          csvBytes('Date,$header\n2024-01-15,Good\n'),
        );

        final dive = result.entitiesOf(ImportEntityType.dives).single;
        expect(dive['visibility'], 'good', reason: header);
        expect(dive.containsKey('visibilityMeters'), isFalse, reason: header);
      }
    });

    test('keeps Visibility Rating and Rating apart in export order', () async {
      const csv =
          'Date,Visibility Rating,Rating\n'
          '2024-01-15,Good,4\n';

      final result = await parser.parse(csvBytes(csv));

      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(dive['visibility'], 'good');
      expect(dive['rating'], 4);
      expect(result.warnings, isEmpty);
    });

    test('maps computer serial and firmware headers ahead of the model '
        'rule', () async {
      const csv =
          'Date,Computer Serial,Computer Firmware\n'
          '2024-01-15,SN12345,v2.1\n';

      final result = await parser.parse(csvBytes(csv));

      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(dive['diveComputerSerial'], 'SN12345');
      expect(dive['diveComputerFirmware'], 'v2.1');
      expect(dive.containsKey('diveComputerModel'), isFalse);
    });

    test('leaves a wind speed in a unit other than m/s unmapped', () async {
      for (final header in [
        'Wind Speed (km/h)',
        'Wind Speed (kph)',
        'Wind Speed (kts)',
        'Wind Speed (knots)',
        'Wind Speed (mph)',
      ]) {
        final result = await parser.parse(
          csvBytes('Date,$header\n2024-01-15,20\n'),
        );

        final dive = result.entitiesOf(ImportEntityType.dives).single;
        expect(dive.containsKey('windSpeed'), isFalse, reason: header);
      }
    });

    test('maps a wind speed in m/s or with no unit', () async {
      for (final header in ['Wind Speed (m/s)', 'Wind Speed']) {
        final result = await parser.parse(
          csvBytes('Date,$header\n2024-01-15,5\n'),
        );

        final dive = result.entitiesOf(ImportEntityType.dives).single;
        expect(dive['windSpeed'], 5.0, reason: header);
      }
    });

    test('leaves a bare "Name" header unmapped', () async {
      const csv =
          'Date,Name\n'
          '2024-01-15,Alex\n';

      final result = await parser.parse(csvBytes(csv));

      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(dive.containsKey('name'), isFalse);
    });

    test('maps dateTime combined header', () async {
      const csv =
          'DateTime,Max Depth\n'
          '2024-01-15 14:30,25.5\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      final dateTime = dives.first['dateTime'] as DateTime;
      expect(dateTime.year, 2024);
      expect(dateTime.month, 1);
      expect(dateTime.day, 15);
    });

    test('maps dive number header (Dive No)', () async {
      const csv =
          'Date,Dive No\n'
          '2024-01-15,42\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['diveNumber'], 42);
    });

    test('unknown columns are not mapped', () async {
      const csv =
          'Date,Completely Unknown Header,Another Random Column\n'
          '2024-01-15,value1,value2\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      // Unknown columns should not appear in the dive data.
      expect(dives.first.containsKey('completelyUnknownHeader'), isFalse);
      expect(dives.first.containsKey('anotherRandomColumn'), isFalse);
    });
  });

  group('parse - _isDateOnly and _isTimeOnly edge cases', () {
    test('"bottom time" is not mapped as time (contains "bottom")', () async {
      // "bottom time" should map to duration, not time.
      const csv =
          'Date,Bottom Time\n'
          '2024-01-15,45\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['duration'], isNotNull);
      // Should not have been mistakenly mapped as a 'time' field.
    });

    test('"surface time" is not mapped as time', () async {
      const csv =
          'Date,Surface Time\n'
          '2024-01-15,60\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      // "surface time" contains "surface", so _isTimeOnly returns false.
      // It should not produce a 'time' field.
    });

    test('"date" alone maps to date', () async {
      const csv =
          'Date,Max Depth\n'
          '2024-01-15,25.5\n';

      final result = await parser.parse(csvBytes(csv));

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
      expect(dives.first['dateTime'], isA<DateTime>());
    });
  });

  group('parse - profile file handling', () {
    test('handles invalid profile file bytes gracefully', () async {
      const csv =
          'Date,Max Depth\n'
          '2024-01-15,25.5\n';

      // Invalid profile data (not valid CSV).
      final badProfile = Uint8List.fromList([0, 1, 2, 3]);

      final result = await parser.parse(
        csvBytes(csv),
        profileFileBytes: badProfile,
      );

      // Should still parse the primary file successfully, ignoring bad profile.
      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, isNotEmpty);
    });
  });

  group('_buildConfiguration - Case 1: custom mapping with preset entities', () {
    test(
      'custom mapping override preserves entity types from detected preset',
      () async {
        // Use MacDive-style headers so the detector picks up the MacDive
        // preset which includes buddies in supportedEntities.
        const csv =
            'Dive No,Date,Time,Location,Max. Depth,Avg. Depth,Bottom Time,'
            'Water Temp,Air Temp,Visibility,Dive Type,Rating,Notes,Buddy,'
            'Dive Master\n'
            '1,2024-01-15,10:00,Blue Hole,25.5,18.0,45,27.0,28.0,Good,'
            'Recreation,5,Saw a turtle,Alice,Bob\n';

        // Provide a custom mapping override. Under _buildConfiguration Case 1,
        // the entityTypesToImport should come from the detected MacDive preset
        // (which includes buddies), not the default {dives, sites}.
        const customMapping = FieldMapping(
          name: 'Custom Override',
          sourceApp: SourceApp.macdive,
          columns: [
            ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
            ColumnMapping(sourceColumn: 'Time', targetField: 'time'),
            ColumnMapping(sourceColumn: 'Max. Depth', targetField: 'maxDepth'),
            ColumnMapping(sourceColumn: 'Buddy', targetField: 'buddy'),
            ColumnMapping(sourceColumn: 'Location', targetField: 'siteName'),
          ],
        );

        final result = await parser.parse(
          csvBytes(csv),
          customMappingOverride: customMapping,
        );

        // If entity types are preserved from the MacDive preset, buddies
        // should be extracted.
        final buddies = result.entitiesOf(ImportEntityType.buddies);
        expect(
          buddies,
          isNotEmpty,
          reason:
              'Custom mapping should inherit entity types from detected '
              'preset, including buddies',
        );

        final names = buddies.map((b) => b['name']).toList();
        expect(names, contains('Alice'));
      },
    );

    test('custom mapping without detected preset adds mapped buddies and '
        'tags to the default entity types', () async {
      // Headers that do not match any known preset.
      const csv =
          'my_date,my_time,my_depth,my_buddy,my_tags\n'
          '2024-01-15,10:00,25.5,Alice,reef\n';

      const customMapping = FieldMapping(
        name: 'Unknown Source',
        columns: [
          ColumnMapping(sourceColumn: 'my_date', targetField: 'date'),
          ColumnMapping(sourceColumn: 'my_time', targetField: 'time'),
          ColumnMapping(sourceColumn: 'my_depth', targetField: 'maxDepth'),
          ColumnMapping(sourceColumn: 'my_buddy', targetField: 'buddy'),
          ColumnMapping(sourceColumn: 'my_tags', targetField: 'tags'),
        ],
      );

      final result = await parser.parse(
        csvBytes(csv),
        customMappingOverride: customMapping,
      );

      // Without a detected preset the default entity types are
      // {dives, sites}. Mapped buddy (#1830) and tags columns add their
      // entity types, so neither column is dropped.
      final buddies = result.entitiesOf(ImportEntityType.buddies);
      final tags = result.entitiesOf(ImportEntityType.tags);
      expect(buddies.map((b) => b['name']), ['Alice']);
      expect(tags.map((t) => t['name']), ['reef']);
      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(dive['tagRefs'], [tags.single['id']]);
    });

    // Issue #2203: a dive type the mapper does not recognise is preserved as
    // its slug, which is only safe if the matching custom dive type is
    // created. That needs the dive types entity type in scope, so a mapped
    // dive type column has to add it the way a buddy column adds buddies.
    test('a mapped dive type column adds the dive types entity type', () async {
      const csv =
          'my_date,my_time,my_depth,my_type\n'
          '2024-01-15,10:00,25.5,Cenote\n';

      const customMapping = FieldMapping(
        name: 'Unknown Source',
        columns: [
          ColumnMapping(sourceColumn: 'my_date', targetField: 'date'),
          ColumnMapping(sourceColumn: 'my_time', targetField: 'time'),
          ColumnMapping(sourceColumn: 'my_depth', targetField: 'maxDepth'),
          ColumnMapping(sourceColumn: 'my_type', targetField: 'diveType'),
        ],
      );

      final result = await parser.parse(
        csvBytes(csv),
        customMappingOverride: customMapping,
      );

      final diveTypes = result.entitiesOf(ImportEntityType.diveTypes);
      expect(diveTypes.map((t) => t['id']), ['cenote']);
      expect(diveTypes.map((t) => t['name']), ['Cenote']);
    });
  });

  group('entity types follow the mapped site and buddy columns (#1830)', () {
    const myssiCsv =
        'dive #,Dive Site,Country,Date / Time,Dive Activity,'
        'Specialty Dive,Dive type,Duration,Depth,'
        'Dive Buddy / Instructor / Center\n'
        '1,Coral Garden,Egypt,2026-01-15 09:00,Fun Dive,,Open Water,45,'
        '18.5,Alice\n'
        '2,Coral Garden,Egypt,2026-01-15 14:00,Fun Dive,,Open Water,50,'
        '16.0,Alice\n';

    void expectLinkedSiteAndBuddy(ImportPayload result) {
      final sites = result.entitiesOf(ImportEntityType.sites);
      expect(sites.map((s) => s['name']), ['Coral Garden']);

      final buddies = result.entitiesOf(ImportEntityType.buddies);
      expect(buddies.map((b) => b['name']), ['Alice']);

      final dives = result.entitiesOf(ImportEntityType.dives);
      expect(dives, hasLength(2));
      for (final dive in dives) {
        expect(dive['siteId'], sites.single['id']);
        expect(dive['buddyRefs'], [buddies.single['id']]);
        expect(
          dive.containsKey('buddy'),
          isFalse,
          reason: 'the buddy column must not also be kept as free text',
        );
      }
    }

    test('a detected MySSI export imports linked sites and buddies', () async {
      final result = await parser.parse(csvBytes(myssiCsv));

      expectLinkedSiteAndBuddy(result);
    });

    test('a MySSI export imported through the mapping step keeps its sites and '
        'buddies', () async {
      // The wizard always hands its Map Fields mapping back as an override,
      // so this is the path a real MySSI import takes.
      final myssi = builtInCsvPresets.firstWhere((p) => p.id == 'myssi');

      final result = await parser.parse(
        csvBytes(myssiCsv),
        customMappingOverride: myssi.primaryMapping,
      );

      expectLinkedSiteAndBuddy(result);
    });

    test(
      'a custom mapping adds sites and buddies to a dives-only preset',
      () async {
        // Garmin Connect is detected and imports dives only, but the user
        // mapped the two extra columns by hand.
        const csv =
            'Date,Activity Type,Max Depth,Avg Depth,Bottom Time,'
            'Water Temperature,Location,Buddy\n'
            '2024-01-15,Single-Gas Dive,25.5,18.0,00:45:00,27,Blue Hole,'
            'Alice\n';

        const customMapping = FieldMapping(
          name: 'Garmin plus people',
          columns: [
            ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
            ColumnMapping(sourceColumn: 'Max Depth', targetField: 'maxDepth'),
            ColumnMapping(sourceColumn: 'Location', targetField: 'siteName'),
            ColumnMapping(sourceColumn: 'Buddy', targetField: 'buddy'),
          ],
        );

        final result = await parser.parse(
          csvBytes(csv),
          customMappingOverride: customMapping,
        );

        final sites = result.entitiesOf(ImportEntityType.sites);
        expect(sites.map((s) => s['name']), ['Blue Hole']);
        final buddies = result.entitiesOf(ImportEntityType.buddies);
        expect(buddies.map((b) => b['name']), ['Alice']);
        final dive = result.entitiesOf(ImportEntityType.dives).single;
        expect(dive['siteId'], sites.single['id']);
        expect(dive['buddyRefs'], [buddies.single['id']]);
      },
    );

    test('a custom mapping that adds a gps column to a dives-only preset '
        'imports the site it names (#2212)', () async {
      // Garmin Connect imports dives only, and the file has no site name
      // column, so the coordinates are the only place the dive has.
      const csv =
          'Date,Activity Type,Max Depth,Avg Depth,Bottom Time,'
          'Water Temperature,GPS\n'
          '2024-01-15,Single-Gas Dive,25.5,18.0,00:45:00,27,20.2114 -87.4654\n';

      const customMapping = FieldMapping(
        name: 'Garmin plus position',
        columns: [
          ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
          ColumnMapping(sourceColumn: 'Max Depth', targetField: 'maxDepth'),
          ColumnMapping(sourceColumn: 'GPS', targetField: 'gps'),
        ],
      );

      final result = await parser.parse(
        csvBytes(csv),
        customMappingOverride: customMapping,
      );

      final site = result.entitiesOf(ImportEntityType.sites).single;
      expect(site['name'], '20.211400, -87.465400');
      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(dive['siteId'], site['id']);
      expect(dive['latitude'], 20.2114);
      expect(dive['longitude'], -87.4654);
    });

    test('a saved preset that maps sites and buddies imports them even when '
        'its entity set omits them', () async {
      // A preset saved from an earlier MySSI detection inherited
      // {dives} only.
      final registry = PresetRegistry(builtInPresets: builtInCsvPresets)
        ..addUserPreset(
          const CsvPreset(
            id: 'user-spots',
            name: 'My Spots',
            source: PresetSource.userSaved,
            signatureHeaders: ['Day', 'Spot', 'Deepest', 'Mate'],
            mappings: {
              'primary': FieldMapping(
                name: 'My Spots',
                columns: [
                  ColumnMapping(sourceColumn: 'Day', targetField: 'date'),
                  ColumnMapping(sourceColumn: 'Spot', targetField: 'site'),
                  ColumnMapping(
                    sourceColumn: 'Deepest',
                    targetField: 'maxDepth',
                  ),
                  ColumnMapping(sourceColumn: 'Mate', targetField: 'buddy'),
                ],
              ),
            },
            supportedEntities: {ImportEntityType.dives},
          ),
        );
      final savedPresetParser = CsvImportParser(
        pipeline: CsvPipeline(registry: registry),
      );

      final result = await savedPresetParser.parse(
        csvBytes('Day,Spot,Deepest,Mate\n2024-01-15,Blue Hole,25.5,Alice\n'),
      );

      final sites = result.entitiesOf(ImportEntityType.sites);
      expect(sites.map((s) => s['name']), ['Blue Hole']);
      final buddies = result.entitiesOf(ImportEntityType.buddies);
      expect(buddies.map((b) => b['name']), ['Alice']);
    });

    test('an auto-mapped buddy column imports buddies', () async {
      // No preset matches these headers, so they are keyword-mapped.
      const csv =
          'Date,Max Depth,Site,Buddy\n'
          '2024-01-15,25.5,Blue Hole,Alice\n';

      final result = await parser.parse(csvBytes(csv));

      final sites = result.entitiesOf(ImportEntityType.sites);
      expect(sites.map((s) => s['name']), ['Blue Hole']);
      final buddies = result.entitiesOf(ImportEntityType.buddies);
      expect(buddies.map((b) => b['name']), ['Alice']);
    });
  });

  group('a mapped tags column imports linked tags', () {
    test('a custom mapping adds tags to a preset without them', () async {
      // Garmin Connect is detected and imports dives only, but the user
      // mapped a tags column by hand.
      const csv =
          'Date,Activity Type,Max Depth,Avg Depth,Bottom Time,'
          'Water Temperature,Labels\n'
          '2024-01-15,Single-Gas Dive,25.5,18.0,00:45:00,27,"night, wreck"\n';

      const customMapping = FieldMapping(
        name: 'Garmin plus tags',
        columns: [
          ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
          ColumnMapping(sourceColumn: 'Max Depth', targetField: 'maxDepth'),
          ColumnMapping(sourceColumn: 'Labels', targetField: 'tags'),
        ],
      );

      final result = await parser.parse(
        csvBytes(csv),
        customMappingOverride: customMapping,
      );

      final tags = result.entitiesOf(ImportEntityType.tags);
      expect(tags.map((t) => t['name']), ['night', 'wreck']);
      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(dive['tagRefs'], [for (final tag in tags) tag['id']]);
    });

    test('an auto-mapped tags column imports tags', () async {
      // No preset matches these headers, so they are keyword-mapped.
      const csv =
          'Date,Max Depth,Tags\n'
          '2024-01-15,25.5,reef\n';

      final result = await parser.parse(csvBytes(csv));

      final tags = result.entitiesOf(ImportEntityType.tags);
      expect(tags.map((t) => t['name']), ['reef']);
      final dive = result.entitiesOf(ImportEntityType.dives).single;
      expect(dive['tagRefs'], [tags.single['id']]);
    });
  });
}
