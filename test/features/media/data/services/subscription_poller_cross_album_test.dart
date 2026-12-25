// Issue #5983: a photo in two subscribed Synology albums of one NAS is held
// by one row, owned by one album. Real in-memory database and repositories,
// scripted manifests per album, as in subscription_poller_rekey_test.dart.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/media/data/parsers/manifest_entry.dart';
import 'package:submersion/features/media/data/parsers/manifest_format.dart';
import 'package:submersion/features/media/data/parsers/manifest_parse_result.dart';
import 'package:submersion/features/media/data/repositories/manifest_subscription_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_row_mapper.dart';
import 'package:submersion/features/media/data/services/dive_link_matcher.dart';
import 'package:submersion/features/media/data/services/manifest_fetch_service.dart';
import 'package:submersion/features/media/data/services/network_fetch_pipeline.dart';
import 'package:submersion/features/media/data/services/subscription_poller.dart';
import 'package:submersion/features/media/data/services/synology_cross_album.dart';
import 'package:submersion/features/media/data/services/url_metadata_extractor.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

const _albumA = 'https://nas.example.com/mo/sharing/codeA';
const _albumB = 'https://nas.example.com/mo/sharing/codeB';
const _albumC = 'https://nas.example.com/mo/sharing/codeC';
const _otherNas = 'https://other.example.org/mo/sharing/codeC';

/// Serves each album's manifest as the test last set it.
class _ScriptedFetcher extends ManifestFetchService {
  _ScriptedFetcher() : super(client: _ThrowingClient(), credentials: _Creds());

  final Map<String, List<ManifestEntry>> entries = {};
  final List<String> fetched = [];

  /// Albums whose share refuses to be read.
  final Set<String> refused = {};

  /// Albums whose share says that they hold no photo.
  final Set<String> emptied = {};

  /// Runs while an album is being read, after what it lists was taken.
  Future<void> Function(String url)? whileReading;

  @override
  Future<ManifestFetchOutcome> fetch(
    Uri url, {
    ManifestFormat? formatOverride,
    String? ifNoneMatch,
    String? ifModifiedSince,
  }) async {
    fetched.add(url.toString());
    final listed = entries[url.toString()] ?? const <ManifestEntry>[];
    if (refused.contains(url.toString())) {
      return const ManifestFetchFailure(message: 'refused');
    }
    await whileReading?.call(url.toString());
    return ManifestFetchSuccess(
      parsed: ManifestParseResult(
        format: ManifestFormat.json,
        entries: listed,
        confirmedEmpty: emptied.contains(url.toString()),
      ),
    );
  }
}

class _ThrowingClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    throw StateError('HTTP client should not be called in unit tests');
  }
}

class _Creds implements ManifestCredentialsLookup {
  @override
  Future<Map<String, String>> headersFor(Uri uri) async => const {};
}

class _NoExtractExtractor implements UrlMetadataExtractor {
  @override
  Future<UrlExtractionResult> extract(Uri uri) async {
    throw StateError('Extractor should not be called');
  }
}

class _FakeDiveRepo implements DiveRepository {
  _FakeDiveRepo(this.dives);
  final List<domain.Dive> dives;

  @override
  Future<List<domain.Dive>> getDivesInRange(
    DateTime start,
    DateTime end, {
    String? diverId,
  }) async => [
    for (final d in dives)
      if (diverId == null || d.diverId == diverId) d,
  ];

