// Issue #5205: an item whose entry key changes between polls (a corrected
// capture time rewrites the file, and a Synology key is built from time and
// size) keeps its row instead of turning into a missing row plus a fresh
// duplicate. Real in-memory database and repositories, scripted manifests,
// as in subscription_poller_test.dart.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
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
import 'package:submersion/features/media/data/services/dive_link_matcher.dart';
import 'package:submersion/features/media/data/services/manifest_fetch_service.dart';
import 'package:submersion/features/media/data/services/network_fetch_pipeline.dart';
import 'package:submersion/features/media/data/services/subscription_poller.dart';
import 'package:submersion/features/media/data/services/url_metadata_extractor.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

const _feedUrl = 'https://nas.example.com/mo/sharing/code1';

/// Serves whatever manifest the test last set.
class _ScriptedFetcher extends ManifestFetchService {
  _ScriptedFetcher() : super(client: _ThrowingClient(), credentials: _Creds());

  List<ManifestEntry> entries = const [];

  @override
  Future<ManifestFetchOutcome> fetch(
    Uri url, {
    ManifestFormat? formatOverride,
    String? ifNoneMatch,
    String? ifModifiedSince,
  }) async => ManifestFetchSuccess(
    parsed: ManifestParseResult(format: ManifestFormat.json, entries: entries),
  );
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

  /// Makes every dive lookup throw, as a locked or closing database would.
  bool failLookups = false;

  /// Runs once on the next dive lookup: something the user does while the
  /// poll is in flight.
  Future<void> Function()? onNextLookup;

  @override
  Future<List<domain.Dive>> getDivesInRange(
    DateTime start,
    DateTime end, {
    String? diverId,
  }) async {
    final hook = onNextLookup;
    onNextLookup = null;
    await hook?.call();
    return _inRange(diverId);
  }

