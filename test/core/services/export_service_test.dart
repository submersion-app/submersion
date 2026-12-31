import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/services/export/export_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank_pressure_export.dart';

import '../../helpers/mock_channels.dart';
import '../../helpers/tank_pressure_export_fixtures.dart';

void main() {
  late ExportService exportService;
  late Directory testDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();

    // Create a temporary directory for tests
    testDir = await Directory.systemTemp.createTemp('submersion_test_');

    // Mock the path_provider channel
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (MethodCall methodCall) async {
            // The documents directory exports land in, and the temp space
            // the full backup is built in (issue #4249).
            if (methodCall.method == 'getApplicationDocumentsDirectory' ||
                methodCall.method == 'getTemporaryDirectory') {
              return testDir.path;
            }
            return null;
          },
        );

    // Mock the share_plus channel
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/share'),
          (MethodCall methodCall) async {
            // Return success for shareFiles
            return null;
          },
        );
  });
  tearDownAll(clearPathAndShareChannelMocks);

  tearDownAll(() async {
    // Clean up the temp directory
    if (await testDir.exists()) {
      await testDir.delete(recursive: true);
    }
  });

  setUp(() {
    exportService = ExportService();
  });

  // Helper to read CSV content from the exported file path
  Future<String> readCsvFromPath(String filePath) async {
    return await File(filePath).readAsString();
  }

  group('CSV Injection Prevention', () {
    test(
      'exportTripsToCsv writes Markdown notes as plain words (#3683)',
      () async {
        final now = DateTime.now();
        final trip = Trip(
          id: 'test-md',
          name: 'Bonaire',
          startDate: DateTime(2024, 1, 1),
          endDate: DateTime(2024, 1, 7),
          notes: '# Plan\n**Bring torch**',
          createdAt: now,
          updatedAt: now,
        );
        final csvOutput = await readCsvFromPath(
          await exportService.exportTripsToCsv([trip]),
        );
        expect(csvOutput, contains('Plan Bring torch'));
        expect(csvOutput, isNot(contains('**')));
      },
    );

    test(
      'a custom trip scale with a missing threshold exports custom',
      () async {
        final now = DateTime.now();
        final csvOutput = await readCsvFromPath(
          await exportService.exportTripsToCsv([
            Trip(
              id: 'half',
              name: 'Half',
              startDate: DateTime(2024, 1, 1),
              endDate: DateTime(2024, 1, 2),
              visibilityScalePreset: VisibilityScalePreset.custom,
              visibilityExcellentM: 8,
              createdAt: now,
              updatedAt: now,
            ),
          ]),
        );
        expect(
          csvOutput.trim().split(RegExp(r'\r?\n'))[1],
          endsWith(',custom'),
        );
      },
    );

    test('a custom trip scale typed in feet exports two decimals', () async {
      final now = DateTime.now();
      final csvOutput = await readCsvFromPath(
        await exportService.exportTripsToCsv([
          Trip(
            id: 'ft',
            name: 'Lake',
            startDate: DateTime(2024, 1, 1),
            endDate: DateTime(2024, 1, 2),
            visibilityScalePreset: VisibilityScalePreset.custom,
            visibilityExcellentM: 7.62,
            visibilityGoodM: 3.6576,
            visibilityModerateM: 1.2192,
            createdAt: now,
            updatedAt: now,
          ),
        ]),
      );
      expect(csvOutput, contains('custom 7.62/3.66/1.22 m'));
    });

    test('exportTripsToCsv writes the trip visibility scale (#5543)', () async {
      final now = DateTime.now();
      Trip trip(String id, VisibilityScalePreset? preset) => Trip(
        id: id,
        name: id,
        startDate: DateTime(2024, 1, 1),
        endDate: DateTime(2024, 1, 7),
        visibilityScalePreset: preset,
        visibilityExcellentM: 8,
        visibilityGoodM: 4,
        visibilityModerateM: 1.5,
        createdAt: now,
        updatedAt: now,
      );
      final csvOutput = await readCsvFromPath(
        await exportService.exportTripsToCsv([
          trip('Red Sea', VisibilityScalePreset.tropical),
          trip('Puget', VisibilityScalePreset.custom),
          trip('Home', null),
        ]),
      );
      final lines = csvOutput.trim().split(RegExp(r'\r?\n'));
      expect(lines.first, endsWith('Visibility Scale'));
      expect(lines[1], endsWith(',tropical'));
      expect(lines[2], endsWith(',custom 8/4/1.5 m'));
      expect(lines[3], endsWith(','));
    });

    test('exportTripsToCsv sanitizes formula injection in trip name', () async {
      // Create a trip with a malicious name starting with '='
      final now = DateTime.now();
      final maliciousTrip = Trip(
        id: 'test-1',
        name: '=SUM(A1:A10)',
        startDate: DateTime(2024, 1, 1),
        endDate: DateTime(2024, 1, 7),
        location: 'Test Location',
        notes: '',
        createdAt: now,
        updatedAt: now,
      );

      final filePath = await exportService.exportTripsToCsv([maliciousTrip]);
      final csvOutput = await readCsvFromPath(filePath);

      // The CSV should contain the sanitized version with a leading single quote
      expect(csvOutput, contains("'=SUM(A1:A10)"));
      // Should NOT contain the raw formula
      expect(csvOutput, isNot(contains('\n=SUM(A1:A10),')));
    });

    test('exportTripsToCsv sanitizes all dangerous characters', () async {
      final now = DateTime.now();
      final dangerousTrips = [
        Trip(
          id: 'test-1',
          name: '=FORMULA()',
          startDate: DateTime(2024, 1, 1),
          endDate: DateTime(2024, 1, 2),
          location: '+PLUSFORMULA()',
          resortName: '-MINUSFORMULA()',
          liveaboardName: '@ATFORMULA()',
          notes: '',
          createdAt: now,
          updatedAt: now,
        ),
      ];

      final filePath = await exportService.exportTripsToCsv(dangerousTrips);
      final csvOutput = await readCsvFromPath(filePath);

      // All dangerous characters should be prefixed with single quote
      expect(csvOutput, contains("'=FORMULA()"));
      expect(csvOutput, contains("'+PLUSFORMULA()"));
      expect(csvOutput, contains("'-MINUSFORMULA()"));
      expect(csvOutput, contains("'@ATFORMULA()"));
    });

    test(
      'exportTripsToCsv sanitizes tab and carriage return characters',
      () async {
        final now = DateTime.now();
        final dangerousTrips = [
          Trip(
            id: 'test-1',
            name: '\tTABFORMULA()',
            startDate: DateTime(2024, 1, 1),
            endDate: DateTime(2024, 1, 2),
            location: '\rCRFORMULA()',
            resortName: '|PIPEFORMULA()',
            notes: '',
            createdAt: now,
            updatedAt: now,
          ),
        ];

        final filePath = await exportService.exportTripsToCsv(dangerousTrips);
        final csvOutput = await readCsvFromPath(filePath);

        // Tab, carriage return, and pipe characters should be prefixed with single quote
        expect(csvOutput, contains("'\tTABFORMULA()"));
        expect(csvOutput, contains("'\rCRFORMULA()"));
        expect(csvOutput, contains("'|PIPEFORMULA()"));
      },
    );

    test('exportTripsToCsv does not modify safe strings', () async {
      final now = DateTime.now();
      final safeTrip = Trip(
        id: 'test-1',
        name: 'Safe Trip Name',
        startDate: DateTime(2024, 1, 1),
        endDate: DateTime(2024, 1, 7),
        location: 'Maldives',
        resortName: 'Paradise Resort',
        liveaboardName: 'Ocean Explorer',
        notes: 'Great diving conditions',
        createdAt: now,
        updatedAt: now,
      );

      final filePath = await exportService.exportTripsToCsv([safeTrip]);
      final csvOutput = await readCsvFromPath(filePath);

      // Safe strings should remain unchanged (no leading single quote)
      expect(csvOutput, contains('Safe Trip Name'));
      expect(csvOutput, contains('Maldives'));
      expect(csvOutput, contains('Paradise Resort'));
      expect(csvOutput, contains('Ocean Explorer'));
      expect(csvOutput, contains('Great diving conditions'));

      // Should NOT have unnecessary quotes
      expect(csvOutput, isNot(contains("'Safe Trip Name")));
      expect(csvOutput, isNot(contains("'Maldives")));
    });

    test(
      'exportTripsToCsv handles strings starting with hyphen in middle',
      () async {
        // A hyphen in the middle of a string should not be prefixed
        final now = DateTime.now();
        final trip = Trip(
          id: 'test-1',
          name: 'Red Sea - Best Diving',
          startDate: DateTime(2024, 1, 1),
          endDate: DateTime(2024, 1, 7),
          location: 'Egypt',
          notes: '',
          createdAt: now,
          updatedAt: now,
        );

        final filePath = await exportService.exportTripsToCsv([trip]);
        final csvOutput = await readCsvFromPath(filePath);

        // The hyphen is not at the start, so no sanitization needed
        expect(csvOutput, contains('Red Sea - Best Diving'));
        expect(csvOutput, isNot(contains("'Red Sea - Best Diving")));
      },
    );

    test('exportTripsToCsv sanitizes notes field', () async {
      final now = DateTime.now();
      final trip = Trip(
        id: 'test-1',
        name: 'Test Trip',
        startDate: DateTime(2024, 1, 1),
        endDate: DateTime(2024, 1, 7),
        location: 'Test',
        notes: '=EVIL_FORMULA()',
        createdAt: now,
        updatedAt: now,
      );

      final filePath = await exportService.exportTripsToCsv([trip]);
      final csvOutput = await readCsvFromPath(filePath);

      // Notes should be sanitized
      expect(csvOutput, contains("'=EVIL_FORMULA()"));
    });

    test('exportTripsToCsv handles null and empty values safely', () async {
      final now = DateTime.now();
      final trip = Trip(
        id: 'test-1',
        name: 'Test Trip',
        startDate: DateTime(2024, 1, 1),
        endDate: DateTime(2024, 1, 7),
        location: null,
        resortName: null,
        liveaboardName: null,
        notes: '',
        createdAt: now,
        updatedAt: now,
      );

      final filePath = await exportService.exportTripsToCsv([trip]);
      final csvOutput = await readCsvFromPath(filePath);

      // Should not crash and should produce valid CSV
      expect(csvOutput, isNotEmpty);
      expect(csvOutput, contains('Test Trip'));
    });
  });

  group('UDDF export with tank pressure', () {
    test('exportDivesToUddf includes tankpressure elements with ref', () async {
      final dive = Dive(
        id: 'dive-1',
        dateTime: DateTime(2025, 6, 15, 10, 30),
        maxDepth: 20.0,
        profile: [
          const DiveProfilePoint(timestamp: 0, depth: 0.0),
          const DiveProfilePoint(timestamp: 60, depth: 10.0),
          const DiveProfilePoint(timestamp: 120, depth: 20.0),
          const DiveProfilePoint(timestamp: 180, depth: 10.0),
          const DiveProfilePoint(timestamp: 240, depth: 0.0),
        ],
        tanks: [
          const DiveTank(id: 'tank-a', startPressure: 200, endPressure: 150),
          const DiveTank(id: 'tank-b', startPressure: 190, endPressure: 140),
        ],
      );

      final tankPressures = <String, DiveTankPressureExport>{
        'dive-1': testPressureExport({
          'tank-a': [
            const TankPressurePoint(
              tankId: 'tank-a',
              timestamp: 0,
              pressure: 200.0,
            ),
            const TankPressurePoint(
              tankId: 'tank-a',
              timestamp: 120,
              pressure: 175.0,
            ),
            const TankPressurePoint(
              tankId: 'tank-a',
              timestamp: 240,
              pressure: 150.0,
            ),
          ],
          'tank-b': [
            const TankPressurePoint(
              tankId: 'tank-b',
              timestamp: 0,
              pressure: 190.0,
            ),
            const TankPressurePoint(
              tankId: 'tank-b',
              timestamp: 120,
              pressure: 165.0,
            ),
            const TankPressurePoint(
              tankId: 'tank-b',
              timestamp: 240,
              pressure: 140.0,
            ),
          ],
        }),
      };

      final path = await exportService.exportDivesToUddf([
        dive,
      ], diveTankPressures: tankPressures);

      // Read the generated file to verify tankpressure elements
      final uddfFile = File(path);
      expect(await uddfFile.exists(), isTrue);
      final xml = await uddfFile.readAsString();

      // Each tankpressure names the <tankdata> the export declares for its
      // cylinder (issue #1874).
      expect(xml, contains('tankpressure'));
      expect(xml, contains('id="tank_tank-a"'));
      expect(xml, contains('ref="tank_tank-a"'));
      expect(xml, contains('ref="tank_tank-b"'));

      // Pressure values should be in Pascal (bar * 100000)
      expect(xml, contains('20000000')); // 200.0 bar
      expect(xml, contains('19000000')); // 190.0 bar

      // Clean up
      if (await uddfFile.exists()) await uddfFile.delete();
    });

    test('exportAllDataToUddf includes tankpressure with ref', () async {
      final dive = Dive(
        id: 'dive-full',
        dateTime: DateTime(2025, 6, 15, 10, 30),
        maxDepth: 20.0,
        profile: [
          const DiveProfilePoint(timestamp: 0, depth: 0.0),
          const DiveProfilePoint(timestamp: 60, depth: 20.0),
          const DiveProfilePoint(timestamp: 120, depth: 0.0),
        ],
        tanks: [
          const DiveTank(id: 'tank-full', startPressure: 200, endPressure: 150),
        ],
      );

      final tankPressures = <String, DiveTankPressureExport>{
        'dive-full': testPressureExport({
          'tank-full': [
            const TankPressurePoint(
              tankId: 'tank-full',
              timestamp: 0,
              pressure: 200.0,
            ),
            const TankPressurePoint(
              tankId: 'tank-full',
              timestamp: 120,
              pressure: 150.0,
            ),
          ],
        }),
      };

      final path = await exportService.exportAllDataToUddf(
        dives: [dive],
        diveTankPressures: tankPressures,
      );

      final uddfFile = File(path);
      expect(await uddfFile.exists(), isTrue);
      final xml = await uddfFile.readAsString();

      expect(xml, contains('tankpressure'));
      // Full export includes tankdata id and matching tankpressure ref
      expect(xml, contains('id="tank_tank-full"'));
      expect(xml, contains('ref="tank_tank-full"'));

      if (await uddfFile.exists()) await uddfFile.delete();
    });

    test('exportDivesToUddf works without tank pressures', () async {
      final dive = Dive(
        id: 'dive-2',
        dateTime: DateTime(2025, 6, 15, 10, 30),
        maxDepth: 15.0,
        profile: [
          const DiveProfilePoint(timestamp: 0, depth: 0.0),
          const DiveProfilePoint(timestamp: 60, depth: 15.0),
          const DiveProfilePoint(timestamp: 120, depth: 0.0),
        ],
      );

      final path = await exportService.exportDivesToUddf([dive]);

      final uddfFile = File(path);
      expect(await uddfFile.exists(), isTrue);
      final xml = await uddfFile.readAsString();

      // Should not contain tankpressure elements
      expect(xml, isNot(contains('tankpressure')));

      if (await uddfFile.exists()) await uddfFile.delete();
    });
  });
}