  @override
  Future<domain.Dive?> getDiveById(String id) async {
    for (final d in dives) {
      if (d.id == id) return d;
    }
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A Synology entry of the album at [album] the way the album source builds
/// one: keyed on capture time and size, its URL carrying the album's share
/// code and the item id, which is the same in every album of the NAS.
/// [name] and [size] are for a file that was renamed, or that another item
/// id names now.
ManifestEntry _synology(
  String album,
  int id,
  DateTime takenAt, {
  String? name,
  int? size,
}) {
  final link = SynologyShareLink.tryParseShareUrl(album)!;
  final seconds = takenAt.millisecondsSinceEpoch ~/ 1000;
  return ManifestEntry(
    entryKey: 't$seconds-s${size ?? 5000 + id}',
    url: link.originalUri(id: id, cacheKey: '${id}_$seconds').toString(),
    takenAt: takenAt,
    width: 800,
    height: 600,
    mediaType: 'photo',
    metadataComplete: true,
    filename: name ?? 'IMG_$id.jpg',
  );
}

void main() {
  late AppDatabase db;
  late ManifestSubscriptionRepository subscriptions;
  late MediaRepository mediaRepo;
  late _ScriptedFetcher fetcher;
  late List<List<CrossAlbumCopy>> crossMerges;
  late SubscriptionPoller poller;
  late List<domain.Dive> dives;
  String? activeDiver;

  final diveStart = DateTime.utc(2024, 6, 1, 11, 50);
  DateTime shot(int minute) => DateTime.utc(2024, 6, 1, 12, minute);
  final now = DateTime.utc(2024, 6, 2);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    DatabaseService.instance.setTestDatabase(db);
    await db.customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_media_subscription_entry '
      'ON media(subscription_id, entry_key) WHERE subscription_id IS NOT NULL',
    );
    for (final (id, diver) in [('d1', 'me'), ('d2', 'buddy')]) {
      await db
          .into(db.divers)
          .insert(
            DiversCompanion(
              id: Value(diver),
              name: Value(diver),
              createdAt: Value(diveStart.millisecondsSinceEpoch),
              updatedAt: Value(diveStart.millisecondsSinceEpoch),
            ),
          );
      await db
          .into(db.dives)
          .insert(
            DivesCompanion(
              id: Value(id),
              diverId: Value(diver),
              diveDateTime: Value(diveStart.millisecondsSinceEpoch),
              createdAt: Value(diveStart.millisecondsSinceEpoch),
              updatedAt: Value(diveStart.millisecondsSinceEpoch),
            ),
          );
    }
    // The diver whose album is polled; a buddy dives at the same time.
    activeDiver = 'me';
    subscriptions = ManifestSubscriptionRepository();
    mediaRepo = MediaRepository();
    fetcher = _ScriptedFetcher();
    crossMerges = [];
    poller = SubscriptionPoller(
      subscriptions: subscriptions,
      mediaRepo: mediaRepo,
      fetchService: fetcher,
      pipeline: NetworkFetchPipeline(db: db, extractor: _NoExtractExtractor()),
      diveLinkMatcher: DiveLinkMatcher(
        diveRepository: _FakeDiveRepo(
          dives = [
            domain.Dive(
              id: 'd1',
              diverId: 'me',
              dateTime: diveStart,
              entryTime: diveStart,
              exitTime: diveStart.add(const Duration(minutes: 50)),
            ),
            // A buddy's dive at the same time, in the same logbook.
            domain.Dive(
              id: 'd2',
              diverId: 'buddy',
              dateTime: diveStart,
              entryTime: diveStart,
              exitTime: diveStart.add(const Duration(minutes: 50)),
            ),
          ],
        ),
      ),
      activeDiverId: () => activeDiver,
      mergeAcrossAlbums: (pairs) async {
        crossMerges.add(pairs);
        return 0;
      },
    );
  });

  tearDown(() async {
    await db.close();
    DatabaseService.instance.resetForTesting();
  });

  Future<String> subscribe(String url) async =>
      (await subscriptions.createSubscription(
        manifestUrl: url,
        format: ManifestFormat.json,
      )).id;

  Future<List<MediaItem>> rowsOf(String subId) =>
      mediaRepo.getAllBySubscription(subId);

  Future<List<MediaItem>> allManifestRows() async {
    final rows = await db.select(db.media).get();
    return [
      for (final r in rows)
        if (r.sourceType == 'manifestEntry') mediaItemFromRow(r, null),
    ];
  }

  test('an album inside another imports none of the photos the other holds, '
      'only its own', () async {
    final a = await subscribe(_albumA);
    final b = await subscribe(_albumB);
    fetcher.entries[_albumA] = [
      _synology(_albumA, 1, shot(1)),
      _synology(_albumA, 2, shot(2)),
      _synology(_albumA, 3, shot(3)),
    ];
    fetcher.entries[_albumB] = [
      _synology(_albumB, 2, shot(2)),
      _synology(_albumB, 3, shot(3)),
      _synology(_albumB, 4, shot(4)),
    ];

    await poller.pollNow(a, now);
    await poller.pollNow(b, now);

    expect(await rowsOf(a), hasLength(3));
    final ofB = await rowsOf(b);
    expect(ofB, hasLength(1), reason: 'only item 4 is new to the library');
    expect(SynologyShareLink.itemIdOf(Uri.parse(ofB.single.url!)), 4);
    expect(await allManifestRows(), hasLength(4));
  });

  test('polling the album again imports nothing either', () async {
    final a = await subscribe(_albumA);
    final b = await subscribe(_albumB);
    fetcher.entries[_albumA] = [_synology(_albumA, 1, shot(1))];
    fetcher.entries[_albumB] = [_synology(_albumB, 1, shot(1))];

    await poller.pollNow(a, now);
    await poller.pollNow(b, now);
    await poller.pollNow(b, now);

    expect(await rowsOf(b), isEmpty);
    expect(await allManifestRows(), hasLength(1));
  });

  test('a photo that leaves the album holding it goes to an album that still '
      'lists it, with what the user added, in the same poll', () async {
    final a = await subscribe(_albumA);
    final b = await subscribe(_albumB);
    fetcher.entries[_albumA] = [_synology(_albumA, 1, shot(1))];
    fetcher.entries[_albumB] = [_synology(_albumB, 1, shot(1))];
    await poller.pollNow(a, now);
    await poller.pollNow(b, now);
    final held = (await rowsOf(a)).single;
    await mediaRepo.updateMedia(
      held.copyWith(isFavorite: true, caption: 'Frogfish'),
    );

    fetcher.entries[_albumA] = [_synology(_albumA, 9, shot(9))];
    await poller.pollNow(a, now);

    expect((await rowsOf(a)).map((m) => m.id), isNot(contains(held.id)));
    final taken = (await rowsOf(b)).single;
    expect(taken.id, held.id);
    expect(taken.isOrphaned, isFalse);
    expect(taken.url, _synology(_albumB, 1, shot(1)).url);
    expect(taken.entryKey, _synology(_albumB, 1, shot(1)).entryKey);
    expect(taken.diveId, 'd1');
    expect(taken.isFavorite, isTrue);
    expect(taken.caption, 'Frogfish');
  });

  test(
    'without an album that still lists it, the photo stays missing',
    () async {
      final a = await subscribe(_albumA);
      await subscribe(_albumB);
      fetcher.entries[_albumA] = [
        _synology(_albumA, 1, shot(1)),
        _synology(_albumA, 2, shot(2)),
      ];
      fetcher.entries[_albumB] = const [];
      await poller.pollNow(a, now);

      fetcher.entries[_albumA] = [_synology(_albumA, 2, shot(2))];
      await poller.pollNow(a, now);

      final missing = (await rowsOf(a)).where((m) => m.isOrphaned).toList();
      expect(missing, hasLength(1));
    },
  );

  test('a deleted album\'s photos go to an album that lists them', () async {
    final a = await subscribe(_albumA);
    final b = await subscribe(_albumB);
    fetcher.entries[_albumA] = [_synology(_albumA, 1, shot(1))];
    await poller.pollNow(a, now);
    final held = (await rowsOf(a)).single;

    await subscriptions.deleteById(a);
    fetcher.entries[_albumB] = [_synology(_albumB, 1, shot(1))];
    await poller.pollNow(b, now);

    final taken = (await rowsOf(b)).single;
    expect(taken.id, held.id);
    expect(taken.url, _synology(_albumB, 1, shot(1)).url);
    expect(await allManifestRows(), hasLength(1));
  });

  test('a row of an album this device has not received yet is left alone '
      'and not imported twice', () async {
    final sync = SyncRepository();
    await sync.getOrCreateMetadata();
    await sync.setCloudProvider(CloudProviderType.s3);
    final b = await subscribe(_albumB);
    // A row synced from another device whose subscription has not arrived:
    // no subscription row, no tombstone.
    final entry = _synology(_albumA, 1, shot(1));
    await mediaRepo.createMedia(
      MediaItem(
        id: 'foreign',
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.manifestEntry,
        url: entry.url,
        entryKey: entry.entryKey,
        subscriptionId: 'not-synced-yet',
        diveId: 'd1',
        takenAt: shot(1),
        createdAt: now,
        updatedAt: now,
      ),
    );
    fetcher.entries[_albumB] = [_synology(_albumB, 1, shot(1))];

    await poller.pollNow(b, now);

    expect(await rowsOf(b), isEmpty);
    final foreign = await mediaRepo.getMediaById('foreign');
    expect(foreign?.subscriptionId, 'not-synced-yet');
  });

  test('the same item id on another NAS is another photo', () async {
    final a = await subscribe(_albumA);
    final c = await subscribe(_otherNas);
    fetcher.entries[_albumA] = [_synology(_albumA, 1, shot(1))];
    fetcher.entries[_otherNas] = [_synology(_otherNas, 1, shot(1))];

    await poller.pollNow(a, now);
    await poller.pollNow(c, now);

    expect(await rowsOf(c), hasLength(1));
  });

  test('copies an older version made are handed to the merge, the oldest '
      'active row keeping the photo', () async {
    final a = await subscribe(_albumA);
    final b = await subscribe(_albumB);
    final entryA = _synology(_albumA, 1, shot(1));
    final entryB = _synology(_albumB, 1, shot(1));
    MediaItem row(String id, String sub, ManifestEntry e, DateTime created) =>
        MediaItem(
          id: id,
          mediaType: MediaType.photo,
          sourceType: MediaSourceType.manifestEntry,
          url: e.url,
          entryKey: e.entryKey,
          subscriptionId: sub,
          diveId: 'd1',
          takenAt: shot(1),
          width: 800,
          height: 600,
          createdAt: created,
          updatedAt: created,
        );
    await mediaRepo.createMedia(row('copy-b', b, entryB, now));
    await mediaRepo.createMedia(
      row('first-a', a, entryA, now.subtract(const Duration(days: 1))),
    );
    // createMedia stamps its own time: date the rows as the test needs.
    await db.customStatement('UPDATE media SET created_at = ? WHERE id = ?', [
      now.millisecondsSinceEpoch,
      'copy-b',
    ]);
    await db.customStatement('UPDATE media SET created_at = ? WHERE id = ?', [
      now.subtract(const Duration(days: 1)).millisecondsSinceEpoch,
      'first-a',
    ]);
    fetcher.entries[_albumA] = [entryA];
    fetcher.entries[_albumB] = [entryB];

    await poller.pollNow(b, now);

    final pairs = crossMerges.expand((p) => p).toList();
    expect(pairs, isNotEmpty);
    expect(pairs.first.missing.id, 'copy-b');
    expect(pairs.first.twin.id, 'first-a');
  });

  test('a feed that is no Synology share polls no other album', () async {
    await subscribe(_albumA);
    const feed = 'https://example.com/feed.json';
    final f = await subscribe(feed);
    fetcher.entries[feed] = const [];
    await poller.pollNow(f, now);
    expect(fetcher.fetched, [feed]);
  });

  test('two albums handing photos to each other at the same time both '
      'finish', () async {
    final a = await subscribe(_albumA);
    final b = await subscribe(_albumB);
    activeDiver = 'me';
    fetcher.entries[_albumA] = [_synology(_albumA, 1, shot(1))];
    fetcher.entries[_albumB] = [_synology(_albumB, 2, shot(2))];
    await poller.pollNow(a, now);
    await poller.pollNow(b, now);

    // Each album now lists only the other's photo.
    fetcher.entries[_albumA] = [_synology(_albumA, 2, shot(2))];
    fetcher.entries[_albumB] = [_synology(_albumB, 1, shot(1))];
    await Future.wait([
      poller.pollNow(a, now),
      poller.pollNow(b, now),
    ]).timeout(const Duration(seconds: 20));

    final ofA = await rowsOf(a);
    final ofB = await rowsOf(b);
    expect(
      ofA
          .where((m) => !m.isOrphaned)
          .map((m) => SynologyShareLink.itemIdOf(Uri.parse(m.url!))),
      [2],
    );
    expect(
      ofB
          .where((m) => !m.isOrphaned)
          .map((m) => SynologyShareLink.itemIdOf(Uri.parse(m.url!))),
      [1],
    );
    expect(await allManifestRows(), hasLength(2));
  });

  test('a buddy\'s row of a shared photo does not keep it from this '
      'diver\'s album', () async {
    final a = await subscribe(_albumA);
    final b = await subscribe(_albumB);
    activeDiver = 'me';
    final buddys = _synology(_albumB, 1, shot(1));
    await mediaRepo.createMedia(
      MediaItem(
        id: 'buddy-row',
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.manifestEntry,
        url: buddys.url,
        entryKey: buddys.entryKey,
        subscriptionId: b,
        diveId: 'd2',
        takenAt: shot(1),
        createdAt: now,
        updatedAt: now,
      ),
    );
    fetcher.entries[_albumA] = [_synology(_albumA, 1, shot(1))];

    await poller.pollNow(a, now);

    final mine = await rowsOf(a);
    expect(mine, hasLength(1));
    expect(mine.single.diveId, 'd1');
    expect((await mediaRepo.getMediaById('buddy-row'))?.subscriptionId, b);
  });

  test(
    'a paused album does not keep a photo from an album that is polled',
    () async {
      final a = await subscribe(_albumA);
      final b = await subscribe(_albumB);
      fetcher.entries[_albumA] = [_synology(_albumA, 1, shot(1))];
      await poller.pollNow(a, now);
      final held = (await rowsOf(a)).single;
      await subscriptions.setActive(a, false);

      fetcher.entries[_albumB] = [_synology(_albumB, 1, shot(1))];
      await poller.pollNow(b, now);

      final taken = (await rowsOf(b)).single;
      expect(taken.id, held.id);
      expect(await allManifestRows(), hasLength(1));
    },
  );

  Set<int?> showing(List<MediaItem> rows) => {
    for (final m in rows)
      if (!m.isOrphaned) SynologyShareLink.itemIdOf(Uri.parse(m.url!)),
  };

  test('photos swapped between two albums are both back after one poll, a '
      'drop during the hand-over included', () async {
    final a = await subscribe(_albumA);
    final b = await subscribe(_albumB);
    fetcher.entries[_albumA] = [_synology(_albumA, 1, shot(1))];
    fetcher.entries[_albumB] = [_synology(_albumB, 2, shot(2))];
    await poller.pollNow(a, now);
    await poller.pollNow(b, now);

    fetcher.entries[_albumA] = [_synology(_albumA, 2, shot(2))];
    fetcher.entries[_albumB] = [_synology(_albumB, 1, shot(1))];
    await poller.pollNow(a, now);

    expect(showing(await rowsOf(a)), {2});
    expect(showing(await rowsOf(b)), {1});
    expect((await allManifestRows()).where((m) => m.isOrphaned), isEmpty);
  });

  test('a hand-over does not settle for a poll that began before it', () async {
    final a = await subscribe(_albumA);
    final b = await subscribe(_albumB);
    fetcher.entries[_albumA] = [_synology(_albumA, 1, shot(1))];
    await poller.pollNow(a, now);
    // The poll of B that is under way read the album before it listed the
    // photo; it does by the time A is deleted.
    final reading = Completer<void>();
    final goOn = Completer<void>();
    fetcher.entries[_albumB] = [_synology(_albumB, 5, shot(5))];
    fetcher.whileReading = (_) {
      if (reading.isCompleted) return Future.value();
      reading.complete();
      return goOn.future;
    };
    final running = poller.pollNow(b, now);
    await reading.future;
    fetcher.entries[_albumB] = [
      _synology(_albumB, 5, shot(5)),
      _synology(_albumB, 1, shot(1)),
    ];
    await subscriptions.deleteById(a);
    final handOver = poller.pollOtherAlbumsOnNas(
      _albumA,
      now,
      exceptSubscriptionId: a,
    );
    goOn.complete();
    await Future.wait([running, handOver]);

    expect(showing(await rowsOf(b)), {1, 5});
  });

  test('an album that was never readable here gives its photos up', () async {
    final a = await subscribe(_albumA);
    final b = await subscribe(_albumB);
    final entry = _synology(_albumA, 1, shot(1));
    await mediaRepo.createMedia(
      MediaItem(
        id: 'synced',
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.manifestEntry,
        url: entry.url,
        entryKey: entry.entryKey,
        subscriptionId: a,
        diveId: 'd1',
        takenAt: shot(1),
        createdAt: now,
        updatedAt: now,
      ),
    );
    fetcher.refused.add(_albumA);
    fetcher.entries[_albumB] = [_synology(_albumB, 1, shot(1))];
    await poller.pollNow(a, now);
    await poller.pollNow(b, now);

    final taken = (await rowsOf(b)).single;
    expect(taken.id, 'synced');
    expect(taken.url, _synology(_albumB, 1, shot(1)).url);
  });

  test('an album gives its photos up only after failing for days', () async {
    final a = await subscribe(_albumA);
    final b = await subscribe(_albumB);
    fetcher.entries[_albumA] = [_synology(_albumA, 1, shot(1))];
    fetcher.entries[_albumB] = [_synology(_albumB, 1, shot(1))];
    await poller.pollNow(a, now);
    fetcher.refused.add(_albumA);
    await poller.pollNow(a, now.add(const Duration(days: 1)));
    await poller.pollNow(b, now.add(const Duration(days: 1)));
    expect(await rowsOf(b), isEmpty);

    await poller.pollNow(a, now.add(const Duration(days: 4)));
    await poller.pollNow(b, now.add(const Duration(days: 4)));
    expect(await rowsOf(b), hasLength(1));
  });

  test('an album deleted so long ago that its tombstone is cleared holds '
      'nothing', () async {
    final a = await subscribe(_albumA);
    final b = await subscribe(_albumB);
    fetcher.entries[_albumA] = [_synology(_albumA, 1, shot(1))];
    await poller.pollNow(a, now);
    await subscriptions.deleteById(a);
    await db.delete(db.deletionLog).go();
    await SyncRepository().updateLastSyncTime(
      DateTime.now().add(const Duration(days: 40)),
    );

    fetcher.entries[_albumB] = [_synology(_albumB, 1, shot(1))];
    await poller.pollNow(b, now);

    expect(showing(await rowsOf(b)), {1});
    expect(await allManifestRows(), hasLength(1));
  });

  test('a restored logbook that does not sync gives a deleted album\'s photos '
      'to an album that lists them', () async {
    final a = await subscribe(_albumA);
    fetcher.entries[_albumA] = [_synology(_albumA, 1, shot(1))];
    await poller.pollNow(a, now);
    await subscriptions.deleteById(a);
    // Clears the tombstones and the time of the last sync.
    await SyncRepository().rebaselineAfterRestore();

    final b = await subscribe(_albumB);
    fetcher.entries[_albumB] = [_synology(_albumB, 1, shot(1))];
    await poller.pollNow(b, now);

    expect(showing(await rowsOf(b)), {1});
    expect(await allManifestRows(), hasLength(1));
  });

  test('a photo renamed on the NAS is still the one another album '
      'holds', () async {
    final a = await subscribe(_albumA);
    final b = await subscribe(_albumB);
    fetcher.entries[_albumA] = [_synology(_albumA, 1, shot(1))];
    await poller.pollNow(a, now);

    fetcher.entries[_albumA] = [
      _synology(_albumA, 1, shot(1), name: 'frogfish.jpg'),
    ];
    fetcher.entries[_albumB] = [
      _synology(_albumB, 1, shot(1), name: 'frogfish.jpg'),
    ];
    await poller.pollNow(a, now);
    await poller.pollNow(b, now);

    expect(await rowsOf(b), isEmpty);
    expect(await allManifestRows(), hasLength(1));
  });

  test('a link copied with /photo reaches the same NAS', () async {
    const prefixed = 'https://nas.example.com/photo/mo/sharing/codeB';
    final a = await subscribe(_albumA);
    final b = await subscribe(prefixed);
    fetcher.entries[_albumA] = [_synology(_albumA, 1, shot(1))];
    fetcher.entries[prefixed] = [_synology(prefixed, 1, shot(1))];
    await poller.pollNow(a, now);
    await poller.pollNow(b, now);
    expect(await allManifestRows(), hasLength(1));

    await subscriptions.deleteById(a);
    await poller.pollOtherAlbumsOnNas(_albumA, now, exceptSubscriptionId: a);
    expect(await rowsOf(b), hasLength(1));
  });

  test(
    'a taken-over photo whose time was corrected moves to its dive',
    () async {
      // The dive the corrected time falls in.
      final later = diveStart.add(const Duration(hours: 5));
      dives.add(
        domain.Dive(
          id: 'd3',
          diverId: 'me',
          dateTime: later,
          entryTime: later,
          exitTime: later.add(const Duration(minutes: 50)),
        ),
      );
      await db
          .into(db.dives)
          .insert(
            DivesCompanion(
              id: const Value('d3'),
              diverId: const Value('me'),
              diveDateTime: Value(later.millisecondsSinceEpoch),
              createdAt: Value(later.millisecondsSinceEpoch),
              updatedAt: Value(later.millisecondsSinceEpoch),
            ),
          );
      final a = await subscribe(_albumA);
      final b = await subscribe(_albumB);
      fetcher.entries[_albumA] = [_synology(_albumA, 1, shot(1))];
      await poller.pollNow(a, now);
      await subscriptions.deleteById(a);

      final corrected = later.add(const Duration(minutes: 10));
      fetcher.entries[_albumB] = [_synology(_albumB, 1, corrected)];
      await poller.pollNow(b, now);

      final taken = (await rowsOf(b)).single;
      expect(taken.takenAt, corrected);
      expect(taken.diveId, 'd3');
    },
  );

  /// Album A dropped photo 1, whose row on the diver's dive now shows it
  /// through album B, which holds a row of its own on a buddy's dive.
  Future<({String a, String b, String rowId})> lendPhotoOne() async {
    final a = await subscribe(_albumA);
    final b = await subscribe(_albumB);
    fetcher.entries[_albumA] = [
      _synology(_albumA, 1, shot(1)),
      _synology(_albumA, 7, shot(7)),
    ];
    fetcher.entries[_albumB] = [
      _synology(_albumB, 1, shot(1)),
      _synology(_albumB, 8, shot(8)),
    ];
    await poller.pollNow(a, now);
    final mine = (await rowsOf(
      a,
    )).firstWhere((m) => SynologyShareLink.itemIdOf(Uri.parse(m.url!)) == 1);
    activeDiver = 'buddy';
    await poller.pollNow(b, now);
    expect(showing(await rowsOf(b)), {1, 8});

    fetcher.entries[_albumA] = [_synology(_albumA, 7, shot(7))];
    await poller.pollNow(a, now);
    return (a: a, b: b, rowId: mine.id);
  }

  test('a photo one album drops comes back for its diver although the other '
      'album shows it on a buddy\'s dive, until that album drops it '
      'too', () async {
    final (:a, :b, :rowId) = await lendPhotoOne();
    var row = (await mediaRepo.getMediaById(rowId))!;
    expect(row.isOrphaned, isFalse);
    expect(row.url, _synology(_albumB, 1, shot(1)).url);
    expect(row.diveId, 'd1');

    // A's own polls leave it alone; B dropping the photo marks it missing.
    await poller.pollNow(a, now);
    row = (await mediaRepo.getMediaById(rowId))!;
    expect(row.isOrphaned, isFalse);
    fetcher.entries[_albumB] = [_synology(_albumB, 8, shot(8))];
    await poller.pollNow(b, now);
    row = (await mediaRepo.getMediaById(rowId))!;
    expect(row.isOrphaned, isTrue);
  });

  test('a photo shown through another album follows its file on the '
      'NAS', () async {
    final (:a, :b, :rowId) = await lendPhotoOne();
    final before = (await mediaRepo.getMediaById(rowId))!;

    // The capture time is corrected: a new time, key and cache key.
    final corrected = _synology(_albumB, 1, shot(20));
    fetcher.entries[_albumB] = [corrected, _synology(_albumB, 8, shot(8))];
    await poller.pollNow(b, now);

    final row = (await mediaRepo.getMediaById(rowId))!;
    expect(row.takenAt, shot(20));
    expect(row.url, corrected.url);
    expect(row.subscriptionId, a, reason: 'it stays its album\'s');
    expect(row.entryKey, before.entryKey);
    expect(row.diveId, 'd1');
  });

  test('a photo shown through another album goes missing when its number '
      'is given to another photo', () async {
    final (a: _, :b, :rowId) = await lendPhotoOne();

    // The Synology database was rebuilt: number 1 is a wreck now.
    fetcher.entries[_albumB] = [
      _synology(_albumB, 1, shot(30), name: 'wreck.jpg', size: 9000),
      _synology(_albumB, 8, shot(8)),
    ];
    await poller.pollNow(b, now);

    final row = (await mediaRepo.getMediaById(rowId))!;
    expect(row.isOrphaned, isTrue);
    expect(row.takenAt, shot(1));
  });

  for (final reused in [false, true]) {
    test(
      'a photo shown through another album follows its file to a new '
      'number${reused ? ', the old one given to another photo' : ''}',
      () async {
        final (a: _, :b, :rowId) = await lendPhotoOne();

        final moved = _synology(
          _albumB,
          99,
          shot(1),
          name: 'IMG_1.jpg',
          size: 5001,
        );
        fetcher.entries[_albumB] = [
          moved,
          if (reused)
            _synology(_albumB, 1, shot(30), name: 'wreck.jpg', size: 9000),
          _synology(_albumB, 8, shot(8)),
        ];
        await poller.pollNow(b, now);

        final row = (await mediaRepo.getMediaById(rowId))!;
        expect(row.isOrphaned, isFalse);
        expect(row.url, moved.url);
        expect(row.diveId, 'd1');
      },
    );
  }

  test('a photo shown through another album is not followed to another '
      'photo of the same time and size', () async {
    final (a: _, :b, :rowId) = await lendPhotoOne();

    // An uncompressed burst: every file has the same size.
    fetcher.entries[_albumB] = [
      _synology(_albumB, 2, shot(1), size: 5001),
      _synology(_albumB, 8, shot(8)),
    ];
    await poller.pollNow(b, now);

    expect((await mediaRepo.getMediaById(rowId))!.isOrphaned, isTrue);
  });

  test('a photo shown through another album stays when it is renamed after '
      'its capture time was corrected', () async {
    final (a: _, :b, :rowId) = await lendPhotoOne();
    fetcher.entries[_albumB] = [
      _synology(_albumB, 1, shot(20)),
      _synology(_albumB, 8, shot(8)),
    ];
    await poller.pollNow(b, now);

    fetcher.entries[_albumB] = [
      _synology(_albumB, 1, shot(20), name: 'frogfish.jpg'),
      _synology(_albumB, 8, shot(8)),
    ];
    await poller.pollNow(b, now);

    final row = (await mediaRepo.getMediaById(rowId))!;
    expect(row.isOrphaned, isFalse);
    expect(row.takenAt, shot(20));
  });

  test('a photo shown through another album keeps its row when its own album '
      'lists it again under a new key', () async {
    final (:a, b: _, :rowId) = await lendPhotoOne();

    final relisted = _synology(_albumA, 1, shot(20));
    fetcher.entries[_albumA] = [relisted, _synology(_albumA, 7, shot(7))];
    activeDiver = 'me';
    await poller.pollNow(a, now);

    final ofPhotoOne = [
      for (final m in await rowsOf(a))
        if (SynologyShareLink.itemIdOf(Uri.parse(m.url!)) == 1) m,
    ];
    expect(ofPhotoOne.map((m) => m.id), [rowId]);
    expect(ofPhotoOne.single.url, relisted.url);
    expect(ofPhotoOne.single.takenAt, shot(20));
  });

  test('an album that was emptied hands its last photo over at once', () async {
    final a = await subscribe(_albumA);
    final b = await subscribe(_albumB);
    fetcher.entries[_albumA] = [_synology(_albumA, 1, shot(1))];
    fetcher.entries[_albumB] = [_synology(_albumB, 1, shot(1))];
    await poller.pollNow(a, now);
    await poller.pollNow(b, now);
    final held = (await rowsOf(a)).single;

    fetcher.entries[_albumA] = const [];
    fetcher.emptied.add(_albumA);
    await poller.pollNow(a, now);

    expect(await rowsOf(a), isEmpty);
    final taken = (await rowsOf(b)).single;
    expect(taken.id, held.id);
    expect(taken.isOrphaned, isFalse);
    expect((await subscriptions.getById(a))!.lastError, isNull);
  });

  test('an album that lists nothing without saying it is empty keeps its '
      'photos', () async {
    final a = await subscribe(_albumA);
    final b = await subscribe(_albumB);
    fetcher.entries[_albumA] = [_synology(_albumA, 1, shot(1))];
    fetcher.entries[_albumB] = [_synology(_albumB, 1, shot(1))];
    await poller.pollNow(a, now);
    await poller.pollNow(b, now);

    fetcher.entries[_albumA] = const [];
    await poller.pollNow(a, now);

    expect(showing(await rowsOf(a)), {1});
    expect(await rowsOf(b), isEmpty);
  });

  group('a photo shown through a share that was revoked', () {
    final later = now.add(const Duration(days: 4));

    /// [lendPhotoOne], after which B's share is refused for days and album
    /// C lists the photo too.
    Future<({String a, String b, String c, String rowId})> revokeB() async {
      final (:a, :b, :rowId) = await lendPhotoOne();
      final c = await subscribe(_albumC);
      fetcher.entries[_albumC] = [_synology(_albumC, 1, shot(1))];
      fetcher.refused.add(_albumB);
      await poller.pollNow(b, later);
      // Its own album is still read, and still does not list the photo.
      await poller.pollNow(a, later);
      expect(
        (await mediaRepo.getMediaById(rowId))!.url,
        _synology(_albumB, 1, shot(1)).url,
      );
      return (a: a, b: b, c: c, rowId: rowId);
    }

    test('goes to a readable album that lists it', () async {
      final (a: _, b: _, :c, :rowId) = await revokeB();
      activeDiver = 'me';
      await poller.pollNow(c, later);

      final row = (await mediaRepo.getMediaById(rowId))!;
      expect(row.subscriptionId, c);
      expect(row.url, _synology(_albumC, 1, shot(1)).url);
      expect(row.diveId, 'd1');
    });

    test('is shown through a readable album that has it on a buddy\'s '
        'dive', () async {
      final (:a, b: _, :c, :rowId) = await revokeB();
      activeDiver = 'buddy';
      await poller.pollNow(c, later);

      expect((await rowsOf(c)).single.diveId, 'd2');
      final row = (await mediaRepo.getMediaById(rowId))!;
      expect(row.subscriptionId, a);
      expect(row.url, _synology(_albumC, 1, shot(1)).url);
    });

    for (final (name, change) in [
      ('paused', (String a) => subscriptions.setActive(a, false)),
      ('deleted', (String a) => subscriptions.deleteById(a)),
    ]) {
      test('is brought back when its own album was $name', () async {
        final (:a, b: _, :c, :rowId) = await revokeB();
        await change(a);
        activeDiver = 'buddy';
        await poller.pollNow(c, later);

        final row = (await mediaRepo.getMediaById(rowId))!;
        expect(row.url, _synology(_albumC, 1, shot(1)).url);
        expect(row.diveId, 'd1');
      });
    }

    test('gives way to a copy that loads', () async {
      final (a: _, b: _, :c, :rowId) = await revokeB();
      final entry = _synology(_albumC, 1, shot(1));
      await mediaRepo.createMedia(
        MediaItem(
          id: 'copy',
          mediaType: MediaType.photo,
          sourceType: MediaSourceType.manifestEntry,
          url: entry.url,
          entryKey: entry.entryKey,
          subscriptionId: c,
          diveId: 'd1',
          takenAt: shot(1),
          createdAt: later,
          updatedAt: later,
        ),
      );
      crossMerges.clear();
      await poller.pollNow(c, later);

      final pair = crossMerges.single.single;
      expect(pair.twin.id, rowId);
      expect(pair.missing.id, 'copy');
      expect(pair.keeperMoves, isTrue);
    });
  });

  test('a photo shown through a paused album goes to one that is '
      'polled', () async {
    final (a: _, :b, :rowId) = await lendPhotoOne();
    final c = await subscribe(_albumC);
    fetcher.entries[_albumC] = [_synology(_albumC, 1, shot(1))];
    await subscriptions.setActive(b, false);
    activeDiver = 'me';
    await poller.pollNow(c, now);

    expect((await mediaRepo.getMediaById(rowId))!.subscriptionId, c);
  });

  test('a photo shown through a readable album stays when its own album '
      'cannot be read', () async {
    final (:a, b: _, :rowId) = await lendPhotoOne();
    final c = await subscribe(_albumC);
    fetcher.entries[_albumC] = [_synology(_albumC, 1, shot(1))];
    fetcher.refused.add(_albumA);
    final later = now.add(const Duration(days: 4));
    await poller.pollNow(a, later);
    activeDiver = 'me';
    await poller.pollNow(c, later);

    final row = (await mediaRepo.getMediaById(rowId))!;
    expect(row.subscriptionId, a);
    expect(row.url, _synology(_albumB, 1, shot(1)).url);
  });
}
