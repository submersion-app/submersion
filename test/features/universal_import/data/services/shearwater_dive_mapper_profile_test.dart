import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_warning.dart';
import 'package:submersion/features/universal_import/data/services/shearwater_db_reader.dart';
import 'package:submersion/features/universal_import/data/services/shearwater_dive_mapper.dart';

void main() {
  group('ShearwaterDiveMapper', () {
    group('mapDive', () {
      test('falls back to metadata when no decompressed data', () async {
        const rawDive = ShearwaterRawDive(
          diveId: 'ffi-test',
          diveDate: '2025-06-15 10:30:00',
          depth: 20.0,
          diveLengthTime: 3000,
        );

        final warnings = <ImportWarning>[];
        final result = await ShearwaterDiveMapper.mapDive(
          rawDive,
          warnings: warnings,
        );

        expect(result['importSource'], 'shearwater_cloud');
        expect(result['importId'], 'ffi-test');
        expect(result['maxDepth'], 20.0);
        // No warning expected because there was no decompressed data to parse
        expect(warnings, isEmpty);
      });

      test('rethrows platform exception from FFI', () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        // Provide decompressed data so it attempts FFI parsing.
        // In the test environment, the Pigeon channel throws a
        // PlatformException (channel-error). Platform-level errors are
        // rethrown so the parser can detect FFI is unavailable.
        final rawDive = ShearwaterRawDive(
          diveId: 'ffi-test',
          diveDate: '2025-06-15 10:30:00',
          depth: 20.0,
          diveLengthTime: 3000,
          fileName: 'Teric[AABB1234]#10 2025-06-15 10-30-00.swlogzp',
          decompressedLogData: Uint8List.fromList(List.filled(100, 0)),
        );

        expect(
          () => ShearwaterDiveMapper.mapDive(rawDive),
          throwsA(isA<PlatformException>()),
        );
      });

      test('reports a browser, which has no decoder, as a missing one', () {
        TestWidgetsFlutterBinding.ensureInitialized();
        const channel =
            'dev.flutter.pigeon.libdivecomputer_plugin.DiveComputerHostApi.'
            'parseRawDiveData';
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        // What a browser's message codec throws before anything is sent.
        messenger.setMockMessageHandler(
          channel,
          (_) => throw UnsupportedError('Int64 accessor'),
        );
        addTearDown(() => messenger.setMockMessageHandler(channel, null));
        final rawDive = ShearwaterRawDive(
          diveId: 'browser',
          fileName: 'Teric[AABB1234]#10 2025-06-15 10-30-00.swlogzp',
          decompressedLogData: Uint8List.fromList(List.filled(100, 0)),
        );

        expect(
          () => ShearwaterDiveMapper.mapDive(rawDive),
          throwsA(isA<MissingPluginException>()),
        );
      });

      test('returns metadata only when model is unknown', () async {
        final rawDive = ShearwaterRawDive(
          diveId: 'test-unknown',
          fileName: 'UnknownModel[ABCD]#1 2025-1-1 0-0-0.swlogzp',
          decompressedLogData: Uint8List.fromList([1, 2, 3]),
        );
        final warnings = <ImportWarning>[];
        final result = await ShearwaterDiveMapper.mapDive(
          rawDive,
          warnings: warnings,
        );
        expect(result['profile'], isEmpty);
        expect(warnings, isNotEmpty);
        expect(warnings.first.message, contains('Could not determine'));
        expect(warnings.first.severity, ImportWarningSeverity.warning);
        expect(warnings.first.entityType, ImportEntityType.dives);
      });

      // The import summary shows coded warnings only. Each of these leaves a
      // dive without its profile, so each must say so under one code.
      group('summary codes', () {
        const channel =
            'dev.flutter.pigeon.libdivecomputer_plugin.DiveComputerHostApi.'
            'parseRawDiveData';

        ShearwaterRawDive teric() => ShearwaterRawDive(
          diveId: 'teric-1',
          fileName: 'Teric[AABB1234]#10 2025-06-15 10-30-00.swlogzp',
          decompressedLogData: Uint8List.fromList(List.filled(100, 0)),
        );

        /// Answers the decode call with [reply], a pigeon reply list.
        void answerDecode(List<Object?> reply) {
          final messenger =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          messenger.setMockMessageHandler(
            channel,
            (_) async => const StandardMessageCodec().encodeMessage(reply),
          );
          addTearDown(() => messenger.setMockMessageHandler(channel, null));
        }

        setUp(TestWidgetsFlutterBinding.ensureInitialized);

        test('an unknown model is coded as an unreadable profile', () async {
          final warnings = <ImportWarning>[];
          await ShearwaterDiveMapper.mapDive(
            ShearwaterRawDive(
              diveId: 'test-unknown',
              fileName: 'UnknownModel[ABCD]#1 2025-1-1 0-0-0.swlogzp',
              decompressedLogData: Uint8List.fromList([1, 2, 3]),
            ),
            warnings: warnings,
          );

          expect(warnings.single.code, ImportWarningCode.profileUnreadable);
        });

        test(
          'a decoder that rejects the data is coded as unreadable',
          () async {
            answerDecode(['PARSE_ERROR', 'corrupt dive data', null]);
            final warnings = <ImportWarning>[];

            final result = await ShearwaterDiveMapper.mapDive(
              teric(),
              warnings: warnings,
            );

            expect(result['profile'], isEmpty);
            expect(warnings.single.code, ImportWarningCode.profileUnreadable);
            expect(warnings.single.message, contains('PARSE_ERROR'));
          },
        );

        test('any other decode failure is coded as unreadable', () async {
          // A reply that is not a ParsedDive fails the cast, which is neither
          // a platform nor a plugin error.
          answerDecode(['not a parsed dive']);
          final warnings = <ImportWarning>[];

          await ShearwaterDiveMapper.mapDive(teric(), warnings: warnings);

          expect(warnings.single.code, ImportWarningCode.profileUnreadable);
        });

        group('rebreather transmitter names (#5933)', () {
          // An export that calls the dive CCR, with an `O2` transmitter
          // carrying the first gas profile, as every row does.
          ShearwaterRawDive ccrExport() => ShearwaterRawDive(
            diveId: 'teric-1',
            fileName: 'Teric[AABB1234]#10 2025-06-15 10-30-00.swlogzp',
            decompressedLogData: Uint8List.fromList(List.filled(100, 0)),
            apparatus: 'Closed Circuit',
            footerJson: const {'UnitSystem': 1},
            tankProfileData: const {
              'TankData': [
                {
                  'StartPressurePSI': '2000',
                  'EndPressurePSI': '1000',
                  'GasProfile': {'O2Percent': 10, 'HePercent': 70},
                  'DiveTransmitter': {
                    'TankIndex': 0,
                    'IsOn': true,
                    'Name': 'O2',
                  },
                },
              ],
            },
          );

          Map<String, dynamic> onlyTank(Map<String, dynamic> dive) =>
              (dive['tanks'] as List<Map<String, dynamic>>).single;

          test('without a readable raw log, the name decides', () async {
            answerDecode(['PARSE_ERROR', 'corrupt dive data', null]);

            final result = await ShearwaterDiveMapper.mapDive(ccrExport());

            expect(onlyTank(result)['gasMix'], const GasMix(o2: 100, he: 0));
            expect(onlyTank(result)['role'], TankRole.oxygenSupply.name);
          });

          test('a raw log that says open circuit overrules the name', () async {
            final parsed = pigeon.ParsedDive(
              fingerprint: 'fp',
              dateTimeYear: 2025,
              dateTimeMonth: 6,
              dateTimeDay: 15,
              dateTimeHour: 10,
              dateTimeMinute: 30,
              dateTimeSecond: 0,
              maxDepthMeters: 30,
              avgDepthMeters: 18,
              durationSeconds: 20,
              diveMode: 'oc',
              samples: [pigeon.ProfileSample(timeSeconds: 0, depthMeters: 1.0)],
              tanks: [],
              gasMixes: [],
              events: [],
            );
            final messenger = TestDefaultBinaryMessengerBinding
                .instance
                .defaultBinaryMessenger;
            messenger.setMockMessageHandler(channel, (_) async {
              return pigeon.DiveComputerHostApi.pigeonChannelCodec
                  .encodeMessage(<Object?>[parsed]);
            });
            addTearDown(() => messenger.setMockMessageHandler(channel, null));

            final result = await ShearwaterDiveMapper.mapDive(ccrExport());

            expect(result['diveMode'], DiveMode.oc);
            expect(onlyTank(result)['gasMix'], const GasMix(o2: 10, he: 70));
            expect(onlyTank(result).containsKey('role'), isFalse);
          });
        });

        test(
          'a successful decode aligns gf99 onto the parsed samples',
          () async {
            final parsed = pigeon.ParsedDive(
              fingerprint: 'fp',
              dateTimeYear: 2025,
              dateTimeMonth: 6,
              dateTimeDay: 15,
              dateTimeHour: 10,
              dateTimeMinute: 30,
              dateTimeSecond: 0,
              maxDepthMeters: 30,
              avgDepthMeters: 18,
              durationSeconds: 20,
              samples: [
                pigeon.ProfileSample(timeSeconds: 0, depthMeters: 1.0),
                pigeon.ProfileSample(
                  timeSeconds: 10,
                  depthMeters: 20.0,
                  aveloBuoyancy: -0.393,
                  aveloGasRemaining: 64,
                  computerRmv: 10.68,
                ),
                pigeon.ProfileSample(timeSeconds: 20, depthMeters: 5.0),
              ],
              tanks: [],
              gasMixes: [],
              events: [],
            );
            final messenger = TestDefaultBinaryMessengerBinding
                .instance
                .defaultBinaryMessenger;
            messenger.setMockMessageHandler(channel, (_) async {
              return pigeon.DiveComputerHostApi.pigeonChannelCodec
                  .encodeMessage(<Object?>[parsed]);
            });
            addTearDown(() => messenger.setMockMessageHandler(channel, null));

            final rawDive = ShearwaterRawDive(
              diveId: 'teric-1',
              fileName: 'Teric[AABB1234]#10 2025-06-15 10-30-00.swlogzp',
              decompressedLogData: Uint8List.fromList(List.filled(100, 0)),
              gf99Samples: const [
                ShearwaterGf99Sample(timeSeconds: 0, gf99: 4),
                ShearwaterGf99Sample(timeSeconds: 10, gf99: 31),
                ShearwaterGf99Sample(timeSeconds: 20, gf99: 62),
              ],
            );
            final warnings = <ImportWarning>[];
            final result = await ShearwaterDiveMapper.mapDive(
              rawDive,
              warnings: warnings,
            );

            expect(warnings, isEmpty);
            final profile = result['profile'] as List<Map<String, dynamic>>;
            expect(profile.map((p) => p['gf99']), [4, 31, 62]);
            expect(profile.map((p) => p['depth']), [1.0, 20.0, 5.0]);
            // The Avelo samples survive the alignment (#4664).
            expect(profile[1]['aveloBuoyancy'], -0.393);
            expect(profile[1]['aveloGasRemaining'], 64);
            expect(profile[1]['computerRmv'], 10.68);
          },
        );
      });
    });

    group('mergeWithParsedDive', () {
      test('overrides depth/duration from parsed data', () {
        final baseMap = <String, dynamic>{
          'maxDepth': 10.0,
          'avgDepth': 5.0,
          'runtime': const Duration(seconds: 100),
          'profile': <Map<String, dynamic>>[],
        };
        final parsed = pigeon.ParsedDive(
          fingerprint: 'abc',
          dateTimeYear: 2025,
          dateTimeMonth: 12,
          dateTimeDay: 27,
          dateTimeHour: 14,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 26.8,
          avgDepthMeters: 19.4,
          durationSeconds: 1764,
          samples: [],
          tanks: [],
          gasMixes: [],
          events: [],
        );
        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          baseMap,
          parsed,
        );
        expect(result['maxDepth'], 26.8);
        expect(result['avgDepth'], 19.4);
        expect((result['runtime'] as Duration).inSeconds, 1764);
      });

      test('adds deco algorithm and GF from parsed data', () {
        final baseMap = <String, dynamic>{'profile': <Map<String, dynamic>>[]};
        final parsed = pigeon.ParsedDive(
          fingerprint: '',
          dateTimeYear: 2025,
          dateTimeMonth: 1,
          dateTimeDay: 1,
          dateTimeHour: 0,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 0,
          avgDepthMeters: 0,
          durationSeconds: 0,
          samples: [],
          tanks: [],
          gasMixes: [],
          events: [],
          decoAlgorithm: 'buhlmann',
          gfLow: 30,
          gfHigh: 70,
        );
        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          baseMap,
          parsed,
        );
        expect(result['decoAlgorithm'], 'buhlmann');
        expect(result['gradientFactorLow'], 30);
        expect(result['gradientFactorHigh'], 70);
      });

      test('does not add deco fields when absent in parsed data', () {
        final baseMap = <String, dynamic>{'profile': <Map<String, dynamic>>[]};
        final parsed = pigeon.ParsedDive(
          fingerprint: '',
          dateTimeYear: 2025,
          dateTimeMonth: 1,
          dateTimeDay: 1,
          dateTimeHour: 0,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 0,
          avgDepthMeters: 0,
          durationSeconds: 0,
          samples: [],
          tanks: [],
          gasMixes: [],
          events: [],
        );
        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          baseMap,
          parsed,
        );
        expect(result.containsKey('decoAlgorithm'), isFalse);
        expect(result.containsKey('gradientFactorLow'), isFalse);
        expect(result.containsKey('gradientFactorHigh'), isFalse);
      });

      pigeon.ParsedDive parsedWithSurfacePressure(double? bar) =>
          pigeon.ParsedDive(
            fingerprint: '',
            dateTimeYear: 2025,
            dateTimeMonth: 1,
            dateTimeDay: 1,
            dateTimeHour: 0,
            dateTimeMinute: 0,
            dateTimeSecond: 0,
            maxDepthMeters: 0,
            avgDepthMeters: 0,
            durationSeconds: 0,
            samples: [],
            tanks: [],
            gasMixes: [],
            events: [],
            surfacePressureBar: bar,
          );

      test('fills a missing surface pressure from the raw log (#4208)', () {
        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          <String, dynamic>{
            'surfacePressure': null,
            'profile': <Map<String, dynamic>>[],
          },
          parsedWithSurfacePressure(0.961),
        );
        expect(result['surfacePressure'], 0.961);
      });

      test('an implausible raw reading fills nothing', () {
        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          <String, dynamic>{
            'surfacePressure': null,
            'profile': <Map<String, dynamic>>[],
          },
          parsedWithSurfacePressure(0.0),
        );
        expect(result['surfacePressure'], isNull);
      });

      test('keeps the surface pressure the export reported', () {
        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          <String, dynamic>{
            'surfacePressure': 0.958,
            'profile': <Map<String, dynamic>>[],
          },
          parsedWithSurfacePressure(0.961),
        );
        expect(result['surfacePressure'], 0.958);
      });

      test('gives each tank the transmitter serial from the raw log '
          '(#4388)', () {
        final parsed = pigeon.ParsedDive(
          fingerprint: '',
          dateTimeYear: 2025,
          dateTimeMonth: 1,
          dateTimeDay: 1,
          dateTimeHour: 0,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 0,
          avgDepthMeters: 0,
          durationSeconds: 0,
          samples: [],
          tanks: [
            pigeon.TankInfo(
              index: 0,
              gasMixIndex: 0,
              startPressureBar: 190.1,
              transmitterSerial: 76287,
            ),
            pigeon.TankInfo(
              index: 1,
              gasMixIndex: 0,
              startPressureBar: 185.0,
              transmitterSerial: 76290,
            ),
          ],
          gasMixes: [],
          events: [],
        );

        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          <String, dynamic>{
            'tanks': [
              {'name': 'T2', 'startPressure': 190.0},
              {'name': 'T3', 'startPressure': 185.2},
            ],
            'profile': <Map<String, dynamic>>[],
          },
          parsed,
        );

        final tanks = result['tanks'] as List<Map<String, dynamic>>;
        expect(tanks.map((t) => t['transmitterSerial']), ['76287', '76290']);
        expect(tanks.map((t) => t['name']), ['T2', 'T3']);
      });

      test('a CCR dive\'s oxygen cylinder holds oxygen and its diluent '
          'cylinder the diluent breathed (#5933)', () {
        final parsed = pigeon.ParsedDive(
          fingerprint: '',
          dateTimeYear: 2025,
          dateTimeMonth: 1,
          dateTimeDay: 1,
          dateTimeHour: 0,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 0,
          avgDepthMeters: 0,
          durationSeconds: 0,
          diveMode: 'ccr',
          samples: [
            pigeon.ProfileSample(
              timeSeconds: 0,
              depthMeters: 10.0,
              gasMixIndex: 1,
            ),
          ],
          tanks: [
            pigeon.TankInfo(
              index: 0,
              gasMixIndex: -1,
              startPressureBar: 200.1,
              transmitterSerial: 111,
              usage: 2,
            ),
            pigeon.TankInfo(
              index: 1,
              gasMixIndex: -1,
              startPressureBar: 140.1,
              transmitterSerial: 222,
              usage: 1,
            ),
          ],
          gasMixes: [
            pigeon.GasMix(index: 0, o2Percent: 21.0, hePercent: 0.0),
            pigeon.GasMix(index: 1, o2Percent: 10.0, hePercent: 70.0, usage: 2),
          ],
          events: [],
        );

        // The export's first gas profile, on both rows; the open-circuit
        // gas comes first in this dive's list.
        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          <String, dynamic>{
            'diveMode': DiveMode.ccr,
            'tanks': [
              {
                'name': 'D1',
                'startPressure': 200.0,
                'gasMix': const GasMix(o2: 21, he: 0),
              },
              {
                'name': 'O2',
                'startPressure': 140.0,
                'gasMix': const GasMix(o2: 21, he: 0),
              },
            ],
            'profile': <Map<String, dynamic>>[],
          },
          parsed,
        );

        final tanks = result['tanks'] as List<Map<String, dynamic>>;
        expect(tanks[0]['gasMix'], const GasMix(o2: 10, he: 70));
        expect(tanks[0]['role'], TankRole.diluent.name);
        expect(tanks[1]['gasMix'], const GasMix(o2: 100, he: 0));
        expect(tanks[1]['role'], TankRole.oxygenSupply.name);
      });

      test('an Avelo dive\'s Hydrotank keeps its role through the merge '
          '(#4657)', () {
        final parsed = pigeon.ParsedDive(
          fingerprint: '',
          dateTimeYear: 2025,
          dateTimeMonth: 1,
          dateTimeDay: 1,
          dateTimeHour: 0,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 0,
          avgDepthMeters: 0,
          durationSeconds: 0,
          diveMode: 'open_circuit',
          samples: [],
          tanks: [
            pigeon.TankInfo(
              index: 0,
              gasMixIndex: 0,
              startPressureBar: 200.1,
              transmitterSerial: 12345,
              usage: 4,
            ),
          ],
          gasMixes: [],
          events: [],
        );

        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          <String, dynamic>{
            'tanks': [
              {'name': 'Avelo', 'startPressure': 200.0},
            ],
            'profile': <Map<String, dynamic>>[],
          },
          parsed,
        );

        final tanks = result['tanks'] as List<Map<String, dynamic>>;
        expect(tanks.single['role'], 'hydrotank');
      });

      test('maps dive mode from parsed data', () {
        final baseMap = <String, dynamic>{'profile': <Map<String, dynamic>>[]};
        final parsed = pigeon.ParsedDive(
          fingerprint: '',
          dateTimeYear: 2025,
          dateTimeMonth: 1,
          dateTimeDay: 1,
          dateTimeHour: 0,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 0,
          avgDepthMeters: 0,
          durationSeconds: 0,
          samples: [],
          tanks: [],
          gasMixes: [],
          events: [],
          diveMode: 'ccr',
        );
        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          baseMap,
          parsed,
        );
        expect(result['diveMode'], DiveMode.ccr);
      });

      test('maps scr dive mode from parsed data', () {
        final baseMap = <String, dynamic>{'profile': <Map<String, dynamic>>[]};
        final parsed = pigeon.ParsedDive(
          fingerprint: '',
          dateTimeYear: 2025,
          dateTimeMonth: 1,
          dateTimeDay: 1,
          dateTimeHour: 0,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 0,
          avgDepthMeters: 0,
          durationSeconds: 0,
          samples: [],
          tanks: [],
          gasMixes: [],
          events: [],
          diveMode: 'scr',
        );
        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          baseMap,
          parsed,
        );
        expect(result['diveMode'], DiveMode.scr);
      });

      test('maps unknown dive mode to oc', () {
        final baseMap = <String, dynamic>{'profile': <Map<String, dynamic>>[]};
        final parsed = pigeon.ParsedDive(
          fingerprint: '',
          dateTimeYear: 2025,
          dateTimeMonth: 1,
          dateTimeDay: 1,
          dateTimeHour: 0,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 0,
          avgDepthMeters: 0,
          durationSeconds: 0,
          samples: [],
          tanks: [],
          gasMixes: [],
          events: [],
          diveMode: 'gauge',
        );
        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          baseMap,
          parsed,
        );
        expect(result['diveMode'], DiveMode.oc);
      });

      test('builds profile samples with all sensor data', () {
        final baseMap = <String, dynamic>{'profile': <Map<String, dynamic>>[]};
        final parsed = pigeon.ParsedDive(
          fingerprint: '',
          dateTimeYear: 2025,
          dateTimeMonth: 1,
          dateTimeDay: 1,
          dateTimeHour: 0,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 20,
          avgDepthMeters: 10,
          durationSeconds: 600,
          samples: [
            pigeon.ProfileSample(
              timeSeconds: 10,
              depthMeters: 5.0,
              temperatureCelsius: 22.0,
              pressureBar: 200.0,
              setpoint: 1.3,
              ppo2: 1.1,
              heartRate: 80,
              cns: 5.0,
              rbt: 60,
              tts: 120,
              decoType: 0,
              decoTime: 99,
              decoDepth: 3.0,
            ),
            pigeon.ProfileSample(timeSeconds: 20, depthMeters: 10.0),
          ],
          tanks: [],
          gasMixes: [],
          events: [],
        );
        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          baseMap,
          parsed,
        );
        final profile = result['profile'] as List;
        expect(profile, hasLength(2));

        final s1 = profile[0] as Map<String, dynamic>;
        expect(s1['timestamp'], 10);
        expect(s1['depth'], 5.0);
        expect(s1['temperature'], 22.0);
        expect(s1.containsKey('pressure'), isFalse);
        final s1Pressures =
            s1['allTankPressures'] as List<Map<String, dynamic>>;
        expect(s1Pressures[0]['pressure'], 200.0);
        expect(s1Pressures[0]['tankIndex'], 0);
        expect(s1['setpoint'], 1.3);
        expect(s1['ppO2'], 1.1);
        expect(s1['heartRate'], 80);
        expect(s1['cns'], 5.0);
        // libdc reports RBT in minutes; profile points store seconds.
        expect(s1['rbt'], 60 * 60);
        expect(s1['tts'], 120);
        expect(s1['decoType'], 0);
        expect(s1.containsKey('ceiling'), isFalse);
        expect(s1['ndl'], 99);

        // Second sample has only depth -- no optional fields
        final s2 = profile[1] as Map<String, dynamic>;
        expect(s2['timestamp'], 20);
        expect(s2['depth'], 10.0);
        expect(s2.containsKey('temperature'), isFalse);
        expect(s2.containsKey('pressure'), isFalse);
        expect(s2.containsKey('allTankPressures'), isFalse);
        expect(s2.containsKey('setpoint'), isFalse);
        expect(s2.containsKey('ppO2'), isFalse);
        expect(s2.containsKey('heartRate'), isFalse);
        expect(s2.containsKey('cns'), isFalse);
        expect(s2.containsKey('rbt'), isFalse);
        expect(s2.containsKey('tts'), isFalse);
        expect(s2.containsKey('decoType'), isFalse);
        expect(s2.containsKey('ceiling'), isFalse);
        expect(s2.containsKey('ndl'), isFalse);
      });

      test('maps per-cell O2 sensor ppO2 (absent cells stay absent)', () {
        final baseMap = <String, dynamic>{'profile': <Map<String, dynamic>>[]};
        final parsed = pigeon.ParsedDive(
          fingerprint: '',
          dateTimeYear: 2025,
          dateTimeMonth: 1,
          dateTimeDay: 1,
          dateTimeHour: 0,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 40,
          avgDepthMeters: 30,
          durationSeconds: 3600,
          samples: [
            pigeon.ProfileSample(
              timeSeconds: 10,
              depthMeters: 30.0,
              ppo2: 1.2,
              o2Sensor1: 1.18,
              o2Sensor2: 1.21,
              o2Sensor3: 1.19,
            ),
            pigeon.ProfileSample(timeSeconds: 20, depthMeters: 30.0),
          ],
          tanks: [],
          gasMixes: [],
          events: [],
        );
        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          baseMap,
          parsed,
        );
        final profile = result['profile'] as List;

        final s1 = profile[0] as Map<String, dynamic>;
        expect(s1['ppO2'], 1.2);
        expect(s1['o2Sensor1'], 1.18);
        expect(s1['o2Sensor2'], 1.21);
        expect(s1['o2Sensor3'], 1.19);
        expect(s1.containsKey('o2Sensor4'), isFalse);
        expect(s1.containsKey('o2Sensor5'), isFalse);
        expect(s1.containsKey('o2Sensor6'), isFalse);

        final s2 = profile[1] as Map<String, dynamic>;
        expect(s2.containsKey('o2Sensor1'), isFalse);
      });

      test('keeps cell readings when the computer logs no aggregate ppO2', () {
        final baseMap = <String, dynamic>{'profile': <Map<String, dynamic>>[]};
        final parsed = pigeon.ParsedDive(
          fingerprint: '',
          dateTimeYear: 2025,
          dateTimeMonth: 1,
          dateTimeDay: 1,
          dateTimeHour: 0,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 40,
          avgDepthMeters: 30,
          durationSeconds: 3600,
          samples: [
            pigeon.ProfileSample(
              timeSeconds: 10,
              depthMeters: 30.0,
              o2Sensor1: 1.18,
              o2Sensor2: 1.21,
              o2Sensor3: 1.19,
            ),
          ],
          tanks: [],
          gasMixes: [],
          events: [],
        );
        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          baseMap,
          parsed,
        );
        final sample =
            (result['profile'] as List).single as Map<String, dynamic>;

        // The loop value is averaged from the cells downstream
        // (resolveRebreatherPpO2), so the cells must survive on their own.
        expect(sample.containsKey('ppO2'), isFalse);
        expect(sample['o2Sensor1'], 1.18);
        expect(sample['o2Sensor2'], 1.21);
        expect(sample['o2Sensor3'], 1.19);
      });

      test('maps deco stop samples with ceiling and no ndl', () {
        final baseMap = <String, dynamic>{'profile': <Map<String, dynamic>>[]};
        final parsed = pigeon.ParsedDive(
          fingerprint: '',
          dateTimeYear: 2025,
          dateTimeMonth: 1,
          dateTimeDay: 1,
          dateTimeHour: 0,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 30,
          avgDepthMeters: 20,
          durationSeconds: 1800,
          samples: [
            pigeon.ProfileSample(
              timeSeconds: 10,
              depthMeters: 25.0,
              decoType: 2,
              decoTime: 180,
              decoDepth: 6.0,
            ),
            pigeon.ProfileSample(
              timeSeconds: 20,
              depthMeters: 21.0,
              decoType: 3,
              decoTime: 60,
              decoDepth: 15.0,
            ),
            pigeon.ProfileSample(
              timeSeconds: 30,
              depthMeters: 5.0,
              decoType: 1,
              decoTime: 180,
              decoDepth: 5.0,
            ),
          ],
          tanks: [],
          gasMixes: [],
          events: [],
        );
        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          baseMap,
          parsed,
        );
        final profile = result['profile'] as List;
        final s1 = profile[0] as Map<String, dynamic>;
        expect(s1['decoType'], 2);
        expect(s1['ceiling'], 6.0);
        expect(s1.containsKey('ndl'), isFalse);
        // A deep stop is a stop the computer asks for, so it is a ceiling.
        final deep = profile[1] as Map<String, dynamic>;
        expect(deep['decoType'], 3);
        expect(deep['ceiling'], 15.0);
        // A safety stop is not an obligation, so it is no ceiling (#2550).
        final safety = profile[2] as Map<String, dynamic>;
        expect(safety['decoType'], 1);
        expect(safety.containsKey('ceiling'), isFalse);
        expect(safety.containsKey('ndl'), isFalse);
      });

      test('extracts water temp from samples when not in metadata', () {
        final baseMap = <String, dynamic>{'profile': <Map<String, dynamic>>[]};
        final parsed = pigeon.ParsedDive(
          fingerprint: '',
          dateTimeYear: 2025,
          dateTimeMonth: 1,
          dateTimeDay: 1,
          dateTimeHour: 0,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 10,
          avgDepthMeters: 5,
          durationSeconds: 300,
          samples: [
            pigeon.ProfileSample(
              timeSeconds: 10,
              depthMeters: 5.0,
              temperatureCelsius: 22.0,
            ),
            pigeon.ProfileSample(
              timeSeconds: 20,
              depthMeters: 8.0,
              temperatureCelsius: 20.0,
            ),
          ],
          tanks: [],
          gasMixes: [],
          events: [],
        );
        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          baseMap,
          parsed,
        );
        expect(result['waterTemp'], 20.0); // min temperature
      });

      test('does not override existing waterTemp', () {
        final baseMap = <String, dynamic>{
          'waterTemp': 25.0,
          'profile': <Map<String, dynamic>>[],
        };
        final parsed = pigeon.ParsedDive(
          fingerprint: '',
          dateTimeYear: 2025,
          dateTimeMonth: 1,
          dateTimeDay: 1,
          dateTimeHour: 0,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 10,
          avgDepthMeters: 5,
          durationSeconds: 300,
          samples: [
            pigeon.ProfileSample(
              timeSeconds: 10,
              depthMeters: 5.0,
              temperatureCelsius: 20.0,
            ),
          ],
          tanks: [],
          gasMixes: [],
          events: [],
        );
        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          baseMap,
          parsed,
        );
        expect(result['waterTemp'], 25.0); // unchanged
      });

      test('does not set waterTemp when no temperature samples exist', () {
        final baseMap = <String, dynamic>{'profile': <Map<String, dynamic>>[]};
        final parsed = pigeon.ParsedDive(
          fingerprint: '',
          dateTimeYear: 2025,
          dateTimeMonth: 1,
          dateTimeDay: 1,
          dateTimeHour: 0,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 10,
          avgDepthMeters: 5,
          durationSeconds: 300,
          samples: [pigeon.ProfileSample(timeSeconds: 10, depthMeters: 5.0)],
          tanks: [],
          gasMixes: [],
          events: [],
        );
        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          baseMap,
          parsed,
        );
        expect(result['waterTemp'], isNull);
      });

      test('builds allTankPressures from FFI samples with tank indices', () {
        final baseMap = <String, dynamic>{'profile': <Map<String, dynamic>>[]};
        final parsed = pigeon.ParsedDive(
          fingerprint: '',
          dateTimeYear: 2025,
          dateTimeMonth: 1,
          dateTimeDay: 1,
          dateTimeHour: 0,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 20,
          avgDepthMeters: 10,
          durationSeconds: 600,
          samples: [
            pigeon.ProfileSample(
              timeSeconds: 10,
              depthMeters: 5.0,
              pressureBar: 200.0,
              tankIndex: 0,
            ),
            pigeon.ProfileSample(
              timeSeconds: 10,
              depthMeters: 5.0,
              pressureBar: 190.0,
              tankIndex: 1,
            ),
            pigeon.ProfileSample(
              timeSeconds: 20,
              depthMeters: 10.0,
              pressureBar: 195.0,
              tankIndex: 0,
            ),
            pigeon.ProfileSample(
              timeSeconds: 20,
              depthMeters: 10.0,
              pressureBar: 185.0,
              tankIndex: 1,
            ),
            pigeon.ProfileSample(timeSeconds: 30, depthMeters: 12.0),
          ],
          tanks: [],
          gasMixes: [],
          events: [],
        );
        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          baseMap,
          parsed,
        );
        final profile = result['profile'] as List;
        expect(profile, hasLength(5));

        final s1 = profile[0] as Map<String, dynamic>;
        expect(s1.containsKey('pressure'), isFalse);
        final s1Pressures =
            s1['allTankPressures'] as List<Map<String, dynamic>>;
        expect(s1Pressures, hasLength(1));
        expect(s1Pressures[0]['pressure'], 200.0);
        expect(s1Pressures[0]['tankIndex'], 0);

        final s2 = profile[1] as Map<String, dynamic>;
        expect(s2.containsKey('pressure'), isFalse);
        final s2Pressures =
            s2['allTankPressures'] as List<Map<String, dynamic>>;
        expect(s2Pressures, hasLength(1));
        expect(s2Pressures[0]['pressure'], 190.0);
        expect(s2Pressures[0]['tankIndex'], 1);

        final s5 = profile[4] as Map<String, dynamic>;
        expect(s5.containsKey('allTankPressures'), isFalse);
        expect(s5.containsKey('pressure'), isFalse);
      });

      test('emits the gas switches of a deco dive', () {
        // No transmitter was on, so the metadata lists no tanks at all.
        final baseMap = <String, dynamic>{
          'tanks': const <Map<String, dynamic>>[],
          'profile': <Map<String, dynamic>>[],
        };
        final parsed = pigeon.ParsedDive(
          fingerprint: '',
          dateTimeYear: 2025,
          dateTimeMonth: 1,
          dateTimeDay: 1,
          dateTimeHour: 0,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 45,
          avgDepthMeters: 25,
          durationSeconds: 3000,
          samples: [
            pigeon.ProfileSample(
              timeSeconds: 0,
              depthMeters: 0.0,
              gasMixIndex: 0,
            ),
            pigeon.ProfileSample(
              timeSeconds: 1500,
              depthMeters: 21.0,
              gasMixIndex: 1,
            ),
            pigeon.ProfileSample(
              timeSeconds: 3000,
              depthMeters: 0.0,
              gasMixIndex: 1,
            ),
          ],
          tanks: [],
          gasMixes: [
            pigeon.GasMix(index: 0, o2Percent: 18.0, hePercent: 45.0),
            pigeon.GasMix(index: 1, o2Percent: 50.0, hePercent: 0.0),
          ],
          events: [],
        );

        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          baseMap,
          parsed,
        );

        final tanks = result['tanks'] as List<Map<String, dynamic>>;
        expect(tanks.map((t) => t['gasMix']), const [
          GasMix(o2: 18.0, he: 45.0),
          GasMix(o2: 50.0),
        ]);
        expect(result['gasSwitches'], [
          {'timestamp': 1500, 'depth': 21.0, 'tankIndex': 1},
        ]);
      });

      test('defaults tankIndex to 0 when FFI sample has null tankIndex', () {
        final baseMap = <String, dynamic>{'profile': <Map<String, dynamic>>[]};
        final parsed = pigeon.ParsedDive(
          fingerprint: '',
          dateTimeYear: 2025,
          dateTimeMonth: 1,
          dateTimeDay: 1,
          dateTimeHour: 0,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 20,
          avgDepthMeters: 10,
          durationSeconds: 600,
          samples: [
            pigeon.ProfileSample(
              timeSeconds: 10,
              depthMeters: 5.0,
              pressureBar: 200.0,
            ),
          ],
          tanks: [],
          gasMixes: [],
          events: [],
        );
        final result = ShearwaterDiveMapper.mergeWithParsedDive(
          baseMap,
          parsed,
        );
        final profile = result['profile'] as List;
        final s1 = profile[0] as Map<String, dynamic>;
        final s1Pressures =
            s1['allTankPressures'] as List<Map<String, dynamic>>;
        expect(s1Pressures[0]['tankIndex'], 0);
      });
    });
  });
}
