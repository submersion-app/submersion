import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/data/repositories/connected_accounts_repository.dart';
import 'package:submersion/core/database/database.dart'
    show AppDatabase, MediaCompanion;
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/immich/immich_api_client.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/connector_relink_finder.dart';
import 'package:submersion/features/media/data/services/connector_scan_core.dart';
import 'package:submersion/features/media/data/services/immich_scan_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart'
    as domain;
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

import '../../../../helpers/test_database.dart';

/// A server whose timeline is [assets], with no albums. [others] are the
/// assets it holds besides, which no search of the timeline finds, and
/// [asked] gets the id of each one asked for by itself. [failing] is the
/// status it answers those with, and with [lost] it is gone once the
/// timeline is read.
http.Client _server(
  List<Map<String, Object?>> assets, {
  Set<String> others = const {},
  List<String>? asked,
  int? failing,
  bool lost = false,
}) => MockClient((request) async {
  const one = '/api/assets/';
  if (request.url.path.startsWith(one)) {
    final id = request.url.path.substring(one.length);
    asked?.add(id);
    if (failing != null) return http.Response('', failing);
    return others.contains(id)
        ? http.Response(
            jsonEncode(
              _asset(id, '2026-07-01T10:30:00.000Z', name: 'IMG_1.JPG'),
            ),
            200,
            headers: {'content-type': 'application/json'},
          )
        : http.Response('', 400);
  }
  if (lost && request.url.path == '/api/albums') {
    return http.Response('', 503);
  }
  final body = switch (request.url.path) {
    '/api/search/metadata' => {
      'assets': {'items': assets, 'nextPage': null},
    },
    '/api/albums' => const <Object>[],
    _ => null,
  };
  return body == null
      ? http.Response('', 404)
      : http.Response(
          jsonEncode(body),
          200,
          headers: {'content-type': 'application/json'},
        );
});

Map<String, Object?> _asset(
  String id,
  String localDateTime, {
  required String name,
  String type = 'IMAGE',
  Map<String, Object?> exif = const {},
}) => {
  'id': id,
  'type': type,
  'originalFileName': name,
  'localDateTime': localDateTime,
  'exifInfo': exif,
};

