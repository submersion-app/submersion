import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/immich/immich_api_client.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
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
  });

  final List<Map<String, Object?>> timeline;
  final List<Map<String, Object?>> albums;
  final Map<String, List<Map<String, Object?>>> albumAssets;

  final searches = <({DateTime after, DateTime before})>[];
  final albumReads = <String>[];

  late final client = MockClient((request) async {
    final path = request.url.path;
    if (request.method == 'POST' && path == '/api/search/metadata') {
      final body = jsonDecode(request.body) as Map<String, Object?>;
      // Albums no longer list their assets; the search reads them by id.
      if (body['albumIds'] case [final String id]) {
        albumReads.add(id);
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
    if (path == '/api/users/me') {
      return _json({'id': 'me', 'name': 'Eric', 'email': 'e@example.com'});
    }
    if (path == '/api/albums') {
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

Map<String, Object?> _asset(
  String id,
  String localDateTime, {
  String type = 'IMAGE',
  String duration = '0:00:00.00000',
  Map<String, Object?> exif = const {},
}) => {
  'id': id,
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

  test('reads the albums others shared, not the user\'s own, and counts an '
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
        'own': [_asset('mine', '2026-07-01T10:20:00.000Z')],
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

    expect(server.albumReads, ['buddy']);
    expect(summary.examined, 2);
    expect(summary.attached, 2);
    final ids = (await mediaRepository.getMediaForDive(
      dive.id,
    )).map((m) => m.remoteAssetId).toSet();
    expect(ids, {'mine', 'fromBuddy'});
  });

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
}
