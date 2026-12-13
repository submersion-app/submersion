import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/immich/immich_api_client.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/connector_scan_state.dart';
import 'package:submersion/features/media/data/services/immich_scan_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart'
    as domain;
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

import '../../../../helpers/test_database.dart';

/// An in-memory Immich server. Every search returns the whole timeline,
/// as if the server ignored the range.
class _FakeImmich {
  _FakeImmich({
    this.timeline = const [],
    this.albums = const [],
    this.albumAssets = const {},
    this.albumsStatus,
  });

  final List<Map<String, Object?>> timeline;

  /// The status the album list answers with in place of the list (403: a
  /// key without `album.read`).
  final int? albumsStatus;
  final List<Map<String, Object?>> albums;
  final Map<String, List<Map<String, Object?>>> albumAssets;

  final searches = <({DateTime after, DateTime before})>[];
  final albumReads = <String>[];
  final albumRanges = <({DateTime after, DateTime before})>[];

  late final client = MockClient((request) async {
    final path = request.url.path;
    if (request.method == 'POST' && path == '/api/search/metadata') {
      final body = jsonDecode(request.body) as Map<String, Object?>;
      // Albums no longer list their assets; the search reads them by id.
      if (body['albumIds'] case [final String id]) {
        albumReads.add(id);
        albumRanges.add((
          after: DateTime.parse(body['takenAfter']! as String),
          before: DateTime.parse(body['takenBefore']! as String),
        ));
        // An album deleted or unshared since the list was read: Immich
        // answers 400 ("Not found or no album.read access").
        final assets = albumAssets[id];
        if (assets == null) return http.Response('', 400);
        return _json({
          'assets': {'items': assets, 'nextPage': null},
        });
      }
      searches.add((
        after: DateTime.parse(body['takenAfter']! as String),
        before: DateTime.parse(body['takenBefore']! as String),
      ));
      return _json({
        'assets': {'items': timeline, 'nextPage': null},
      });
    }
    if (request.method == 'GET' && path.startsWith('/api/assets/')) {
      final id = path.substring('/api/assets/'.length);
      final asset = [
        ...timeline,
        for (final list in albumAssets.values) ...list,
      ].where((a) => a['id'] == id).firstOrNull;
      // Immich answers 400 for an asset it does not have.
      return asset == null ? http.Response('', 400) : _json(asset);
    }
    if (path == '/api/users/me') {
      return _json({'id': 'me', 'name': 'Eric', 'email': 'e@example.com'});
    }
    if (path == '/api/albums') {
      if (albumsStatus case final status?) return http.Response('', status);
      // With `shared` every shared album (the user's own shared ones
      // included), as Immich lists them.
      expect(request.url.queryParameters['shared'], 'true');
      return _json([
        for (final album in albums)
          if (album['shared'] == true) album,
      ]);
    }
    return http.Response('', 404);
  });

  static http.Response _json(Object body) => http.Response(
    jsonEncode(body),
    200,
    headers: {'content-type': 'application/json'},
  );
}

/// Records the range a poll asks for, and holds no dives.
class _RangeRecordingDives extends Fake implements DiveRepository {
  DateTime? end;

  @override
  Future<List<Dive>> getDivesInRange(
    DateTime start,
    DateTime end, {
    String? diverId,
  }) async {
    this.end = end;
    return const [];
  }
}

Map<String, Object?> _asset(
  String id,
  String localDateTime, {
  String type = 'IMAGE',
  String duration = '0:00:00.00000',
  Map<String, Object?> exif = const {},
  String? owner,
}) => {
  'id': id,
  'ownerId': ?owner,
  'type': type,
  'originalFileName': '$id.jpg',
  'localDateTime': localDateTime,
  'duration': duration,
  'exifInfo': exif,
};