/// Photos the diver attached from the gallery or from files are not added a
/// second time by an Immich scan (issue #6293).
void main() {
  late AppDatabase db;
  late MediaRepository media;
  late DiveRepository dives;

  final account = ConnectedAccount(
    id: 'immich1',
    kind: AccountKind.immich,
    label: 'photos.example.com',
    accountIdentifier: 'https://photos.example.com',
    createdAt: DateTime.utc(2026, 12, 1),
    updatedAt: DateTime.utc(2026, 12, 1),
  );

  setUp(() async {
    db = await setUpTestDatabase();
    media = MediaRepository();
    dives = DiveRepository();
  });

  tearDown(tearDownTestDatabase);

  ImmichScanService service(
    List<Map<String, Object?>> assets, {
    Set<String> others = const {},
    List<String>? asked,
    int? failing,
    bool lost = false,
    Map<String, String> galleryNames = const {},
    List<String>? lookedUp,
  }) => ImmichScanService(
    clientFor: (_) async => ImmichApiClient(
      'https://photos.example.com',
      'test-key',
      client: _server(
        assets,
        others: others,
        asked: asked,
        failing: failing,
        lost: lost,
      ),
    ),
    relinkFinder: ConnectorRelinkFinder(
      galleryNameOf: (item) async {
        lookedUp?.add(item.id);
        return galleryNames[item.platformAssetId];
      },
    ),
    mediaRepository: media,
    diveRepository: dives,
    enqueueUpload: (_) {},
    now: () => DateTime.utc(2026, 12, 11, 12),
    albumRetryDelay: Duration.zero,
  );

  Future<Dive> dive({int hour = 10}) => dives.createDive(
    Dive(
      id: '',
      dateTime: DateTime.utc(2026, 7, 1, hour),
      entryTime: DateTime.utc(2026, 7, 1, hour),
      exitTime: DateTime.utc(2026, 7, 1, hour, 50),
    ),
  );

  /// A gallery photo on [diveId], unless told otherwise.
  Future<domain.MediaItem> attach(
    String diveId, {
    String? name = 'IMG_1.JPG',
    DateTime? takenAt,
    MediaSourceType source = MediaSourceType.platformGallery,
    domain.MediaType type = domain.MediaType.photo,
    int? width,
    int? height,
    String? remoteAssetId,
    String accountId = 'immich1',
  }) => media.createMedia(
    domain.MediaItem(
      id: '',
      diveId: diveId,
      mediaType: type,
      sourceType: source,
      platformAssetId: source == MediaSourceType.platformGallery
          ? 'gallery-$name-$takenAt'
          : null,
      localPath: source == MediaSourceType.localFile ? '/dives/$name' : null,
      connectorAccountId: remoteAssetId == null ? null : accountId,
      remoteAssetId: remoteAssetId,
      originalFilename: name,
      takenAt: takenAt ?? DateTime.utc(2026, 7, 1, 10, 30),
      width: width,
      height: height,
      createdAt: DateTime.utc(2026, 7, 2),
      updatedAt: DateTime.utc(2026, 7, 2),
    ),
  );

  Future<ConnectorScanSummary> scan(
    List<Dive> scanned,
    List<Map<String, Object?>> assets,
  ) => service(assets).scanDives(account: account, dives: scanned);

  for (final source in [
    MediaSourceType.platformGallery,
    MediaSourceType.localFile,
    MediaSourceType.mediaStore,
  ]) {
    test('a photo attached as ${source.name} is offered for a relink, not '
        'added again', () async {
      final d = await dive();
      final row = await attach(d.id, source: source);

      final summary = await scan(
        [d],
        [_asset('a1', '2026-07-01T10:30:00.400Z', name: 'img_1.jpg')],
      );

      expect(summary.attached, 0);
      expect(await media.getMediaForDive(d.id), hasLength(1));
      final relink = summary.relinks.single;
      expect(relink.item.id, row.id);
      expect(relink.asset.id, 'a1');
      expect(relink.diveId, d.id);
      expect(relink.certain, isTrue);
    });
  }

  group('left for the diver to check', () {
    final cases =
        <(String, {String? name, String time, Map<String, Object?> exif})>[
          (
            'the same name at another time',
            name: 'IMG_1.JPG',
            time: '2026-07-01T10:35:00.000Z',
            exif: const {},
          ),
          (
            'the same name in another size',
            name: 'IMG_1.JPG',
            time: '2026-07-01T10:30:00.000Z',
            exif: const {'exifImageWidth': 1000, 'exifImageHeight': 750},
          ),
        ];
    for (final (title, :name, :time, :exif) in cases) {
      test(title, () async {
        final d = await dive();
        await attach(d.id, width: 4000, height: 3000);

        final summary = await scan(
          [d],
          [_asset('a1', time, name: name!, exif: exif)],
        );

        expect(summary.attached, 0);
        expect(summary.relinks.single.certain, isFalse);
        expect(summary.relinks.single.several, isFalse);
      });
    }

    test('a photo that kept no name, by its time', () async {
      final d = await dive();
      await attach(d.id, name: null);

      final summary = await scan(
        [d],
        [_asset('a1', '2026-07-01T10:30:00.000Z', name: 'IMG_1.JPG')],
      );

      expect(summary.attached, 0);
      expect(summary.relinks.single.certain, isFalse);
    });

    test('one photo with two copies on the server', () async {
      final d = await dive();
      await attach(d.id);

      final summary = await scan(
        [d],
        [
          _asset('a1', '2026-07-01T10:30:00.000Z', name: 'IMG_1.JPG'),
          _asset('a2', '2026-07-01T10:30:00.000Z', name: 'IMG_1.JPG'),
        ],
      );

      expect(summary.attached, 0);
      expect({for (final r in summary.relinks) r.asset.id}, {'a1', 'a2'});
      expect(summary.relinks.any((r) => r.certain), isFalse);
      expect(summary.relinks.every((r) => r.several), isTrue);
    });

    test('two photos and one copy on the server', () async {
      final d = await dive();
      final first = await attach(d.id);
      final second = await attach(d.id, source: MediaSourceType.localFile);

      final summary = await scan(
        [d],
        [_asset('a1', '2026-07-01T10:30:00.000Z', name: 'IMG_1.JPG')],
      );

      expect(
        {for (final r in summary.relinks) r.item.id},
        {first.id, second.id},
      );
      expect(summary.relinks.any((r) => r.certain), isFalse);
    });
  });

  group('attached as before', () {
    test('another photo of the same second', () async {
      final d = await dive();
      await attach(d.id);

      final summary = await scan(
        [d],
        [_asset('a2', '2026-07-01T10:30:00.000Z', name: 'IMG_2.JPG')],
      );

      expect(summary.attached, 1);
      expect(summary.relinks, isEmpty);
    });

    test('a video beside a photo of its name', () async {
      final d = await dive();
      await attach(d.id);

      final summary = await scan(
        [d],
        [
          _asset(
            'v1',
            '2026-07-01T10:30:00.000Z',
            name: 'IMG_1.JPG',
            type: 'VIDEO',
          ),
        ],
      );

      expect(summary.attached, 1);
      expect(summary.relinks, isEmpty);
    });

    test('a photo that is on another dive only', () async {
      final d = await dive();
      final other = await dive(hour: 14);
      await attach(other.id);

      final summary = await scan(
        [d, other],
        [_asset('a1', '2026-07-01T10:30:00.000Z', name: 'IMG_1.JPG')],
      );

      expect(summary.attached, 1);
      expect(summary.relinks, isEmpty);
    });
  });

  for (final (title, stamps) in [
    ('original', const MediaCompanion(remoteUploadedAt: Value(1782900000000))),
    (
      'compressed copy',
      const MediaCompanion(remoteCompressedUploadedAt: Value(1782900000000)),
    ),
  ]) {
    // A relink would back up a thumbnail under a new hash, and the store's
    // clean-up would then take the copy no row names any more.
    test('a photo whose $title is in the media store without a thumbnail '
        'counts as linked', () async {
      final d = await dive();
      await attach(d.id);
      await db.update(db.media).write(stamps);

      final summary = await scan(
        [d],
        [_asset('a1', '2026-07-01T10:30:00.000Z', name: 'IMG_1.JPG')],
      );

      expect(summary.attached, 0);
      expect(summary.relinks, isEmpty);
      expect(summary.skippedExisting, 1);
    });
  }

  // Cameras start their numbers again: only a sure copy may be dropped
  // without a word.
  for (final (title, time, exif) in [
    ('at another time', '2026-07-01T10:35:00.000Z', const <String, Object?>{}),
    (
      'in another size',
      '2026-07-01T10:30:00.000Z',
      const <String, Object?>{'exifImageWidth': 1000, 'exifImageHeight': 750},
    ),
  ]) {
    test('one of the same name $title is added beside a photo in the media '
        'store without a thumbnail', () async {
      final d = await dive();
      await attach(d.id, width: 4000, height: 3000);
      await db
          .update(db.media)
          .write(const MediaCompanion(remoteUploadedAt: Value(1782900000000)));

      final summary = await scan(
        [d],
        [_asset('a1', time, name: 'IMG_1.JPG', exif: exif)],
      );

      expect(summary.attached, 1);
      expect(summary.relinks, isEmpty);
      expect(summary.skippedExisting, 0);
    });
  }

  group('a photo a server holds here', () {
    final copy = [_asset('a1', '2026-07-01T10:30:00.000Z', name: 'IMG_1.JPG')];

    Future<(ConnectorScanSummary, List<String>)> scanBeside({
      String accountId = 'immich1',
      Set<String> others = const {},
      int? failing,
      bool lost = false,
      List<Map<String, Object?>> more = const [],
    }) async {
      final d = await dive();
      await attach(
        d.id,
        source: MediaSourceType.serviceConnector,
        remoteAssetId: 'partner1',
        accountId: accountId,
      );
      final asked = <String>[];
      final summary = await service(
        [...copy, ...more],
        others: others,
        asked: asked,
        failing: failing,
        lost: lost,
      ).scanDives(account: account, dives: [d]);
      return (summary, asked);
    }

    void expectLinked(ConnectorScanSummary summary) {
      expect(summary.attached, 0);
      expect(summary.skippedExisting, greaterThan(0));
      expect(summary.relinks, isEmpty);
    }

    test('makes another copy count as linked', () async {
      final (summary, asked) = await scanBeside(others: {'partner1'});
      expectLinked(summary);
      expect(asked, ['partner1']);
    });

    test('is not asked for when the scan has just seen it', () async {
      final (summary, asked) = await scanBeside(
        more: [
          _asset('partner1', '2026-07-01T10:30:00.000Z', name: 'IMG_1.JPG'),
        ],
      );
      expectLinked(summary);
      expect(asked, isEmpty);
    });

    // As after the library was uploaded anew.
    test('is offered the copy when the server no longer has it', () async {
      final (summary, _) = await scanBeside();
      expect(summary.attached, 0);
      expect(summary.skippedExisting, 0);
      expect(summary.relinks.single.item.remoteAssetId, 'partner1');
      expect(summary.relinks.single.asset.id, 'a1');
      expect(summary.relinks.single.certain, isTrue);
    });

    test('counts as there when the server does not answer', () async {
      final (summary, _) = await scanBeside(failing: 500);
      expectLinked(summary);
    });

    test('is not asked for from a server the scan has lost', () async {
      final (summary, asked) = await scanBeside(lost: true);
      expect(summary.stoppedBy, isNotNull);
      expectLinked(summary);
      expect(asked, isEmpty);
    });

    test('is offered the copy when its account was removed', () async {
      final (summary, asked) = await scanBeside(accountId: 'old');
      expect(summary.attached, 0);
      expect(summary.relinks.single.certain, isTrue);
      // This server cannot say anything about another one's asset.
      expect(asked, isEmpty);
    });

    test('stays with another account of the library', () async {
      await ConnectedAccountsRepository().create(
        kind: AccountKind.immich,
        label: 'other.example.com',
        id: 'other',
      );
      final (summary, asked) = await scanBeside(accountId: 'other');
      expectLinked(summary);
      expect(asked, isEmpty);
    });

    test('asks once for a photo with two copies, and stops asking a server '
        'that fails', () async {
      final d = await dive();
      for (final (id, name) in [('x1', 'IMG_1.JPG'), ('x2', 'IMG_2.JPG')]) {
        await attach(
          d.id,
          name: name,
          source: MediaSourceType.serviceConnector,
          remoteAssetId: id,
        );
      }
      final copies = [
        for (final (id, name) in [
          ('a1', 'IMG_1.JPG'),
          ('a2', 'IMG_1.JPG'),
          ('a3', 'IMG_2.JPG'),
        ])
          _asset(id, '2026-07-01T10:30:00.000Z', name: name),
      ];

      final asked = <String>[];
      await service(
        copies,
        asked: asked,
      ).scanDives(account: account, dives: [d]);
      expect(asked, ['x1', 'x2']);

      asked.clear();
      await service(
        copies,
        asked: asked,
        failing: 500,
      ).scanDives(account: account, dives: [d]);
      expect(asked, ['x1']);
    });
  });

  // An Apple photo is stored without its name.
  group('a gallery photo without a name, looked up in the library', () {
    late List<String> lookedUp;
    setUp(() => lookedUp = []);

    Future<ConnectorScanSummary> scanNamed(
      String? name, {
      DateTime? takenAt,
      int? width,
      int? height,
    }) async {
      final d = await dive();
      final row = await attach(
        d.id,
        name: '',
        takenAt: takenAt,
        width: width,
        height: height,
      );
      return service(
        [
          _asset(
            'a1',
            '2026-07-01T10:30:00.000Z',
            name: 'IMG_1.JPG',
            exif: const {'exifImageWidth': 4000, 'exifImageHeight': 3000},
          ),
        ],
        galleryNames: {row.platformAssetId!: ?name},
        lookedUp: lookedUp,
      ).scanDives(account: account, dives: [d]);
    }

    test('is certain when it is the name the server has', () async {
      final summary = await scanNamed('img_1.jpg');
      expect(summary.attached, 0);
      expect(summary.relinks.single.certain, isTrue);
    });

    test('is another photo when it is not', () async {
      final summary = await scanNamed('IMG_2.JPG');
      expect(summary.attached, 1);
      expect(summary.relinks, isEmpty);
    });

    test('is left to check when the library gives none', () async {
      final summary = await scanNamed(null);
      expect(summary.attached, 0);
      expect(summary.relinks.single.certain, isFalse);
    });

    // Without the name neither tells the two apart from another photo.
    for (final (title, :takenAt, :width, :height) in [
      (
        'attached on a phone back in its own time zone',
        takenAt: DateTime.utc(2026, 7, 1, 9, 30),
        width: 4000,
        height: 3000,
      ),
      (
        'cropped before it was attached',
        takenAt: DateTime.utc(2026, 7, 1, 10, 30),
        width: 3000,
        height: 2000,
      ),
      (
        'cropped, and attached in another time zone',
        takenAt: DateTime.utc(2026, 7, 1, 5),
        width: 3000,
        height: 2000,
      ),
    ]) {
      Future<ConnectorScanSummary> scanThis(String? name) =>
          scanNamed(name, takenAt: takenAt, width: width, height: height);

      test('$title, is left to check under the name the server has', () async {
        final summary = await scanThis('IMG_1.JPG');
        expect(summary.attached, 0);
        expect(summary.relinks.single.certain, isFalse);
        expect(summary.relinks.single.several, isFalse);
      });

      test('$title, is another photo under another name, or none', () async {
        for (final name in ['IMG_2.JPG', null]) {
          final summary = await scanThis(name);
          expect(summary.attached, 1);
          expect(summary.relinks, isEmpty);
          await db.delete(db.media).go();
        }
      });
    }

    test('is not looked up for a photo of another moment', () async {
      final summary = await scanNamed(
        'IMG_1.JPG',
        takenAt: DateTime.utc(2026, 7, 1, 10, 37, 12),
      );
      expect(summary.attached, 1);
      expect(lookedUp, isEmpty);
    });
  });

  test('a photo that fits two dives is found on the one it is on, though it '
      'was suggested before', () async {
    final first = await dive();
    final second = await dive();
    final assets = [
      _asset('a1', '2026-07-01T10:30:00.000Z', name: 'IMG_1.JPG'),
    ];
    expect((await scan([first, second], assets)).suggested, greaterThan(0));

    final row = await attach(second.id);
    final summary = await scan([first, second], assets);

    expect(summary.attached, 0);
    expect(summary.suggested, 0);
    expect(summary.relinks.single.item.id, row.id);
    expect(summary.relinks.single.diveId, second.id);
  });

  group('while a dive is edited', () {
    final assets = [
      _asset('a1', '2026-07-01T10:30:00.000Z', name: 'IMG_1.JPG'),
      _asset('a2', '2026-07-01T10:31:00.000Z', name: 'IMG_2.JPG'),
    ];

    Future<List<String?>> prepare(
      Dive d, {
      List<domain.MediaItem> held = const [],
      Set<String> unlinked = const {},
    }) async => [
      for (final row in await service(assets).prepareForDive(
        account: account,
        dive: d,
        held: held,
        unlinked: unlinked,
      ))
        row.item.remoteAssetId,
    ];

    test('photos on the dive are left out', () async {
      final d = await dive();
      await attach(d.id);
      expect(await prepare(d), ['a2']);
    });

    test('and so are those the edit adds', () async {
      final d = await dive();
      final other = await dive(hour: 14);
      final held = (await attach(other.id)).copyWith(diveId: d.id);
      expect(await prepare(d, held: [held]), ['a2']);
    });

    test('a photo the edit takes off keeps nothing out', () async {
      final d = await dive();
      final row = await attach(d.id);
      expect(await prepare(d, unlinked: {row.id}), ['a1', 'a2']);
    });
  });
}
