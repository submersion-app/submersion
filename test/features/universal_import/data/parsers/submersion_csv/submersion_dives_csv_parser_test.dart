import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/services/export/csv/codec/csv_export_units.dart';
import 'package:submersion/core/services/export/csv/csv_dives_writer.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_custom_field.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_warning.dart';
import 'package:submersion/features/universal_import/data/parsers/parser_registry.dart';
import 'package:submersion/features/universal_import/data/parsers/submersion_csv/submersion_dives_csv_parser.dart';

import '../../../../../core/services/export/csv/csv_dives_writer_test.dart'
    show imperial;
import '../../../../../core/services/export/csv/csv_test_fixtures.dart';

Uint8List _bytes(String s) => Uint8List.fromList(utf8.encode(s));

/// A diver whose dates are written with the month spelled, which is the
/// setting a spreadsheet rewrites on save.
const monthNameDates = AppSettings(
  dateFormat: DateFormatPreference.mmmDYYYY,
  timeFormat: TimeFormat.twentyFourHour,
);

void main() {
  test('the registry routes the format to this parser', () {
    expect(
      parserForFormat(ImportFormat.submersionDivesCsv),
      isA<SubmersionDivesCsvParser>(),
    );
  });

  for (final units in [
    CsvExportUnits.metric,
    CsvExportUnits.fromSettings(imperial),
  ]) {
    final label = units.isMetric ? 'metric' : 'my units';

    test('reads every column back ($label)', () async {
      final csv = CsvDivesWriter(units).write(goldenDives());
      final payload = await const SubmersionDivesCsvParser().parse(_bytes(csv));
      expect(payload.warnings, isEmpty);
      final dives = payload.entitiesOf(ImportEntityType.dives);
      expect(dives, hasLength(2));
      final d = dives.first;
      expect(d['dateTime'], DateTime.utc(2025, 3, 15, 9, 5));
      expect(d['diveNumber'], 12);
      expect(d['name'], 'Morning dive');
      expect(d['maxDepth'] as double, closeTo(30.48, 0.06));
      expect(d['waterTemp'] as double, closeTo(26.4, 0.6));
      expect(d['duration'], const Duration(minutes: 41));
      expect(d['runtime'], const Duration(minutes: 47));
      expect(d['visibilityMeters'] as double, closeTo(21.3, 0.06));
      expect(d['diveTypeIds'], ['boat', 'deep_wreck']);
      expect(d['buddy'], 'Ana Reyes');
      expect(d['diveMaster'], 'Tom Lee');
      expect(d['rating'], 4);
      expect(d['notes'], 'Great viz\nsaw turtles');
      expect(d['diveComputerModel'], 'Perdix AI');
      expect(d['windSpeed'] as double, closeTo(4.2, 0.06));
      expect(d['windDirection'], 'northEast');
      expect(d['cloudCover'], 'partlyCloudy');
      expect(d['precipitation'], 'none');
      expect(d['humidity'], 71.0);
      expect(d['weatherDescription'], 'Sunny');
      expect(d['diveOperator'], 'Buddy Dive');
      expect(d['boatName'], 'Bonaire Breeze');
      expect(d['boatCaptain'], 'Rik');
      expect(d['surfaceConditions'], 'Calm');
      expect(d['customFields'], [
        {'key': 'Boat', 'value': 'Sea Dog'},
        {'key': 'Formula', 'value': '=1+1'},
      ]);

      final tank = (d['tanks'] as List<Map<String, dynamic>>).single;
      // Metric writes whole litres; My units writes the rated cuft, which
      // maps back to the AL80 preset exactly.
      expect(
        tank['volume'] as double,
        closeTo(11.1, units.isMetric ? 0.5 : 1e-9),
      );
      expect(tank['startPressure'] as double, closeTo(206.843, 0.06));
      expect(tank['endPressure'] as double, closeTo(50.5, 0.06));
      expect((tank['gasMix'] as GasMix).o2, 32);
      if (!units.isMetric) {
        expect(tank['workingPressure'] as double, closeTo(206.843, 0.04));
      }

      final sites = payload.entitiesOf(ImportEntityType.sites);
      expect(sites.single['name'], 'Blue Hole');
      expect(sites.single['region'], 'Lighthouse Reef');
      expect(sites.single['country'], 'Belize');
      expect(d['site'], {'uddfId': sites.single['uddfId']});

      final second = dives.last;
      expect(second['visibility'], 'good');
      expect(second['diveTypeIds'], ['recreational']);
      expect(second.containsKey('tanks'), isFalse);
      expect(second.containsKey('site'), isFalse);
      expect(
        payload.entitiesOf(ImportEntityType.diveTypes).map((t) => t['id']),
        ['boat', 'deep_wreck', 'recreational'],
      );
    });
  }

  test(
    'Markdown notes come back exactly, list marks and all (#3683)',
    () async {
      const notes = '- bring torch\n- check **o-ring**\n\n# Plan\nback by 3';
      final dives = goldenDives();
      final csv = CsvDivesWriter(
        CsvExportUnits.metric,
      ).write([dives.first.copyWith(notes: notes)]);
      final payload = await const SubmersionDivesCsvParser().parse(_bytes(csv));
      expect(payload.entitiesOf(ImportEntityType.dives).single['notes'], notes);
    },
  );

  test('a row with no readable date is skipped and reported', () async {
    final csv = CsvDivesWriter(
      CsvExportUnits.metric,
    ).write(goldenDives()).replaceFirst('2025-03-15', 'someday');
    final payload = await const SubmersionDivesCsvParser().parse(_bytes(csv));
    expect(payload.entitiesOf(ImportEntityType.dives), hasLength(1));
    final warning = payload.warnings.single;
    // Coded and numbered so the summary can name the dive that is missing;
    // an error would be dropped by the notice grouper instead (#2152).
    expect(warning.severity, ImportWarningSeverity.warning);
    expect(warning.code, ImportWarningCode.unreadableDate);
    expect(warning.sourceRow, 2);
  });

  test('a cleared row does not renumber the rows below it', () async {
    // The diver cleared a row's cells rather than deleting the row, so the
    // file still holds it; the dive after it is row 4, not row 3 (#2152).
    final lines = CsvDivesWriter(
      CsvExportUnits.metric,
    ).write(goldenDives()).trimRight().split('\r\n');
    final csv = [
      lines[0],
      ',,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,',
      lines[1],
      lines[2].replaceFirst('2025-03-15', 'someday'),
    ].join('\r\n');
    final payload = await const SubmersionDivesCsvParser().parse(_bytes(csv));
    expect(payload.entitiesOf(ImportEntityType.dives), hasLength(1));
    final warning = payload.warnings.single;
    expect(warning.sourceRow, 4);
    expect(warning.message, contains('Row 4'));
  });

  test('imports a file whose date column a spreadsheet rewrote', () async {
    // A diver opened the export in Excel, which redisplayed the "MMM D,
    // YYYY" column in its own 15-Mar-25 format when the file was saved
    // (#2152). Nothing else about the file changed.
    final csv = CsvDivesWriter(
      CsvExportUnits.fromSettings(monthNameDates),
    ).write(goldenDives()).replaceAll('Mar 15, 2025', '15-Mar-25');
    final payload = await const SubmersionDivesCsvParser().parse(_bytes(csv));
    expect(payload.warnings, isEmpty);
    final dives = payload.entitiesOf(ImportEntityType.dives);
    expect(dives, hasLength(2));
    expect(dives.first['dateTime'], DateTime.utc(2025, 3, 15, 9, 5));
  });

  test('a two-digit year reads as the year the dive was logged', () async {
    // Excel writes a year of its own accord, so an old dive must not land
    // a century away.
    final csv = CsvDivesWriter(
      CsvExportUnits.fromSettings(monthNameDates),
    ).write(goldenDives()).replaceAll('Mar 15, 2025', '9-Sep-07');
    final payload = await const SubmersionDivesCsvParser().parse(_bytes(csv));
    final dives = payload.entitiesOf(ImportEntityType.dives);
    expect(dives.first['dateTime'], DateTime.utc(2007, 9, 9, 9, 5));
  });

  test('a two-digit year under a numeric header is not the year 91', () async {
    // A spreadsheet kept the MM/DD/YYYY order but saved the year as two
    // digits. Read literally, 12/05/91 is the year 91, which the Clock &
    // timezone check then reports as dated before 1950 (#2617).
    const numericDates = AppSettings(
      dateFormat: DateFormatPreference.mmddyyyy,
      timeFormat: TimeFormat.twentyFourHour,
    );
    final csv = CsvDivesWriter(
      CsvExportUnits.fromSettings(numericDates),
    ).write(goldenDives()).replaceAll('03/15/2025', '12/05/91');
    final payload = await const SubmersionDivesCsvParser().parse(_bytes(csv));
    expect(payload.warnings, isEmpty);
    final dives = payload.entitiesOf(ImportEntityType.dives);
    expect(dives.first['dateTime'], DateTime.utc(1991, 12, 5, 9, 5));
  });

  test('a hand-edited unreadable number is left out with a warning', () async {
    final csv = CsvDivesWriter(
      CsvExportUnits.metric,
    ).write(goldenDives()).replaceFirst(',30.5,', ',oops,');
    final payload = await const SubmersionDivesCsvParser().parse(_bytes(csv));
    final dive = payload.entitiesOf(ImportEntityType.dives).first;
    expect(dive.containsKey('maxDepth'), isFalse);
    expect(payload.warnings.single.field, 'Max Depth');
    expect(payload.warnings.single.severity, ImportWarningSeverity.warning);
  });

  test(
    'a half-readable visibility range imports as no range (#3226)',
    () async {
      final dive = Dive(
        id: 'r',
        diveNumber: 30,
        dateTime: DateTime.utc(2026, 3, 1, 9),
        visibilityMinMeters: 6,
        visibilityMaxMeters: 12,
      );
      // The min cell becomes unreadable; the max cell is still 12.
      final csv = CsvDivesWriter(
        CsvExportUnits.metric,
      ).write([dive]).replaceFirst(',6.0,12.0', ',oops,12.0');
      final payload = await const SubmersionDivesCsvParser().parse(_bytes(csv));
      final parsed = payload.entitiesOf(ImportEntityType.dives).single;
      expect(parsed['visibilityMinMeters'], isNull);
      expect(parsed['visibilityMaxMeters'], isNull);
    },
  );

  test('a metric visibility range imports every digit it was written with '
      '(#3226)', () async {
    // Finer than a nanometre: only a conversion from feet may be snapped.
    final dive = Dive(
      id: 'r',
      diveNumber: 30,
      dateTime: DateTime.utc(2026, 3, 1, 9),
      visibilityMinMeters: 2.4999999995,
      visibilityMaxMeters: 12.0000000004,
    );
    final csv = CsvDivesWriter(CsvExportUnits.metric).write([dive]);
    final payload = await const SubmersionDivesCsvParser().parse(_bytes(csv));
    final parsed = payload.entitiesOf(ImportEntityType.dives).single;
    expect(parsed['visibilityMinMeters'], 2.4999999995);
    expect(parsed['visibilityMaxMeters'], 12.0000000004);
  });

  test('a tank carrying only a working pressure is kept', () async {
    final header = CsvDivesWriter(CsvExportUnits.metric)
        .write(goldenDives())
        .split('\r\n')
        .first
        .replaceFirst(
          'Tank Volume (L),',
          'Tank Volume (L),Working Pressure (bar),',
        );
    // Dive Number, Name, Date, Time; everything else blank except the
    // working pressure column.
    final row = [
      '1',
      '',
      '2025-03-15',
      '09:05',
      ...List.filled(17, ''),
      '232.0',
      ...List.filled(12, ''),
    ].join(',');
    final payload = await const SubmersionDivesCsvParser().parse(
      _bytes('$header\r\n$row'),
    );
    final dive = payload.entitiesOf(ImportEntityType.dives).single;
    final tank = (dive['tanks'] as List<Map<String, dynamic>>).single;
    expect(tank['workingPressure'], 232.0);
  });

  test(
    'reads the site place columns, helium and ordered custom fields',
    () async {
      // The #1814 columns carry what Location and the per-key custom columns
      // cannot: an island, a trimix tank, an empty field and the diver's order.
      final dive = goldenDives().first.copyWith(
        site: goldenSite.copyWith(island: 'Ambergris Caye'),
        tanks: const [
          DiveTank(id: 't1', volume: 12, gasMix: GasMix(o2: 18, he: 45)),
        ],
        customFields: const [
          DiveCustomField(id: 'a', key: 'Zeta', value: 'first', sortOrder: 0),
          DiveCustomField(id: 'b', key: 'Alpha', value: '', sortOrder: 1),
        ],
      );
      for (final units in [
        CsvExportUnits.metric,
        CsvExportUnits.fromSettings(imperial),
      ]) {
        final payload = await const SubmersionDivesCsvParser().parse(
          _bytes(CsvDivesWriter(units).write([dive])),
        );
        final site = payload.entitiesOf(ImportEntityType.sites).single;
        expect(site['city'], 'San Pedro');
        expect(site['island'], 'Ambergris Caye');
        expect(site['region'], 'Lighthouse Reef');
        expect(site['country'], 'Belize');
        final parsed = payload.entitiesOf(ImportEntityType.dives).single;
        final tank = (parsed['tanks'] as List<Map<String, dynamic>>).single;
        expect((tank['gasMix'] as GasMix).he, 45);
        expect(parsed['customFields'], [
          {'key': 'Zeta', 'value': 'first'},
          {'key': 'Alpha', 'value': ''},
        ]);
      }
    },
  );

  test('a file without the place columns still parses Location', () async {
    final payload = await const SubmersionDivesCsvParser().parse(
      _bytes(
        'Dive Number,Date,Time,Site,Location\n'
        '1,2025-03-15,09:05,Reef,"Town · Bay, Egypt"\n',
      ),
    );
    final site = payload.entitiesOf(ImportEntityType.sites).single;
    expect(site['region'], 'Bay');
    expect(site['country'], 'Egypt');
    expect(site.containsKey('city'), isFalse);
  });

  test('dive types come back under their own ids and names (#1834)', () async {
    final custom = DiveTypeEntity(
      id: 'search_recovery_1a2b3c4d',
      diverId: 'me',
      name: 'Search & Recovery',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    final dive = goldenDives().first.copyWith(diveTypeIds: ['boat', custom.id]);
    for (final units in [
      CsvExportUnits.metric,
      CsvExportUnits.fromSettings(imperial),
    ]) {
      final csv = CsvDivesWriter(
        units,
        diveTypesById: {custom.id: custom},
      ).write([dive]);
      final payload = await const SubmersionDivesCsvParser().parse(_bytes(csv));
      final parsed = payload.entitiesOf(ImportEntityType.dives).single;
      expect(parsed['diveTypeIds'], ['boat', custom.id]);
      final types = payload.entitiesOf(ImportEntityType.diveTypes);
      expect(
        types.firstWhere((t) => t['id'] == custom.id)['name'],
        'Search & Recovery',
      );
    }
  });

  test('names in another script stay apart without ids (#6232)', () async {
    final payload = await const SubmersionDivesCsvParser().parse(
      _bytes(
        'Dive Number,Date,Time,Dive Type\n'
        '1,2025-03-15,09:05,ボート 釣り; 講習 ダイブ; ナイト\n',
      ),
    );
    final types = payload.entitiesOf(ImportEntityType.diveTypes);
    expect(types.map((t) => t['name']), ['ボート 釣り', '講習 ダイブ', 'ナイト']);
    final parsed = payload.entitiesOf(ImportEntityType.dives).single;
    expect(parsed['diveTypeIds'], [for (final t in types) t['id']]);
  });

  test('a name ending in ";" still pairs with its id', () async {
    // "Rec;" joined with "; " reads "Rec;; Night"; splitting on the real
    // separator gives the two names back.
    final payload = await const SubmersionDivesCsvParser().parse(
      _bytes(
        'Dive Number,Date,Time,Dive Type,Dive Type IDs\n'
        '1,2025-03-15,09:05,"Rec;; Night",rec_1; night\n',
      ),
    );
    final parsed = payload.entitiesOf(ImportEntityType.dives).single;
    expect(parsed['diveTypeIds'], ['rec_1', 'night']);
    expect(
      payload.entitiesOf(ImportEntityType.diveTypes).map((t) => t['name']),
      ['Rec;', 'Night'],
    );
  });

  group('gas mixes (issue #4007)', () {
    Future<GasMix> roundTrip(GasMix mix) async {
      final dive = Dive(
        id: 'd',
        dateTime: DateTime.utc(2026, 10, 31, 10),
        tanks: [DiveTank(id: 't', volume: 12, gasMix: mix)],
      );
      final csv = CsvDivesWriter(CsvExportUnits.metric).write([dive]);
      final payload = await const SubmersionDivesCsvParser().parse(_bytes(csv));
      expect(payload.warnings, isEmpty);
      final parsed = payload.entitiesOf(ImportEntityType.dives).single;
      return (parsed['tanks'] as List).single['gasMix'] as GasMix;
    }

    test('a mix with no nitrogen comes back exactly', () async {
      final mix = await roundTrip(const GasMix(o2: 10.5, he: 89.5));
      expect(mix, const GasMix(o2: 10.5, he: 89.5));
      expect(mix.n2, 0);
    });

    test('a fractional trimix comes back exactly', () async {
      expect(
        await roundTrip(const GasMix(o2: 32.6, he: 17.4)),
        const GasMix(o2: 32.6, he: 17.4),
      );
    });

    test('a mix too fine for one decimal keeps a possible total', () async {
      final mix = await roundTrip(const GasMix(o2: 10.25, he: 89.75));
      expect(mix, const GasMix(o2: 10.3, he: 89.7));
      expect(mix.n2, greaterThanOrEqualTo(-1e-9));
    });

    test('a file already exported at 101% caps helium and says so', () async {
      final payload = await const SubmersionDivesCsvParser().parse(
        _bytes(
          'Dive Number,Date,Time,O2 %,He %\n'
          '1,2025-03-15,09:05,21,35\n'
          '2,2025-03-16,09:05,11,90\n',
        ),
      );
      final dives = payload.entitiesOf(ImportEntityType.dives);
      GasMix gasOf(int i) =>
          (dives[i]['tanks'] as List).single['gasMix'] as GasMix;
      expect(gasOf(0), const GasMix(o2: 21, he: 35));
      expect(gasOf(1), const GasMix(o2: 11, he: 89));
      expect(gasOf(1).n2, 0);

      final warning = payload.warnings.single;
      expect(warning.severity, ImportWarningSeverity.warning);
      expect(warning.code, ImportWarningCode.gasMixesCapped);
      expect(warning.entityType, ImportEntityType.dives);
      expect(warning.itemIndex, 1);
      expect(warning.sourceRow, 3);
      expect(warning.field, 'He %');
      expect(
        warning.message,
        'Row 3 has O2 11 % and He 90 %, over 100 % together; '
        'He was reduced to 89 %',
      );
    });

    test('a helium-only overflow from a blank O2 is capped too', () async {
      final payload = await const SubmersionDivesCsvParser().parse(
        _bytes('Date,O2 %,He %\n2025-03-15,,90\n'),
      );
      final dive = payload.entitiesOf(ImportEntityType.dives).single;
      expect(
        (dive['tanks'] as List).single['gasMix'],
        const GasMix(o2: 21, he: 79),
      );
      expect(payload.warnings.single.code, ImportWarningCode.gasMixesCapped);
    });

    test('oxygen alone over 100 leaves nothing for helium to give', () async {
      final payload = await const SubmersionDivesCsvParser().parse(
        _bytes('Date,O2 %,He %\n2025-03-15,120,0\n'),
      );
      final dive = payload.entitiesOf(ImportEntityType.dives).single;
      expect(
        (dive['tanks'] as List).single['gasMix'],
        const GasMix(o2: 120, he: 0),
      );
      expect(payload.warnings, isEmpty);
    });
  });

  test('ids that cannot pair with the names keep a rebuilt name', () async {
    final payload = await const SubmersionDivesCsvParser().parse(
      _bytes(
        'Dive Number,Date,Time,Dive Type,Dive Type IDs\n'
        '1,2025-03-15,09:05,A; B; C,rec_1; night\n',
      ),
    );
    final types = payload.entitiesOf(ImportEntityType.diveTypes);
    expect(types.map((t) => t['name']), ['Rec 1', 'Night']);
    expect(types.map((t) => t['nameFromId']), [true, true]);
  });
}
