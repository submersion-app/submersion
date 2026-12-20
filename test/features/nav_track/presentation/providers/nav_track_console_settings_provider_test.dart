import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/features/nav_track/data/repositories/nav_track_repository.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_bundle.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_console_settings_provider.dart';

import '../../../../helpers/test_database.dart';
import '../../../../helpers/nav_track_fixtures.dart';
import '../../data/services/parsers/seacraft_enc_fixtures.dart';

const _settingsText =
    '@@@1790000000 - MODE:M-P\nSEL 1\nPLAN:\n@Reef_Tour\n#1\n\$47 8 0\n50 20 0 Buoy\n##END\n';

/// The console's settings read back from a route's stored bundle (#5921,
/// design spec 2026-12-19-seacraft-enc-plan-and-source-names-design.md, D3).
void main() {
  late NavTrackRepository repo;

  setUp(() async {
    await setUpTestDatabase();
    SyncClock.instance.configure(nodeId: 'node-test', now: () => 1000);
    repo = NavTrackRepository();
  });

  tearDown(() async {
    SyncClock.instance.reset();
    await tearDownTestDatabase();
  });

  Future<NavTrack> store({
    NavTrackSource source = NavTrackSource.seacraftEnc,
    Uint8List? file,
  }) async {
    final id = await repo.insertImportedRoute(
      points: kTestNavTrackPoints,
      source: source,
      sourceRef: '013.zip',
      sourceFile: file,
    );
    return (await repo.getById(id))!;
  }

  Uint8List bundle({
    bool withSettings = true,
    String settingsText = _settingsText,
    int? offset = 60,
  }) => SeacraftEncBundle(
    routeNumber: '013',
    dat: encDat(const []),
    settings: withSettings
        ? Uint8List.fromList(latin1.encode(settingsText))
        : null,
    utcOffsetMinutes: offset,
  ).encode();

  test('reads the settings and plan from the stored bundle', () async {
    final route = await store(file: bundle());
    final settings = (await loadNavTrackConsoleSettings(repo, route))!;
    expect(settings.values['MODE'], 'M-P');
    expect(settings.plan!.name, 'Reef_Tour');
    expect(settings.plan!.waypoints.single.name, 'Buoy');
    expect(settings.selectedWaypoint, 1);
  });

  test('is null for a bundle without a .T file', () async {
    final route = await store(file: bundle(withSettings: false));
    expect(await loadNavTrackConsoleSettings(repo, route), isNull);
  });

  test('is null for a route kept as a CSV', () async {
    final route = await store(
      file: Uint8List.fromList(utf8.encode('Date,Time\n')),
    );
    expect(await loadNavTrackConsoleSettings(repo, route), isNull);
  });

  test('is null for a route without a file', () async {
    final route = await store();
    expect(await loadNavTrackConsoleSettings(repo, route), isNull);
  });

  test('is null instead of failing for a damaged bundle', () async {
    final damaged = bundle();
    final route = await store(
      file: Uint8List.fromList([...damaged.take(40), 0, 0, 0]),
    );
    expect(await loadNavTrackConsoleSettings(repo, route), isNull);
  });

  test('puts the plan upload time on the route\'s clock', () async {
    final route = await store(file: bundle());
    final settings = (await loadNavTrackConsoleSettings(repo, route))!;
    // The bundle's offset is +60 min: 1790000000 is 14:13:20 UTC.
    expect(
      settings.planLoadedAt,
      DateTime.fromMillisecondsSinceEpoch(
        1790000000 * 1000,
        isUtc: true,
      ).add(const Duration(minutes: 60)),
    );
  });

  test('keeps a .T without an upload time as it was read', () async {
    final route = await store(
      file: bundle(settingsText: 'MODE:D-P\nSEL 0\nPLAN:\n'),
    );
    final settings = (await loadNavTrackConsoleSettings(repo, route))!;
    expect(settings.planLoadedAt, isNull);
    expect(settings.values['MODE'], 'D-P');
  });

  test('puts the upload time on the device\'s zone without a stored '
      'offset', () async {
    final route = await store(file: bundle(offset: null));
    final settings = (await loadNavTrackConsoleSettings(repo, route))!;
    final utc = DateTime.fromMillisecondsSinceEpoch(
      1790000000 * 1000,
      isUtc: true,
    );
    expect(settings.planLoadedAt, utc.add(utc.toLocal().timeZoneOffset));
  });
}
