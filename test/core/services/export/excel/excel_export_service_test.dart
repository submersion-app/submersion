import 'package:excel_community/excel_community.dart' as xl;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/services/export/excel/excel_export_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';

void main() {
  late ExcelExportService service;

  setUp(() {
    service = ExcelExportService();
  });

  Dive makeDive({
    String id = 'dive-1',
    int? diveNumber,
    DateTime? dateTime,
    Duration? bottomTime,
    Duration? runtime,
    double? maxDepth,
    double? avgDepth,
    double? waterTemp,
  }) {
    return Dive(
      id: id,
      diveNumber: diveNumber,
      dateTime: dateTime ?? DateTime(2026, 3, 28, 10, 0),
      bottomTime: bottomTime,
      runtime: runtime,
      maxDepth: maxDepth,
      avgDepth: avgDepth,
      waterTemp: waterTemp,
      tanks: const [],
      profile: const [],
      gear: looseGear(const []),
      notes: '',
      photoIds: const [],
      sightings: const [],
      weights: const [],
      tags: const [],
    );
  }

  group('generateExcelBytes', () {
    test('generates valid Excel bytes with bottomTime data', () async {
      final dives = [
        makeDive(
          id: 'd1',
          diveNumber: 1,
          bottomTime: const Duration(minutes: 45),
          runtime: const Duration(minutes: 50),
          maxDepth: 25.0,
          waterTemp: 22.0,
        ),
        makeDive(
          id: 'd2',
          diveNumber: 2,
          bottomTime: const Duration(minutes: 30),
          runtime: const Duration(minutes: 35),
          maxDepth: 18.0,
          waterTemp: 24.0,
        ),
      ];

      final bytes = await service.generateExcelBytes(
        dives: dives,
        sites: const [],
        equipment: const [],
        depthUnit: DepthUnit.meters,
        temperatureUnit: TemperatureUnit.celsius,
        pressureUnit: PressureUnit.bar,
        volumeUnit: VolumeUnit.liters,
        dateFormat: DateFormatPreference.yyyymmdd,
      );

      // Should produce valid XLSX bytes
      expect(bytes, isNotEmpty);
      // XLSX files start with PK zip header
      expect(bytes[0], 0x50); // 'P'
      expect(bytes[1], 0x4B); // 'K'
    });

    test('workbook carries no stray default sheet', () async {
      final bytes = await service.generateExcelBytes(
        dives: [makeDive(id: 'd1', diveNumber: 1, maxDepth: 20.0)],
        sites: const [],
        equipment: const [],
        depthUnit: DepthUnit.meters,
        temperatureUnit: TemperatureUnit.celsius,
        pressureUnit: PressureUnit.bar,
        volumeUnit: VolumeUnit.liters,
        dateFormat: DateFormatPreference.yyyymmdd,
      );

      final excel = xl.Excel.decodeBytes(bytes);

      // The excel package will not delete a workbook's last remaining sheet,
      // so the default sheet has to be removed after the real ones exist.
      expect(excel.tables.keys, isNot(contains('Sheet1')));
      expect(excel.tables.keys, contains('Dives'));
    });

    test('a range dive fills Visibility Min and Max (issue #3226)', () async {
      final bytes = await service.generateExcelBytes(
        dives: [
          makeDive(
            id: 'd1',
            diveNumber: 1,
          ).copyWith(visibilityMinMeters: 6, visibilityMaxMeters: 12),
        ],
        sites: const [],
        equipment: const [],
        depthUnit: DepthUnit.meters,
        temperatureUnit: TemperatureUnit.celsius,
        pressureUnit: PressureUnit.bar,
        volumeUnit: VolumeUnit.liters,
        dateFormat: DateFormatPreference.yyyymmdd,
      );

      final sheet = xl.Excel.decodeBytes(bytes).tables['Dives']!;
      final header = [for (final c in sheet.rows.first) c?.value?.toString()];
      final row = [for (final c in sheet.rows[1]) c?.value?.toString()];
      String? cell(String name) => row[header.indexOf(name)];
      expect(cell('Visibility Min (m)'), '6.0');
      expect(cell('Visibility Max (m)'), '12.0');
      expect(cell('Visibility (m)'), anyOf(isNull, ''));
    });

    test('swell fills a height or a range in the depth unit (#5197)', () async {
      final bytes = await service.generateExcelBytes(
        dives: [
          makeDive(id: 'd1', diveNumber: 1).copyWith(swellHeight: 0.8),
          makeDive(
            id: 'd2',
            diveNumber: 2,
          ).copyWith(swellMinMeters: 0.5, swellMaxMeters: 1.25),
        ],
        sites: const [],
        equipment: const [],
        depthUnit: DepthUnit.meters,
        temperatureUnit: TemperatureUnit.celsius,
        pressureUnit: PressureUnit.bar,
        volumeUnit: VolumeUnit.liters,
        dateFormat: DateFormatPreference.yyyymmdd,
      );

      final sheet = xl.Excel.decodeBytes(bytes).tables['Dives']!;
      final header = [for (final c in sheet.rows.first) c?.value?.toString()];
      String? cell(int row, String name) =>
          sheet.rows[row][header.indexOf(name)]?.value?.toString();
      expect(cell(1, 'Swell Height (m)'), '0.8');
      expect(cell(1, 'Swell Min (m)'), anyOf(isNull, ''));
      expect(cell(2, 'Swell Height (m)'), anyOf(isNull, ''));
      expect(cell(2, 'Swell Min (m)'), '0.5');
      expect(cell(2, 'Swell Max (m)'), '1.25');
    });

    test(
      'swell range ends in feet keep one decimal, as the chips (#5197)',
      () async {
        final bytes = await service.generateExcelBytes(
          dives: [
            makeDive(
              id: 'd1',
              diveNumber: 1,
            ).copyWith(swellMinMeters: 0.5, swellMaxMeters: 1.25),
          ],
          sites: const [],
          equipment: const [],
          depthUnit: DepthUnit.feet,
          temperatureUnit: TemperatureUnit.celsius,
          pressureUnit: PressureUnit.bar,
          volumeUnit: VolumeUnit.liters,
          dateFormat: DateFormatPreference.yyyymmdd,
        );

        final sheet = xl.Excel.decodeBytes(bytes).tables['Dives']!;
        final header = [for (final c in sheet.rows.first) c?.value?.toString()];
        String? cell(String name) =>
            sheet.rows[1][header.indexOf(name)]?.value?.toString();
        expect(cell('Swell Min (ft)'), '1.6');
        expect(cell('Swell Max (ft)'), '4.1');
      },
    );

    test('a measured dive leaves the range columns empty', () async {
      // A measurement beside a stale range, as an old device's sync leaves.
      final bytes = await service.generateExcelBytes(
        dives: [
          makeDive(id: 'd1', diveNumber: 1).copyWith(
            visibilityMeters: 8,
            visibilityMinMeters: 6,
            visibilityMaxMeters: 12,
          ),
        ],
        sites: const [],
        equipment: const [],
        depthUnit: DepthUnit.meters,
        temperatureUnit: TemperatureUnit.celsius,
        pressureUnit: PressureUnit.bar,
        volumeUnit: VolumeUnit.liters,
        dateFormat: DateFormatPreference.yyyymmdd,
      );

      final sheet = xl.Excel.decodeBytes(bytes).tables['Dives']!;
      final header = [for (final c in sheet.rows.first) c?.value?.toString()];
      final row = [for (final c in sheet.rows[1]) c?.value?.toString()];
      String? cell(String name) => row[header.indexOf(name)];
      expect(cell('Visibility (m)'), '8.0');
      expect(cell('Visibility Min (m)'), anyOf(isNull, ''));
      expect(cell('Visibility Max (m)'), anyOf(isNull, ''));
    });

    test('generates Excel with null bottomTime', () async {
      final dives = [makeDive(id: 'd1', diveNumber: 1, maxDepth: 20.0)];

      final bytes = await service.generateExcelBytes(
        dives: dives,
        sites: const [],
        equipment: const [],
        depthUnit: DepthUnit.meters,
        temperatureUnit: TemperatureUnit.celsius,
        pressureUnit: PressureUnit.bar,
        volumeUnit: VolumeUnit.liters,
        dateFormat: DateFormatPreference.yyyymmdd,
      );

      expect(bytes, isNotEmpty);
    });

    test('statistics sheet includes bottomTime calculations', () async {
      // Multiple dives to trigger summary statistics (longest dive, total time)
      final dives = [
        makeDive(
          id: 'd1',
          diveNumber: 1,
          bottomTime: const Duration(minutes: 45),
          maxDepth: 25.0,
          waterTemp: 22.0,
        ),
        makeDive(
          id: 'd2',
          diveNumber: 2,
          bottomTime: const Duration(minutes: 60),
          maxDepth: 30.0,
          waterTemp: 20.0,
          dateTime: DateTime(2026, 3, 29, 10, 0),
        ),
        makeDive(
          id: 'd3',
          diveNumber: 3,
          bottomTime: const Duration(minutes: 30),
          maxDepth: 15.0,
          waterTemp: 24.0,
          dateTime: DateTime(2025, 6, 15, 10, 0), // Different year
        ),
      ];

      final bytes = await service.generateExcelBytes(
        dives: dives,
        sites: const [],
        equipment: const [],
        depthUnit: DepthUnit.meters,
        temperatureUnit: TemperatureUnit.celsius,
        pressureUnit: PressureUnit.bar,
        volumeUnit: VolumeUnit.liters,
        dateFormat: DateFormatPreference.yyyymmdd,
      );

      // Excel was generated without errors
      expect(bytes, isNotEmpty);
      expect(bytes.length, greaterThan(100));
    });
  });
}
