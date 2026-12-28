import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;

import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/models/import_warning.dart';
import 'package:submersion/features/universal_import/data/models/undecoded_dive_log.dart';
import 'package:submersion/features/universal_import/data/parsers/shearwater_cloud_parser.dart';
import 'package:submersion/features/universal_import/data/services/dive_computer_descriptor_index.dart';
import 'package:submersion/features/universal_import/data/services/macdive_dive_mapper.dart';
import 'package:submersion/features/universal_import/data/services/macdive_raw_types.dart';
import 'package:submersion/features/universal_import/data/services/shearwater_raw_decompressor.dart';

import '../../../../fixtures/sqlite_logbooks/macdive_zsamples.dart';
import 'shearwater_test_helpers.dart';

/// A dive whose profile this device cannot decode keeps the raw log and the
/// computer it came from, so another device can (issue #4165).
void main() {
  UndecodedDiveLog? logOf(Map<String, dynamic> dive) =>
      UndecodedDiveLog.from(dive[UndecodedDiveLog.mapKey]);

  Map<ImportWarningCode?, int> counts(ImportPayload payload) => {
    for (final w in payload.warnings) w.code: w.count,
  };

  group('Shearwater Cloud, with no decoder', () {
    // The decoder's channel is absent in a test, as it is in a browser.
    final raw = Uint8List.fromList(List.generate(100, (i) => i));
    ShearwaterTestDive dive(String id, {String computer = 'Teric'}) =>
        ShearwaterTestDive(
          diveId: id,
          diveDate: '2025-01-01',
          fileName: '$computer[AABB1234]#1 2025-01-01 10-00-00.swlogzp',
          dataBytes1: createCompressedLogData(raw),
        );
    Future<ImportPayload> parse(List<ShearwaterTestDive> dives) =>
        ShearwaterCloudParser().parse(createShearwaterTestDb(dives: dives));

    test('every dive keeps its unpacked log and its computer', () async {
      final payload = await parse([
        dive('p-1'),
        dive('p-2'),
        dive('p-3', computer: 'NERD 2'),
      ]);

      final logs = payload.entitiesOf(ImportEntityType.dives).map(logOf);
      expect(logs.map((l) => l?.bytes), everyElement(raw));
      expect(logs.map((l) => l?.computer).toSet(), {
        const DiveComputerModel(
          vendor: 'Shearwater',
          product: 'Teric',
          model: 8,
        ),
        const DiveComputerModel(
          vendor: 'Shearwater',
          product: 'Nerd 2',
          model: 7,
        ),
      });
      expect(counts(payload), {
        ImportWarningCode.profileUndecodableOnPlatform: 3,
      });
    });

    test('a dive with no log keeps nothing and is not reported', () async {
      final payload = await parse([
        const ShearwaterTestDive(diveId: 'no-log', diveDate: '2025-01-02'),
      ]);

      final dives = payload.entitiesOf(ImportEntityType.dives);
      expect(logOf(dives.single), isNull);
      expect(payload.warnings, isEmpty);
    });

    group('a log that ends early', () {
      final whole = Uint8List.fromList(
        List.generate(3000, (i) => (i * 7 + i ~/ 11) % 251),
      );
      ShearwaterTestDive packed(Uint8List blob) => ShearwaterTestDive(
        diveId: 'cut',
        diveDate: '2025-01-01',
        fileName: 'Teric[AABB1234]#1 2025-01-01 10-00-00.swlogzp',
        dataBytes1: blob,
      );

      test('is not kept, and is reported as unreadable', () async {
        // Decoding what is left would give the dive a profile that stops
        // partway, and its depth and runtime with it.
        final blob = createCompressedLogData(whole);
        final payload = await parse([
          packed(Uint8List.sublistView(blob, 0, blob.length ~/ 2)),
        ]);

        final dives = payload.entitiesOf(ImportEntityType.dives);
        expect(logOf(dives.single), isNull);
        expect(counts(payload), {ImportWarningCode.profileUnreadable: 1});
      });

      test('is told apart from a whole one by the size in front', () async {
        final payload = await parse([
          packed(createCompressedLogDataWithZeroedCrc(whole)),
        ]);

        final dives = payload.entitiesOf(ImportEntityType.dives);
        expect(logOf(dives.single)?.bytes, whole);
      });

      test('is not one whose own trailer agrees', () async {
        final blob = createCompressedLogData(whole)..fillRange(1, 3, 0xff);
        final payload = await parse([packed(blob)]);

        final dives = payload.entitiesOf(ImportEntityType.dives);
        expect(logOf(dives.single)?.bytes, whole);
      });
    });

    test('a log from an unknown computer is reported as unreadable', () async {
      final payload = await parse([
        dive('known'),
        dive('unknown', computer: 'Perdix 9'),
      ]);

      final dives = payload.entitiesOf(ImportEntityType.dives);
      expect(dives, hasLength(2));
      expect(dives.map((d) => logOf(d) != null), [true, false]);
      expect(counts(payload), {
        ImportWarningCode.profileUndecodableOnPlatform: 1,
        ImportWarningCode.profileUnreadable: 1,
      });
    });
  });

  group('MacDive', () {
    final download = Uint8List.fromList(List.generate(64, (i) => i));

    Future<ImportPayload> map(
      MacDiveRawDive dive, {
      MacDiveDescriptorFetchFn? descriptors,
      MacDiveRawParseFn? parse,
    }) => MacDiveDiveMapper.toPayload(
      _logbook(dive),
      fetchDescriptors:
          descriptors ?? () async => throw MissingPluginException('browser'),
      parseRaw: parse ?? (v, p, m, d) async => fail('nothing can parse here'),
    );
    UndecodedDiveLog? only(ImportPayload payload) =>
        logOf(payload.entitiesOf(ImportEntityType.dives).single);

    test('a dive with only a raw download keeps it', () async {
      final payload = await map(
        MacDiveRawDive(
          pk: 1,
          uuid: 'd',
          computer: 'Suunto EON Steel Black',
          rawDataBlob: download,
        ),
      );

      expect(only(payload)?.bytes, download);
      expect(only(payload)?.computer.vendor, 'Suunto');
      expect(only(payload)?.computer.product, 'EON Steel Black');
      expect(counts(payload), {
        ImportWarningCode.profileUndecodableOnPlatform: 1,
      });
    });

    test('a Shearwater download is kept as libdivecomputer reads it', () async {
      // MacDive stores Shearwater's stream still compressed. Re-parse dives
      // hands the kept bytes straight to the decoder.
      final payload = await map(
        MacDiveRawDive(
          pk: 1,
          uuid: 'd',
          computer: 'Shearwater Teric',
          rawDataBlob: _compressedShearwaterLog,
        ),
      );

      expect(
        only(payload)?.bytes,
        ShearwaterRawDecompressor.decompress(_compressedShearwaterLog),
      );
    });

    test("a dive read from MacDive's own samples keeps the raw log "
        'too', () async {
      // The samples carry no gas switches; the raw log does.
      final payload = await map(
        MacDiveRawDive(
          pk: 1,
          uuid: 'd',
          computer: 'Suunto EON Steel',
          rawDataBlob: download,
          samplesBlob: encodeZSamples([
            (0.0, 0.0, 200.0, 99, 0.21, 24.0, 0),
            (60.0, 12.0, 190.0, 99, 0.4, 23.0, 1),
          ]),
        ),
      );

      final dive = payload.entitiesOf(ImportEntityType.dives).single;
      expect(dive['profile'], isNotEmpty);
      expect(logOf(dive)?.bytes, download);
      expect(counts(payload), {ImportWarningCode.macdiveLogKept: 1});
    });

    test('a dive with samples and a log nothing can decode is complete as '
        'it is', () async {
      final payload = await map(
        MacDiveRawDive(
          pk: 1,
          uuid: 'd',
          computer: 'No Computer',
          rawDataBlob: download,
          samplesBlob: encodeZSamples([
            (0.0, 0.0, 200.0, 99, 0.21, 24.0, 0),
            (60.0, 12.0, 190.0, 99, 0.4, 23.0, 1),
          ]),
        ),
      );

      final dive = payload.entitiesOf(ImportEntityType.dives).single;
      expect(dive['profile'], isNotEmpty);
      expect(logOf(dive), isNull);
      expect(payload.warnings, isEmpty);
    });

    test('a dive whose samples are damaged still keeps its download', () async {
      final payload = await map(
        MacDiveRawDive(
          pk: 1,
          uuid: 'd',
          computer: 'Suunto EON Steel',
          rawDataBlob: download,
          samplesBlob: Uint8List.fromList([1, 2, 3]),
        ),
      );

      expect(only(payload)?.bytes, download);
      expect(counts(payload), {
        // The XML export can rescue this one too, so it keeps that hint.
        ImportWarningCode.macdiveProfileUndecodable: 1,
      });
    });

    test('a dive with an unknown computer is not decodable anywhere', () async {
      final payload = await map(
        MacDiveRawDive(
          pk: 1,
          uuid: 'd',
          computer: 'No Computer',
          rawDataBlob: download,
        ),
      );

      expect(only(payload), isNull);
      expect(counts(payload), {ImportWarningCode.macdiveProfileUndecodable: 1});
    });

    test('a device that decodes the dive keeps no raw log', () async {
      final payload = await map(
        MacDiveRawDive(
          pk: 1,
          uuid: 'd',
          computer: 'Suunto EON Steel',
          rawDataBlob: download,
        ),
        descriptors: () async => [
          pigeon.DeviceDescriptor(
            vendor: 'Suunto',
            product: 'EON Steel',
            model: 0,
            transports: const [],
          ),
        ],
        parse: (v, p, m, d) async => pigeon.ParsedDive(
          fingerprint: 'fp',
          dateTimeYear: 2026,
          dateTimeMonth: 1,
          dateTimeDay: 15,
          dateTimeHour: 10,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 25,
          avgDepthMeters: 14,
          durationSeconds: 120,
          samples: [
            pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0),
            pigeon.ProfileSample(timeSeconds: 60, depthMeters: 25),
            pigeon.ProfileSample(timeSeconds: 120, depthMeters: 5),
          ],
          tanks: const [],
          gasMixes: const [],
          events: const [],
        ),
      );

      final dive = payload.entitiesOf(ImportEntityType.dives).single;
      expect(dive['profile'], isNotEmpty);
      expect(logOf(dive), isNull);
    });
  });
}