  List<domain.Dive> _inRange(String? diverId) => failLookups
      ? throw StateError('database is locked')
      : [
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

domain.Dive _dive(String id, DateTime start, {String? diverId}) => domain.Dive(
  id: id,
  diverId: diverId,
  dateTime: start,
  entryTime: start,
  exitTime: start.add(const Duration(minutes: 50)),
);

final _link = SynologyShareLink.tryParseShareUrl(_feedUrl)!;

/// A Synology entry the way the album source builds one: keyed on capture
/// time and size, its URL carrying the item id and a cache key that moves
/// with every rewrite of the file.
///
/// [collides] gives the key the item id suffix Synology appends when
/// another item with a lower id shares its time and size.
ManifestEntry _synology(
  int id,
  DateTime takenAt, {
  int size = 5000,
  bool collides = false,
  int width = 800,
  int height = 600,
}) {
  final seconds = takenAt.millisecondsSinceEpoch ~/ 1000;
  return ManifestEntry(
    entryKey: 't$seconds-s$size${collides ? '-i$id' : ''}',
    url: _link.originalUri(id: id, cacheKey: '${id}_$seconds').toString(),
    takenAt: takenAt,
    width: width,
    height: height,
    mediaType: 'photo',
    metadataComplete: true,
  );
}

void main() {
  late AppDatabase db;
  late ManifestSubscriptionRepository subscriptions;
  late MediaRepository mediaRepo;
  late _ScriptedFetcher fetcher;
  late SubscriptionPoller poller;
  late _FakeDiveRepo diveRepo;
  late String subId;
  String? activeDiver;

  final original = DateTime.utc(2024, 6, 1, 12);
  final now = DateTime.utc(2024, 6, 2);

  Future<void> insertDive(String id, DateTime start) => db
      .into(db.dives)
      .insert(
        DivesCompanion(
          id: Value(id),
          diveDateTime: Value(start.millisecondsSinceEpoch),
          createdAt: Value(start.millisecondsSinceEpoch),
          updatedAt: Value(start.millisecondsSinceEpoch),
        ),
      );

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    DatabaseService.instance.setTestDatabase(db);
    // A logbook upgraded through v95 carries this index, which a fresh
    // install built from the Drift schema lacks; the re-keys must hold
    // under it.
    await db.customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_media_subscription_entry '
      'ON media(subscription_id, entry_key) WHERE subscription_id IS NOT NULL',
    );
    subscriptions = ManifestSubscriptionRepository();
    mediaRepo = MediaRepository();
    final d1 = DateTime.utc(2024, 6, 1, 11, 50);
    final d2 = DateTime.utc(2024, 6, 1, 15);
    // A buddy's dive, overlapping d2.
    final d3 = DateTime.utc(2024, 6, 1, 15, 5);
    await insertDive('d1', d1);
    await insertDive('d2', d2);
    await insertDive('d3', d3);
    activeDiver = null;
    fetcher = _ScriptedFetcher();
    poller = SubscriptionPoller(
      subscriptions: subscriptions,
      mediaRepo: mediaRepo,
      fetchService: fetcher,
      pipeline: NetworkFetchPipeline(db: db, extractor: _NoExtractExtractor()),
      diveLinkMatcher: DiveLinkMatcher(
        diveRepository: diveRepo = _FakeDiveRepo([
          _dive('d1', d1, diverId: 'me'),
          _dive('d2', d2, diverId: 'me'),
          _dive('d3', d3, diverId: 'buddy'),
        ]),
      ),
      activeDiverId: () => activeDiver,
    );
    final sub = await subscriptions.createSubscription(
      manifestUrl: _feedUrl,
      format: ManifestFormat.json,
    );
    subId = sub.id;
  });

  tearDown(() async {
    await db.close();
    DatabaseService.instance.resetForTesting();
  });

  /// Polls once with [entries] and returns the subscription's rows.
  Future<List<MediaItem>> poll(List<ManifestEntry> entries) async {
    fetcher.entries = entries;
    await poller.pollNow(subId, now);
    return mediaRepo.getAllBySubscription(subId);
  }

  /// Imports item 42 at [original] and marks it with something only the
  /// user could have recorded.
  Future<MediaItem> importAndEdit() async {
    final rows = await poll([_synology(42, original)]);
    final row = rows.single;
    expect(row.diveId, 'd1');
    await mediaRepo.updateMedia(
      row.copyWith(isFavorite: true, caption: 'Frogfish'),
    );
    return row;
  }

  test(
    'a corrected capture time keeps the row and what the user added',
    () async {
      final before = await importAndEdit();
      final corrected = _synology(
        42,
        original.add(const Duration(minutes: 30)),
      );

      final rows = await poll([corrected]);

      expect(rows, hasLength(1));
      final row = rows.single;
      expect(row.id, before.id);
      expect(row.entryKey, corrected.entryKey);
      expect(row.url, corrected.url);
      expect(row.takenAt, corrected.takenAt);
      expect(row.isOrphaned, isFalse);
      expect(row.isFavorite, isTrue);
      expect(row.caption, 'Frogfish');
      expect(row.diveId, 'd1');
    },
  );

  test('a row an earlier poll marked missing comes back', () async {
    final before = await importAndEdit();
    // The album briefly listed nothing for the item, then lists it again
    // under its corrected time.
    await poll([_synology(7, original, size: 7000)]);
    expect(
      (await mediaRepo.getAllBySubscription(
        subId,
      )).firstWhere((m) => m.id == before.id).isOrphaned,
      isTrue,
    );

    final corrected = _synology(42, original.add(const Duration(minutes: 10)));
    final rows = await poll([_synology(7, original, size: 7000), corrected]);

    expect(rows, hasLength(2));
    final row = rows.firstWhere((m) => m.id == before.id);
    expect(row.entryKey, corrected.entryKey);
    expect(row.isOrphaned, isFalse);
    expect(row.isFavorite, isTrue);
  });

  test('a missing row an earlier poll left next to the active row of the '
      'same item is handed to the merge (issue #5404)', () async {
    final active = await importAndEdit();
    // What a poll before #5208 left: the old row, missing, under the key
    // and cache key of the time before it was corrected.
    final earlier = original.subtract(const Duration(hours: 1));
    final seconds = earlier.millisecondsSinceEpoch ~/ 1000;
    await mediaRepo.createMedia(
      active.copyWith(
        id: 'old-row',
        entryKey: 't$seconds-s5000',
        url: _link.originalUri(id: 42, cacheKey: '42_$seconds').toString(),
        isOrphaned: true,
      ),
    );
    final handed = <(String, String)>[];
    final merging = SubscriptionPoller(
      subscriptions: subscriptions,
      mediaRepo: mediaRepo,
      fetchService: fetcher,
      pipeline: NetworkFetchPipeline(db: db, extractor: _NoExtractExtractor()),
      diveLinkMatcher: DiveLinkMatcher(diveRepository: diveRepo),
      mergeDuplicates: (pairs) async {
        handed.addAll([for (final p in pairs) (p.missing.id, p.twin.id)]);
        return pairs.length;
      },
    );

    fetcher.entries = [_synology(42, original)];
    await merging.pollNow(subId, now);

    expect(handed, [('old-row', active.id)]);
  });

  test('a time that now falls in another dive moves the photo there', () async {
    final before = await importAndEdit();

    final rows = await poll([_synology(42, DateTime.utc(2024, 6, 1, 15, 10))]);

    final row = rows.single;
    expect(row.id, before.id);
    expect(row.diveId, 'd2');
    expect(row.isFavorite, isTrue);
  });

  test('a time that falls in no dive leaves the photo where it is', () async {
    await importAndEdit();

    final rows = await poll([_synology(42, DateTime.utc(2024, 6, 1, 21))]);

    expect(rows.single.diveId, 'd1');
  });

  test(
    'a photo moves among its own diver\'s dives, never a buddy\'s',
    () async {
      final before = await importAndEdit();
      // The buddy is active when the poll runs; their dive d3 overlaps d2.
      activeDiver = 'buddy';

      final rows = await poll([
        _synology(42, DateTime.utc(2024, 6, 1, 15, 10)),
      ]);

      expect(rows.single.id, before.id);
      expect(rows.single.diveId, 'd2');
    },
  );

  test('a photo the user moved to another dive by hand stays there', () async {
    final before = await importAndEdit();
    await mediaRepo.reassignMediaToDive([before.id], 'd2');

    // The corrected time still falls in d1, where the import had put it.
    final rows = await poll([
      _synology(42, original.add(const Duration(minutes: 5))),
    ]);

    expect(rows.single.id, before.id);
    expect(rows.single.diveId, 'd2');
  });

  test('a move the user makes while the poll runs is kept', () async {
    final before = await importAndEdit();
    diveRepo.onNextLookup = () =>
        mediaRepo.reassignMediaToDive([before.id], 'd3');

    final rows = await poll([_synology(42, DateTime.utc(2024, 6, 1, 15, 10))]);

    expect(rows.single.id, before.id);
    expect(rows.single.diveId, 'd3');
  });

  test('a dive with no diver never hands its photo to a buddy', () async {
    // A logbook kept before divers were added, with a buddy's dive in it,
    // and no active diver: the lookup cannot be scoped.
    diveRepo.dives
      ..[0] = _dive('d1', DateTime.utc(2024, 6, 1, 11, 50))
      ..removeAt(1);
    final before = await importAndEdit();

    final rows = await poll([_synology(42, DateTime.utc(2024, 6, 1, 15, 10))]);

    expect(rows.single.id, before.id);
    expect(rows.single.diveId, 'd1');
  });

  test('dives without a diver are one diver\'s dives', () async {
    diveRepo.dives
      ..[0] = _dive('d1', DateTime.utc(2024, 6, 1, 11, 50))
      ..[1] = _dive('d2', DateTime.utc(2024, 6, 1, 15))
      ..removeAt(2);
    final before = await importAndEdit();

    final rows = await poll([_synology(42, DateTime.utc(2024, 6, 1, 15, 10))]);

    expect(rows.single.id, before.id);
    expect(rows.single.diveId, 'd2');
  });

  test('a failed dive lookup keeps the photo and still re-keys it', () async {
    final before = await importAndEdit();
    diveRepo.failLookups = true;
    final corrected = _synology(42, DateTime.utc(2024, 6, 1, 15, 10));

    final rows = await poll([corrected]);

    expect(rows.single.id, before.id);
    expect(rows.single.entryKey, corrected.entryKey);
    expect(rows.single.diveId, 'd1');
    expect(rows.single.isFavorite, isTrue);
  });

  test('a photo the user pinned on its dive stays on it', () async {
    final before = await importAndEdit();
    final edited = (await mediaRepo.getAllBySubscription(subId)).single;
    await mediaRepo.updateMedia(edited.copyWith(manualElapsedSeconds: 120));

    final rows = await poll([_synology(42, DateTime.utc(2024, 6, 1, 15, 10))]);

    final row = rows.single;
    expect(row.id, before.id);
    expect(row.diveId, 'd1');
    expect(row.manualElapsedSeconds, 120);
  });

  test('a moved photo (new id, same key) is still matched by key', () async {
    final before = await importAndEdit();
    final moved = _synology(99, original);

    final rows = await poll([moved]);

    expect(rows.single.id, before.id);
    expect(rows.single.url, moved.url);
  });

  test('a feed entry with a stable id follows a corrected time too', () async {
    const url = 'https://feed.example.com/a.jpg';
    ManifestEntry entry(DateTime takenAt) => ManifestEntry(
      entryKey: 'photo-a',
      url: url,
      takenAt: takenAt,
      width: 800,
      height: 600,
      metadataComplete: true,
    );
    final before = (await poll([entry(original)])).single;
    expect(before.diveId, 'd1');

    final rows = await poll([entry(DateTime.utc(2024, 6, 1, 15, 10))]);

    expect(rows.single.id, before.id);
    expect(rows.single.diveId, 'd2');
  });

  test('a feed entry keyed on URL and time is not taken over', () async {
    // Feeds without ids key an entry on a hash of URL and time, and the
    // same URL may carry another photo now: the old row is left missing
    // rather than handing its annotations to a different photo.
    const url = 'https://feed.example.com/a.jpg';
    ManifestEntry entry(String key, DateTime takenAt) => ManifestEntry(
      entryKey: key,
      url: url,
      takenAt: takenAt,
      width: 800,
      height: 600,
      metadataComplete: true,
    );
    final before = (await poll([entry('hash-1', original)])).single;

    final rows = await poll([
      entry('hash-2', original.add(const Duration(minutes: 5))),
    ]);

    expect(rows, hasLength(2));
    final old = rows.firstWhere((m) => m.id == before.id);
    expect(old.entryKey, 'hash-1');
    expect(old.isOrphaned, isTrue);
    expect(rows.firstWhere((m) => m.id != before.id).entryKey, 'hash-2');
  });

  test('a key that passes to another item keeps both rows', () async {
    // Item 43 holds the plain key of its time and size until item 42's
    // corrected time joins it there: 42, the lower id, takes the plain key
    // and 43 gets its id appended.
    final shared = original.add(const Duration(minutes: 20));
    final imported = await poll([
      _synology(42, original),
      _synology(43, shared),
    ]);
    final row42 = imported.firstWhere((m) => m.url!.contains('id=42'));
    final row43 = imported.firstWhere((m) => m.url!.contains('id=43'));

    final moved42 = _synology(42, shared);
    final renamed43 = _synology(43, shared, collides: true);
    final rows = await poll([moved42, renamed43]);

    expect(rows, hasLength(2));
    final after42 = rows.firstWhere((m) => m.id == row42.id);
    final after43 = rows.firstWhere((m) => m.id == row43.id);
    expect(after42.url, moved42.url);
    expect(after42.entryKey, moved42.entryKey);
    expect(after43.url, renamed43.url);
    expect(after43.entryKey, renamed43.entryKey);
    expect(rows.where((m) => m.isOrphaned), isEmpty);
  });

  test('a move the user makes before its row is patched is kept', () async {
    final first = await importAndEdit();
    final second = (await poll([
      _synology(42, original),
      _synology(43, original, size: 6000),
    ])).firstWhere((m) => m.id != first.id);
    // Lands on 42's dive lookup, after the poll read its rows and before it
    // patches 43.
    diveRepo.onNextLookup = () =>
        mediaRepo.reassignMediaToDive([second.id], 'd3');

    final later = original.add(const Duration(minutes: 5));
    final rows = await poll([
      _synology(42, later),
      _synology(43, later, size: 6000),
    ]);

    final row = rows.firstWhere((m) => m.id == second.id);
    expect(row.takenAt, later);
    expect(row.diveId, 'd3');
    expect(rows.firstWhere((m) => m.id == first.id).isFavorite, isTrue);
  });

  test('a key passed to an item its row cannot follow is given up', () async {
    // As above, but 43's entry now disagrees with its row on the pixel
    // size, so the row is not re-keyed: it is marked missing and the entry
    // imported, which the unique key index allows only once the row has
    // given its key up.
    final shared = original.add(const Duration(minutes: 20));
    final imported = await poll([
      _synology(42, original),
      _synology(43, shared),
    ]);
    final row42 = imported.firstWhere((m) => m.url!.contains('id=42'));
    final row43 = imported.firstWhere((m) => m.url!.contains('id=43'));

    final moved42 = _synology(42, shared);
    final resized43 = _synology(
      43,
      shared,
      collides: true,
      width: 1000,
      height: 1000,
    );
    final rows = await poll([moved42, resized43]);

    expect(rows, hasLength(3));
    expect(rows.firstWhere((m) => m.id == row42.id).entryKey, moved42.entryKey);
    final old43 = rows.firstWhere((m) => m.id == row43.id);
    expect(old43.isOrphaned, isTrue);
    expect(old43.entryKey, isNot(moved42.entryKey));
    final new43 = rows.firstWhere((m) => m.id != row42.id && m.id != row43.id);
    expect(new43.entryKey, resized43.entryKey);
  });
}