void main() {
  late MediaRepository mediaRepository;
  late DiveRepository diveRepository;
  late List<String> enqueued;

  final account = ConnectedAccount(
    id: 'immich1',
    kind: AccountKind.immich,
    label: 'photos.example.com',
    accountIdentifier: 'https://photos.example.com',
    createdAt: DateTime.utc(2026, 12, 1),
    updatedAt: DateTime.utc(2026, 12, 1),
  );

  setUp(() async {
    await setUpTestDatabase();
    mediaRepository = MediaRepository();
    diveRepository = DiveRepository();
    enqueued = [];
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  ImmichScanService service(_FakeImmich server) => ImmichScanService(
    clientFor: (_) async => ImmichApiClient(
      'https://photos.example.com',
      'test-key',
      client: server.client,
    ),
    mediaRepository: mediaRepository,
    diveRepository: diveRepository,
    enqueueUpload: enqueued.add,
    now: () => DateTime.utc(2026, 12, 11, 12),
  );

  Future<Dive> createDive({required DateTime entry, required DateTime exit}) =>
      diveRepository.createDive(
        Dive(id: '', dateTime: entry, entryTime: entry, exitTime: exit),
      );

  test('a confident match becomes a connector row with the asset details '
      'and an upload', () async {
    final dive = await createDive(
      entry: DateTime.utc(2026, 7, 1, 10),
      exit: DateTime.utc(2026, 7, 1, 11),
    );
    final server = _FakeImmich(
      timeline: [
        _asset(
          'a1',
          '2026-07-01T10:30:00.000Z',
          exif: {
            'exifImageWidth': 4000,
            'exifImageHeight': 3000,
            'latitude': 4.5,
            'longitude': 55.5,
          },
        ),
        _asset(
          'v1',
          '2026-07-01T10:40:00.000Z',
          type: 'VIDEO',
          duration: '0:00:42.000000',
        ),
      ],
    );

    final summary = await service(
      server,
    ).scanDives(account: account, dives: [dive]);

    expect(summary.attached, 2);
    final media = await mediaRepository.getMediaForDive(dive.id);
    final photo = media.singleWhere((m) => m.remoteAssetId == 'a1');
    expect(photo.sourceType, MediaSourceType.serviceConnector);
    expect(photo.connectorAccountId, 'immich1');
    expect(photo.originalFilename, 'a1.jpg');
    expect(photo.width, 4000);
    expect(photo.height, 3000);
    expect(photo.latitude, 4.5);
    expect(photo.longitude, 55.5);
    expect(
      photo.takenAt.millisecondsSinceEpoch,
      DateTime.utc(2026, 7, 1, 10, 30).millisecondsSinceEpoch,
    );
    final video = media.singleWhere((m) => m.remoteAssetId == 'v1');
    expect(video.mediaType, domain.MediaType.video);
    expect(video.durationSeconds, 42);
    expect(enqueued.toSet(), {photo.id, video.id});
  });

  test('dives on consecutive days are one search once widened', () async {
    final day1 = await createDive(
      entry: DateTime.utc(2026, 7, 1, 10),
      exit: DateTime.utc(2026, 7, 1, 11),
    );
    final day2 = await createDive(
      entry: DateTime.utc(2026, 7, 2, 10),
      exit: DateTime.utc(2026, 7, 2, 11),
    );
    // A week later: too far to share a search.
    final later = await createDive(
      entry: DateTime.utc(2026, 7, 9, 10),
      exit: DateTime.utc(2026, 7, 9, 11),
    );
    final server = _FakeImmich();

    await service(
      server,
    ).scanDives(account: account, dives: [day1, day2, later]);

    expect(server.searches, [
      (
        after: DateTime.utc(2026, 6, 30, 19, 30),
        before: DateTime.utc(2026, 7, 3, 2),
      ),
      (
        after: DateTime.utc(2026, 7, 8, 19, 30),
        before: DateTime.utc(2026, 7, 10, 2),
      ),
    ]);
  });

  test('widens the search by 14 h each side and filters on the wall-clock '
      'capture time', () async {
    final dive = await createDive(
      entry: DateTime.utc(2026, 7, 1, 10),
      exit: DateTime.utc(2026, 7, 1, 11),
    );
    // The window is [09:30, 12:00]. The server answers with assets of the
    // widened range; only the one whose wall clock is in the window counts.
    final server = _FakeImmich(
      timeline: [
        _asset('inWindow', '2026-07-01T10:30:00.000Z'),
        _asset('sameDayLater', '2026-07-01T18:00:00.000Z'),
        _asset('dayBefore', '2026-06-30T22:00:00.000Z'),
      ],
    );

    final summary = await service(
      server,
    ).scanDives(account: account, dives: [dive]);

    expect(server.searches.single.after, DateTime.utc(2026, 6, 30, 19, 30));
    expect(server.searches.single.before, DateTime.utc(2026, 7, 2, 2));
    expect(summary.examined, 1);
    expect(summary.attached, 1);
    expect(
      (await mediaRepository.getMediaForDive(dive.id)).single.remoteAssetId,
      'inWindow',
    );
  });

  test('reads every shared album, the user\'s own included, and counts an '
      'asset in both once', () async {
    final dive = await createDive(
      entry: DateTime.utc(2026, 7, 1, 10),
      exit: DateTime.utc(2026, 7, 1, 11),
    );
    final server = _FakeImmich(
      timeline: [_asset('mine', '2026-07-01T10:20:00.000Z')],
      albums: [
        {'id': 'own', 'albumName': 'Trip', 'ownerId': 'me', 'shared': true},
        {
          'id': 'buddy',
          'albumName': 'Buddy',
          'ownerId': 'friend',
          'shared': true,
        },
      ],
      albumAssets: {
        // A buddy's photo added to the user's own shared album is not on
        // the user's timeline: only the album read finds it.
        'own': [
          _asset('mine', '2026-07-01T10:20:00.000Z'),
          _asset('addedByBuddy', '2026-07-01T10:30:00.000Z'),
        ],
        'buddy': [
          _asset('fromBuddy', '2026-07-01T10:45:00.000Z'),
          _asset('mine', '2026-07-01T10:20:00.000Z'),
          _asset('buddyOtherDay', '2026-07-05T10:45:00.000Z'),
        ],
      },
    );

    final summary = await service(
      server,
    ).scanDives(account: account, dives: [dive]);

    expect(server.albumReads, ['own', 'buddy']);
    expect(summary.examined, 3);
    expect(summary.attached, 3);
    final ids = (await mediaRepository.getMediaForDive(
      dive.id,
    )).map((m) => m.remoteAssetId).toSet();
    expect(ids, {'mine', 'addedByBuddy', 'fromBuddy'});
  });

  test(
    'album reads are bounded by the scanned dives, widened by 14 h',
    () async {
      final first = await createDive(
        entry: DateTime.utc(2026, 7, 1, 10),
        exit: DateTime.utc(2026, 7, 1, 11),
      );
      final last = await createDive(
        entry: DateTime.utc(2026, 7, 9, 10),
        exit: DateTime.utc(2026, 7, 9, 11),
      );
      final server = _FakeImmich(
        albums: [
          {'id': 'buddy', 'ownerId': 'friend', 'shared': true},
        ],
        albumAssets: {'buddy': []},
      );

      await service(server).scanDives(account: account, dives: [first, last]);

      final range = server.albumRanges.single;
      expect(
        range.after.isBefore(DateTime.utc(2026, 7, 1, 10)) &&
            range.after.isAfter(DateTime.utc(2026, 6, 30, 18)),
        isTrue,
      );
      expect(
        range.before.isAfter(DateTime.utc(2026, 7, 9, 11)) &&
            range.before.isBefore(DateTime.utc(2026, 7, 10, 3)),
        isTrue,
      );
    },
  );

  test('without a client the scan fails and writes nothing', () async {
    final dive = await createDive(
      entry: DateTime.utc(2026, 7, 1, 10),
      exit: DateTime.utc(2026, 7, 1, 11),
    );
    final scan = ImmichScanService(
      clientFor: (_) async => null,
      mediaRepository: mediaRepository,
      diveRepository: diveRepository,
      enqueueUpload: enqueued.add,
    );

    await expectLater(
      scan.scanDives(account: account, dives: [dive]),
      throwsA(isA<ImmichNotSignedInException>()),
    );
    expect(await mediaRepository.getMediaForDive(dive.id), isEmpty);
  });

  test('prepareForDive builds the rows and writes nothing', () async {
    final dive = await createDive(
      entry: DateTime.utc(2026, 7, 1, 10),
      exit: DateTime.utc(2026, 7, 1, 11),
    );
    final server = _FakeImmich(
      timeline: [_asset('a1', '2026-07-01T10:30:00.000Z')],
    );

    final rows = await service(
      server,
    ).prepareForDive(account: account, dive: dive);

    expect(rows.single.item.remoteAssetId, 'a1');
    expect(rows.single.item.connectorAccountId, 'immich1');
    expect(await mediaRepository.getMediaForDive(dive.id), isEmpty);
    expect(enqueued, isEmpty);
  });

  test('prepareForDives puts a photo on the dive it was taken on, not on '
      'the one before whose window still runs', () async {
    // A 45 minute surface interval: the first dive's window runs an hour
    // past its exit, well into the second dive.
    final first = await createDive(
      entry: DateTime.utc(2026, 7, 1, 10),
      exit: DateTime.utc(2026, 7, 1, 11),
    );
    final second = await createDive(
      entry: DateTime.utc(2026, 7, 1, 11, 45),
      exit: DateTime.utc(2026, 7, 1, 12, 45),
    );
    final server = _FakeImmich(
      timeline: [
        _asset('during-second', '2026-07-01T11:50:00.000Z'),
        _asset('during-first', '2026-07-01T10:30:00.000Z'),
        // On the surface: in both windows and in neither dive.
        _asset('between', '2026-07-01T11:30:00.000Z'),
      ],
    );

    final rows = await service(server).prepareForDives(
      account: account,
      // A dive listed twice is still one dive.
      dives: [first, second, first],
    );

    expect(
      {for (final r in rows) r.item.remoteAssetId: r.item.diveId},
      {'during-second': second.id, 'during-first': first.id},
    );
    expect(server.searches, hasLength(1));
  });

  test('prepareForDives places a photo on a dive read without its profile, '
      'as a trip lists its dives', () async {
    final dive = await createDive(
      entry: DateTime.utc(2026, 7, 1, 10),
      exit: DateTime.utc(2026, 7, 1, 11),
    );
    await ProfileSeriesRepository().insertSeries(
      diveId: dive.id,
      samples: [
        for (final (ts, depth) in const [(0, 0.0), (1800, 18.0), (3600, 0.0)])
          ProfileSample(timestamp: ts, depth: depth),
      ],
    );
    expect(dive.profile, isEmpty);
    final server = _FakeImmich(
      timeline: [_asset('a1', '2026-07-01T10:30:00.000Z')],
    );

    final rows = await service(
      server,
    ).prepareForDives(account: account, dives: [dive]);

    expect(rows.single.enrichment?.depthMeters, 18.0);
  });

  test('poll reads the dives up to now on the wall clock', () async {
    SharedPreferences.setMockInitialValues({});
    final dives = _RangeRecordingDives();
    final scan = ImmichScanService(
      clientFor: (_) async => ImmichApiClient(
        'https://photos.example.com',
        'test-key',
        client: _FakeImmich().client,
      ),
      mediaRepository: mediaRepository,
      diveRepository: dives,
      enqueueUpload: enqueued.add,
      // 15:00 on this device, in whatever zone it runs.
      now: () => DateTime(2026, 12, 11, 15),
    );

    await scan.poll(
      account: account,
      state: ImmichConnectorState(
        prefs: await SharedPreferences.getInstance(),
        accountId: account.id,
      ),
    );

    // Dive times are wall clock stored as UTC: a true instant would end
    // the range hours early east of UTC, before the day's dives.
    expect(dives.end, DateTime.utc(2026, 12, 11, 15));
  });

  test(
    'prepareForDive finds an asset a scan of every dive suggested',
    () async {
      final dive = await createDive(
        entry: DateTime.utc(2026, 7, 1, 10),
        exit: DateTime.utc(2026, 7, 1, 11),
      );
      await mediaRepository.createPendingSuggestion(
        domain.PendingPhotoSuggestion(
          id: '',
          diveId: dive.id,
          platformAssetId: 'a1',
          takenAt: DateTime.utc(2026, 7, 1, 10, 30),
          createdAt: DateTime.utc(2026, 7, 2),
          connectorAccountId: account.id,
          remoteAssetId: 'a1',
        ),
      );
      final server = _FakeImmich(
        timeline: [_asset('a1', '2026-07-01T10:30:00.000Z')],
      );

      final rows = await service(
        server,
      ).prepareForDive(account: account, dive: dive);

      expect(rows.single.item.remoteAssetId, 'a1');
    },
  );

  test('without partners the timeline gives only the user\'s own assets, '
      'and shared albums still count whoever added to them', () async {
    final dive = await createDive(
      entry: DateTime.utc(2026, 7, 1, 10),
      exit: DateTime.utc(2026, 7, 1, 11),
    );
    final server = _FakeImmich(
      timeline: [
        _asset('mine', '2026-07-01T10:20:00.000Z', owner: 'me'),
        _asset('partner', '2026-07-01T10:30:00.000Z', owner: 'buddy'),
        // An older server that names no owner: kept.
        _asset('unowned', '2026-07-01T10:35:00.000Z'),
      ],
      albums: [
        {'id': 'trip', 'ownerId': 'buddy', 'shared': true},
      ],
      albumAssets: {
        'trip': [_asset('inAlbum', '2026-07-01T10:40:00.000Z', owner: 'buddy')],
      },
    );

    final without = await service(
      server,
    ).prepareForDive(account: account, dive: dive, includePartners: false);
    final withPartners = await service(
      server,
    ).prepareForDive(account: account, dive: dive);

    expect(without.map((r) => r.item.remoteAssetId).toSet(), {
      'mine',
      'unowned',
      'inAlbum',
    });
    expect(withPartners.map((r) => r.item.remoteAssetId).toSet(), {
      'mine',
      'partner',
      'unowned',
      'inAlbum',
    });
  });

  test('chosen albums replace the timeline and the shared albums', () async {
    final dive = await createDive(
      entry: DateTime.utc(2026, 7, 1, 10),
      exit: DateTime.utc(2026, 7, 1, 11),
    );
    final server = _FakeImmich(
      timeline: [_asset('mine', '2026-07-01T10:20:00.000Z')],
      albums: [
        {'id': 'shared', 'ownerId': 'friend', 'shared': true},
      ],
      albumAssets: {
        'shared': [_asset('fromShared', '2026-07-01T10:25:00.000Z')],
        'chosen': [_asset('fromChosen', '2026-07-01T10:40:00.000Z')],
      },
    );

    final rows = await service(
      server,
    ).prepareForDive(account: account, dive: dive, albumIds: ['chosen']);

    expect(server.searches, isEmpty);
    expect(server.albumReads, ['chosen']);
    expect(rows.map((r) => r.item.remoteAssetId), ['fromChosen']);
  });

  group('prepareSuggestion', () {
    domain.PendingPhotoSuggestion suggestionFor(String diveId, String asset) =>
        domain.PendingPhotoSuggestion(
          id: 's1',
          diveId: diveId,
          platformAssetId: asset,
          takenAt: DateTime.utc(2026, 7, 1, 10, 30),
          createdAt: DateTime.utc(2026, 7, 2),
          connectorAccountId: account.id,
          remoteAssetId: asset,
        );

    test('builds the row with what Immich has for the asset', () async {
      final dive = await createDive(
        entry: DateTime.utc(2026, 7, 1, 10),
        exit: DateTime.utc(2026, 7, 1, 11),
      );
      final server = _FakeImmich(
        timeline: [
          _asset(
            'v1',
            '2026-07-01T10:30:00.000Z',
            type: 'VIDEO',
            duration: '0:01:05.00000',
          ),
        ],
      );

      final row = await service(server).prepareSuggestion(
        account: account,
        suggestion: suggestionFor(dive.id, 'v1'),
      );

      // A suggestion keeps none of this: it came from the server.
      expect(row!.item.mediaType, domain.MediaType.video);
      expect(row.item.durationSeconds, 65);
      expect(row.item.originalFilename, 'v1.jpg');
      expect(row.item.diveId, dive.id);
      // Held, not written.
      expect(await mediaRepository.getMediaForDive(dive.id), isEmpty);
    });

    test('is null for an asset the server no longer has', () async {
      final dive = await createDive(
        entry: DateTime.utc(2026, 7, 1, 10),
        exit: DateTime.utc(2026, 7, 1, 11),
      );

      final row = await service(_FakeImmich()).prepareSuggestion(
        account: account,
        suggestion: suggestionFor(dive.id, 'gone'),
      );

      expect(row, isNull);
    });
  });

  test(
    'poll scans the dives of the last 90 days and stamps the time',
    () async {
      SharedPreferences.setMockInitialValues({});
      final state = ImmichConnectorState(
        prefs: await SharedPreferences.getInstance(),
        accountId: account.id,
      );
      // The service's clock reads 2026-12-11.
      final recent = await createDive(
        entry: DateTime.utc(2026, 11, 1, 10),
        exit: DateTime.utc(2026, 11, 1, 11),
      );
      await createDive(
        entry: DateTime.utc(2026, 3, 1, 10),
        exit: DateTime.utc(2026, 3, 1, 11),
      );
      final server = _FakeImmich(
        timeline: [
          _asset('recent', '2026-11-01T10:30:00.000Z', owner: 'me'),
          _asset('old', '2026-03-01T10:30:00.000Z', owner: 'me'),
          _asset('partner', '2026-11-01T10:40:00.000Z', owner: 'buddy'),
        ],
      );
      // The diver's choice to leave partners out holds for the poll too.
      await state.setIncludePartners(false);

      final summary = await service(
        server,
      ).poll(account: account, state: state);

      expect(summary.attached, 1);
      expect(
        (await mediaRepository.getMediaForDive(recent.id)).single.remoteAssetId,
        'recent',
      );
      expect(await state.lastPollAt(), DateTime.utc(2026, 12, 11, 12));
    },
  );

  test('two scans of one account at once attach an asset once', () async {
    final dive = await createDive(
      entry: DateTime.utc(2026, 7, 1, 10),
      exit: DateTime.utc(2026, 7, 1, 11),
    );
    final scan = service(
      _FakeImmich(timeline: [_asset('a1', '2026-07-01T10:30:00.000Z')]),
    );

    final summaries = await Future.wait([
      scan.scanDives(account: account, dives: [dive]),
      scan.scanDives(account: account, dives: [dive]),
    ]);

    expect(summaries.map((s) => s.attached), [1, 0]);
    expect(summaries.last.skippedExisting, 1);
    expect(await mediaRepository.getMediaForDive(dive.id), hasLength(1));
    expect(enqueued, hasLength(1));
  });

  test('a shared album that fails to load is skipped, not the scan', () async {
    final dive = await createDive(
      entry: DateTime.utc(2026, 7, 1, 10),
      exit: DateTime.utc(2026, 7, 1, 11),
    );
    final server = _FakeImmich(
      albums: [
        {'id': 'gone', 'ownerId': 'friend', 'shared': true},
        {'id': 'buddy', 'ownerId': 'friend', 'shared': true},
      ],
      albumAssets: {
        'buddy': [_asset('fromBuddy', '2026-07-01T10:45:00.000Z')],
      },
    );

    final summary = await service(
      server,
    ).scanDives(account: account, dives: [dive]);

    expect(server.albumReads, ['gone', 'buddy']);
    expect(summary.attached, 1);
    expect(
      (await mediaRepository.getMediaForDive(dive.id)).single.remoteAssetId,
      'fromBuddy',
    );
  });

  test('a refused album list still lets the timeline match', () async {
    // A key without album.read: the scan keeps what the timeline found
    // rather than failing as if the key were refused.
    final dive = await createDive(
      entry: DateTime.utc(2026, 7, 1, 10),
      exit: DateTime.utc(2026, 7, 1, 11),
    );
    final server = _FakeImmich(
      timeline: [_asset('mine', '2026-07-01T10:30:00.000Z')],
      albumsStatus: 403,
    );

    final summary = await service(
      server,
    ).scanDives(account: account, dives: [dive]);

    expect(summary.attached, 1);
    expect(server.albumReads, isEmpty);
  });

  test('inSpans finds a time in any of many sorted spans', () {
    final spans = [
      for (var day = 1; day <= 30; day++)
        (
          start: DateTime.utc(2026, 7, day, 9),
          end: DateTime.utc(2026, 7, day, 12),
        ),
    ];
    bool at(int day, int hour) =>
        ImmichScanService.inSpans(DateTime.utc(2026, 7, day, hour), spans);

    expect(at(1, 9), isTrue);
    expect(at(15, 10), isTrue);
    expect(at(30, 12), isTrue);
    expect(at(15, 13), isFalse);
    expect(at(1, 8), isFalse);
    expect(at(30, 13), isFalse);
    expect(ImmichScanService.inSpans(DateTime.utc(2026), const []), isFalse);
  });
}
