import 'package:archive/archive.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/utils/geo_math.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/nav_track/data/repositories/nav_track_repository.dart';
import 'package:submersion/features/nav_track/data/services/nav_track_import_service.dart';
import 'package:submersion/features/nav_track/data/services/parsers/parsed_nav_track.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_bundle.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track.dart';
import 'package:submersion/features/nav_track/domain/nav_track_georef.dart';

import '../../../../helpers/test_database.dart';
import 'parsers/seacraft_enc_fixtures.dart';

const int _t0 = 1700000000;

/// A minute of swimming east at 5 m, one record a second, starting 30 m
/// north and 20 m east of the console's origin; record 30 carries a marker.
Uint8List _dat() => encDat([
  for (var i = 0; i < 60; i++)
    EncRecordSpec(
      utcSeconds: _t0 + i,
      north: 30,
      east: 20.0 + i,
      depth: i == 0 ? 0 : 5,
      distance: i.toDouble(),
      speed10: 600,
      aux: i == 30 ? -1 : 400,
    ),
]);

const _origin = GeoPoint(10, 20);

void main() {
  late AppDatabase db;
  late NavTrackRepository routeRepo;
  late NavTrackImportService service;

  setUp(() async {
    db = await setUpTestDatabase();
    SyncClock.instance.configure(nodeId: 'node-test', now: () => 1000);
    routeRepo = NavTrackRepository();
    service = NavTrackImportService(
      routeRepository: routeRepo,
      diveRepository: DiveRepository(),
      deviceOffsetMinutesAt: (_) => 60,
    );
  });

  tearDown(() async {
    SyncClock.instance.reset();
    await tearDownTestDatabase();
  });

  Future<void> seedDive(String id, int wallClockSeconds) => db
      .into(db.dives)
      .insert(
        DivesCompanion.insert(
          id: id,
          diveDateTime: wallClockSeconds * 1000,
          exitTime: Value((wallClockSeconds + 3600) * 1000),
          createdAt: 1,
          updatedAt: 1,
        ),
      );

  group('navTrackSourceKey', () {
    test('gives every name of one console recording the same key', () {
      for (final name in [
        '013.DAT',
        '013.dat',
        '013.zip',
        '013.DAT.csv',
        'Route_SEACRAFT 12345678 013.DAT.csv',
      ]) {
        expect(navTrackSourceKey(name), 'enc:013', reason: name);
      }
    });

    test('keeps any other name as it is', () {
      expect(navTrackSourceKey('track.csv'), 'track.csv');
      expect(navTrackSourceKey('1013.DAT'), '1013.DAT');
    });
  });

  group('navTrackFileKey', () {
    test('keys the console files by the route they hold, under any name', () {
      final bundle = SeacraftEncBundle(
        routeNumber: '013',
        dat: _dat(),
        utcOffsetMinutes: 60,
      ).encode();
      expect(
        navTrackFileKey(sourceFile: bundle, sourceRef: 'reef-trip.zip'),
        'enc:013',
      );
    });

    test('keys any other file by its name', () {
      final csv = Uint8List.fromList('Date,Time\n'.codeUnits);
      expect(
        navTrackFileKey(sourceFile: csv, sourceRef: 'Route 013.DAT.csv'),
        'enc:013',
      );
      expect(
        navTrackFileKey(sourceFile: csv, sourceRef: 'track.csv'),
        'track.csv',
      );
    });
  });

  group('a .dat file', () {
    test('takes the time zone a stored dive implies', () async {
      // The dive's wall clock runs two hours ahead of the console's UTC.
      await seedDive('d1', _t0 + 7200 + 10);

      final preview = await service.prepare(_dat(), fileName: '013.DAT');

      expect(preview.parsed.points.first.timestamp, _t0 + 7200);
      expect(preview.candidateDives.map((d) => d.id), ['d1']);
      final bundle = readSeacraftEncBundle(preview.sourceFile);
      expect(bundle.utcOffsetMinutes, 120);
      expect(bundle.routeNumber, '013');
      expect(bundle.dat, _dat());
    });

    test('falls back to the device zone without a dive', () async {
      final preview = await service.prepare(_dat(), fileName: '013.DAT');

      expect(preview.parsed.points.first.timestamp, _t0 + 3600);
      expect(readSeacraftEncBundle(preview.sourceFile).utcOffsetMinutes, 60);
    });

    test('keeps the console markers and rebases on the start', () async {
      final preview = await service.prepare(_dat(), fileName: '013.DAT');

      expect(preview.parsed.markers.single.index, 30);
      expect(preview.parsed.points.first.north, 0);
      expect(preview.parsed.points.first.east, 0);
    });

    test('rejects a file that is not whole records', () async {
      await expectLater(
        service.prepare(Uint8List(37), fileName: '013.DAT'),
        throwsA(isA<NavTrackParseException>()),
      );
    });

    // Other apps write `.dat` files too, and the console's records carry no
    // signature: only the console's name tells its recording from theirs.
    for (final name in ['track.dat', 'export.DAT', '13.DAT']) {
      test('rejects $name, which is not a console recording', () async {
        await expectLater(
          service.readFile(_dat(), fileName: name),
          throwsA(
            isA<NavTrackParseException>().having(
              (e) => e.reason,
              'reason',
              NavTrackParseReason.unsupportedFormat,
            ),
          ),
        );
      });
    }
  });

  group('a bundle', () {
    Uint8List bundle({int? offset, bool withLoc = true, bool plan = true}) {
      final start = offsetToGeoPoint(_origin, east: 20, north: 30);
      return SeacraftEncBundle(
        routeNumber: '013',
        dat: _dat(),
        loc: withLoc
            ? encLoc([
                (
                  utcSeconds: _t0 + 10,
                  lat: offsetToGeoPoint(start, east: 10, north: 0).latitude,
                  lon: offsetToGeoPoint(start, east: 10, north: 0).longitude,
                ),
              ])
            : null,
        settings: Uint8List.fromList(
          encSettings(
            planLat: plan ? _origin.latitude : null,
            planLon: plan ? _origin.longitude : null,
          ).codeUnits,
        ),
        utcOffsetMinutes: offset,
      ).encode();
    }

    test('keeps the files of a bundle with its manifest byte for byte and '
        'drops the rest of the ZIP', () async {
      final archive = ZipDecoder().decodeBytes(bundle(offset: 180))
        ..add(ArchiveFile.bytes('photo.jpg', Uint8List(4000)));
      final bytes = ZipEncoder().encodeBytes(archive);

      final preview = await service.prepare(bytes, fileName: '013.zip');

      final stored = readSeacraftEncBundle(preview.sourceFile);
      expect(stored.dat, _dat());
      expect(stored.utcOffsetMinutes, 180);
      final names = [
        for (final f in ZipDecoder().decodeBytes(preview.sourceFile)) f.name,
      ];
      expect(names, isNot(contains('photo.jpg')));
      expect(preview.parsed.points.first.timestamp, _t0 + 3 * 3600);
    });

    test('keeps the name a bundle was picked under and keys it by its '
        'route (#5920)', () async {
      final renamed = await service.prepare(
        bundle(offset: 180),
        fileName: 'reef-trip.zip',
      );
      final named = await service.prepare(
        bundle(offset: 180),
        fileName: 'Route 013.zip',
      );

      expect(renamed.sourceRef, 'reef-trip.zip');
      expect(
        navTrackFileKey(
          sourceFile: renamed.sourceFile,
          sourceRef: renamed.sourceRef,
        ),
        'enc:013',
      );
      expect(named.sourceRef, 'Route 013.zip');
    });

    test('names a bundle after its route when its name names another '
        'one', () async {
      // Kept as `014.zip`, route 013 would key as route 014.
      final misnamed = await service.prepare(
        bundle(offset: 180),
        fileName: '014.zip',
      );

      expect(misnamed.sourceRef, '013.zip');
    });

    Future<String> storeAs(String sourceRef) async {
      final picked = await service.prepare(
        bundle(offset: 60),
        fileName: '013.zip',
      );
      return service.commit(
        parsed: picked.parsed,
        sourceRef: sourceRef,
        diverId: null,
        sourceFile: picked.sourceFile,
      );
    }

    test('finds a stored route kept under a name without its route '
        'number', () async {
      final id = await storeAs('reef-trip.zip');

      final download = await service.prepare(_dat(), fileName: '013.DAT');

      expect(download.duplicateOfRouteId, id);
      expect(download.duplicateIsSameRecording, isTrue);
    });

    test('matches a bundle picked under a name without its route number to '
        'the route it holds', () async {
      final id = await storeAs('013.DAT');

      final picked = await service.prepare(
        bundle(offset: 60),
        fileName: 'reef-trip.zip',
      );

      expect(picked.duplicateOfRouteId, id);
    });

    test('lists a route kept under a name without its route number by the '
        'route it holds', () async {
      await storeAs('reef-trip.zip');

      final counts = await service.storedEncPointCounts();

      expect(counts.keys, ['enc:013']);
    });

    test('stores the anchor from the console GPS and the settings', () async {
      final preview = await service.prepare(
        bundle(offset: 0),
        fileName: '013.zip',
      );
      final id = await service.commit(
        parsed: preview.parsed,
        sourceRef: preview.sourceRef,
        diverId: null,
        sourceFile: preview.sourceFile,
      );

      final route = (await routeRepo.getById(id))!;
      final start = offsetToGeoPoint(_origin, east: 20, north: 30);
      expect(
        distanceMeters(
          GeoPoint(route.anchorLatitude!, route.anchorLongitude!),
          start,
        ),
        lessThan(1),
      );
      expect(route.sourceMetadata!['MODE'], 'M-P');
      expect((await routeRepo.getMarkers(route)).single.rawValue, -1);
    });

    test('anchors on the plan origin without GPS', () async {
      final preview = await service.prepare(
        bundle(offset: 0, withLoc: false),
        fileName: '013.zip',
      );
      expect(
        distanceMeters(
          preview.parsed.anchor!,
          offsetToGeoPoint(_origin, east: 20, north: 30),
        ),
        lessThan(1),
      );
    });

    test('has no anchor of its own without GPS or a plan', () async {
      final preview = await service.prepare(
        bundle(offset: 0, withLoc: false, plan: false),
        fileName: '013.zip',
      );
      expect(preview.parsed.anchor, isNull);
    });

    test('is offered as an update of the same recording from a CSV '
        'name', () async {
      final first = await service.prepare(_dat(), fileName: '013.DAT');
      await service.commit(
        parsed: first.parsed,
        sourceRef: 'Route_SEACRAFT 12345678 013.DAT.csv',
        diverId: null,
        sourceFile: first.sourceFile,
      );

      final again = await service.prepare(_dat(), fileName: '013.DAT');

      expect(again.duplicateOfRouteId, isNotNull);
      expect(again.duplicateIsSameRecording, isTrue);
    });

    /// Stores the recording as the official CSV would have it, with its
    /// clock [offsetMinutes] off the console's UTC, and returns its id.
    Future<String> storeCsvRoute(int offsetMinutes) async {
      final csv = await service.prepare(
        bundle(offset: offsetMinutes),
        fileName: '013.zip',
      );
      return service.commit(
        parsed: csv.parsed,
        sourceRef: 'Route_SEACRAFT 12345678 013.DAT.csv',
        diverId: null,
        sourceFile: csv.sourceFile,
      );
    }

    test('is offered as an update of a CSV whose clock runs a time zone '
        'off', () async {
      // The CSV carries the phone's summer time (+2 h); the download takes
      // the device zone (+1 h), so the two never overlap in time.
      final csvId = await storeCsvRoute(180);

      final download = await service.prepare(_dat(), fileName: '013.DAT');

      expect(download.parsed.points.first.timestamp, _t0 + 3600);
      expect(download.duplicateOfRouteId, csvId);
      expect(download.duplicateIsSameRecording, isTrue);
    });

    test('is no update of a recording shifted by other than a time '
        'zone', () async {
      // Two hours and seven minutes apart: no zone explains that.
      final csvId = await storeCsvRoute(60 + 127);

      final download = await service.prepare(_dat(), fileName: '013.DAT');

      expect(download.duplicateOfRouteId, csvId);
      expect(download.duplicateIsSameRecording, isFalse);
    });

    /// Stores [records] as a route of the same number whose clock runs two
    /// hours ahead of the download, and returns its id.
    Future<String> storeShifted(List<EncRecordSpec> records) async {
      final stored = await service.prepare(
        SeacraftEncBundle(
          routeNumber: '013',
          dat: encDat(records),
          utcOffsetMinutes: 180,
        ).encode(),
        fileName: '013.zip',
      );
      return service.commit(
        parsed: stored.parsed,
        sourceRef: 'Route_SEACRAFT 12345678 013.DAT.csv',
        diverId: null,
        sourceFile: stored.sourceFile,
      );
    }

    EncRecordSpec record(int i, {double depth = 5}) => EncRecordSpec(
      utcSeconds: _t0 + i,
      north: 30,
      east: 20.0 + i,
      depth: i == 0 ? 0 : depth,
      distance: i.toDouble(),
      speed10: 600,
      aux: 400,
    );

    test('is an update of a CSV that stopped early, a time zone '
        'off', () async {
      // The official CSV can end minutes before the console's file does.
      final csvId = await storeShifted([
        for (var i = 0; i < 40; i++) record(i),
      ]);

      final download = await service.prepare(_dat(), fileName: '013.DAT');

      expect(download.duplicateOfRouteId, csvId);
      expect(download.duplicateIsSameRecording, isTrue);
    });

    test('is no update of another dive a time zone off', () async {
      // Two hours apart, but at 12 m instead of 5 m: a reused route number,
      // not the same recording on another clock.
      final otherId = await storeShifted([
        for (var i = 0; i < 60; i++) record(i, depth: 12),
      ]);

      final download = await service.prepare(_dat(), fileName: '013.DAT');

      expect(download.duplicateOfRouteId, otherId);
      expect(download.duplicateIsSameRecording, isFalse);
    });
  });

  group('updating from a file', () {
    Future<String> insertRoute({
      GeoPoint? anchor,
      String sourceRef = '013.DAT',
    }) async {
      final preview = await service.prepare(_dat(), fileName: '013.DAT');
      return routeRepo.insertImportedRoute(
        points: preview.parsed.points,
        source: NavTrackSource.seacraftEnc,
        sourceRef: sourceRef,
        anchorLatitude: anchor?.latitude,
        anchorLongitude: anchor?.longitude,
      );
    }

    const consoleAnchor = ParsedNavTrack(
      points: [],
      anchor: GeoPoint(1, 2),
      sourceMetadata: {'MODE': 'D-P'},
    );

    Future<void> update(String id) async {
      final read = await service.readFile(_dat(), fileName: '013.DAT');
      await service.updateFromFile(
        routeId: id,
        parsed: ParsedNavTrack(
          points: read.parsed.points,
          anchor: consoleAnchor.anchor,
          sourceMetadata: consoleAnchor.sourceMetadata,
        ),
        sourceFile: read.sourceFile,
      );
    }

    test('gives a route without an anchor the console anchor', () async {
      final id = await insertRoute();
      await update(id);
      final route = (await routeRepo.getById(id))!;
      expect(route.anchorLatitude, 1);
      expect(route.anchorLongitude, 2);
      expect(route.sourceMetadata!['MODE'], 'D-P');
    });

    test('never moves an anchor the route already has', () async {
      final id = await insertRoute(anchor: const GeoPoint(5, 6));
      await update(id);
      final route = (await routeRepo.getById(id))!;
      expect(route.anchorLatitude, 5);
      expect(route.anchorLongitude, 6);
    });

    test('takes the name of the file it was updated from (#5920)', () async {
      final id = await insertRoute(sourceRef: 'Route 2026.11.03 013.DAT.csv');
      final read = await service.readFile(
        SeacraftEncBundle(
          routeNumber: '013',
          dat: _dat(),
          utcOffsetMinutes: 60,
        ).encode(),
        fileName: '013.zip',
      );
      await service.updateFromFile(
        routeId: id,
        parsed: read.parsed,
        sourceFile: read.sourceFile,
        sourceRef: read.sourceRef,
      );
      final route = (await routeRepo.getById(id))!;
      expect(route.sourceRef, '013.zip');
      expect(navTrackSourceKey(route.sourceRef!), 'enc:013');
    });

    test('takes the name a bundle was picked under, without its route '
        'number (#5920)', () async {
      final id = await insertRoute(sourceRef: 'Route 2026.11.03 013.DAT.csv');
      final read = await service.readFile(
        SeacraftEncBundle(
          routeNumber: '013',
          dat: _dat(),
          utcOffsetMinutes: 60,
        ).encode(),
        fileName: 'reef-trip.zip',
      );
      await service.updateFromFile(
        routeId: id,
        parsed: read.parsed,
        sourceFile: read.sourceFile,
        sourceRef: read.sourceRef,
      );
      final route = (await routeRepo.getById(id))!;
      expect(route.sourceRef, 'reef-trip.zip');
    });

    test('keeps its name when the update names no file', () async {
      final id = await insertRoute(sourceRef: 'Route 2026.11.03 013.DAT.csv');
      await update(id);
      final route = (await routeRepo.getById(id))!;
      expect(route.sourceRef, 'Route 2026.11.03 013.DAT.csv');
    });
  });
}