MacDiveRawLogbook _logbook(MacDiveRawDive dive) => MacDiveRawLogbook(
  dives: [dive],
  sitesByPk: const {},
  buddiesByPk: const {},
  tagsByPk: const {},
  gearByPk: const {},
  tanksByPk: const {},
  gasesByPk: const {},
  tankAndGases: const [],
  crittersByPk: const {},
  certifications: const [],
  serviceRecords: const [],
  events: const [],
  diveToBuddyPks: const {},
  diveToTagPks: const {},
  diveToGearPks: const {},
  diveToCritterPks: const {},
  unitsPreference: 'Metric',
);

/// A Shearwater log as MacDive stores it, byte-identical to the fixture in
/// shearwater_raw_decompressor_test.dart.
final _compressedShearwaterLog = _hex(
  '8801e021780c040d010bc0e061e80c043d078387a03010f4'
  '520a0ca70360bdc02660351401c076a0b8183ac404f502e0'
  '20e9d80e079f05c1c1dff02438352501c0f280b8383acc04'
  'f702e020e9c80e03ba05c0c1d14026583301f600a420da70'
  '3609ec01406021e81c0c3d018087a0f070f406021eed4143'
  'c00000000000',
);

Uint8List _hex(String s) => Uint8List.fromList([
  for (var i = 0; i < s.length; i += 2)
    int.parse(s.substring(i, i + 2), radix: 16),
]);
