// Adapted from plan `docs/design/plans/2026-04-28-media-source-extension-phase3b.md`
// Task 11. The plan's outlined test sketch points at six scenarios; each is
// implemented end-to-end here against a real in-memory `AppDatabase`, real
// `MediaRepository` / `ManifestSubscriptionRepository`, a real
// `NetworkFetchPipeline` with a stub `UrlMetadataExtractor`, and a fake
// `ManifestFetchService` that returns scripted outcomes per URL. This
// follows the pattern set by `network_fetch_pipeline_test.dart` (real DB +
// stub extractor) and `trip_media_scanner_test.dart` (hand-rolled fakes
// rather than Mockito) — both pre-existing in this codebase.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/media/data/parsers/manifest_entry.dart';
import 'package:submersion/features/media/data/parsers/manifest_format.dart';
import 'package:submersion/features/media/data/parsers/manifest_parse_result.dart';
import 'package:submersion/features/media/data/repositories/manifest_subscription_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/dive_link_matcher.dart';
import 'package:submersion/features/media/data/services/manifest_fetch_service.dart';
import 'package:submersion/features/media/data/services/network_fetch_pipeline.dart';
import 'package:submersion/features/media/data/services/subscription_poller.dart';
import 'package:submersion/features/media/data/services/url_metadata_extractor.dart';

import '../../../../helpers/global_test_defaults.dart';

/// `ManifestFetchService` subclass that returns scripted outcomes per URL.
/// The base class wants an `http.Client` and a `ManifestCredentialsLookup`
/// even though we override `fetch` end-to-end and never touch them, so we
/// pass a throwing client and an empty credentials lookup.
class _StaticFetcher extends ManifestFetchService {
  _StaticFetcher(this._outcomes)
    : super(client: _ThrowingClient(), credentials: _NoopCreds());

  final Map<String, ManifestFetchOutcome> _outcomes;

  /// Track every fetch call so tests can assert on header forwarding.
  final List<_FetchCall> calls = [];

  @override
  Future<ManifestFetchOutcome> fetch(
    Uri url, {
    ManifestFormat? formatOverride,
    String? ifNoneMatch,
    String? ifModifiedSince,
  }) async {
    calls.add(
      _FetchCall(
        url: url,
        ifNoneMatch: ifNoneMatch,
        ifModifiedSince: ifModifiedSince,
        formatOverride: formatOverride,
      ),
    );
    final outcome = _outcomes[url.toString()];
    if (outcome == null) {
      return const ManifestFetchFailure(message: 'no fixture');
    }
    return outcome;
  }
}

/// [_StaticFetcher] whose answers wait for [_release], so a test can hold a
/// poll in flight.
class _GatedFetcher extends _StaticFetcher {
  _GatedFetcher(this._release, super.outcomes);

  final Future<void> _release;

  @override
  Future<ManifestFetchOutcome> fetch(
    Uri url, {
    ManifestFormat? formatOverride,
    String? ifNoneMatch,
    String? ifModifiedSince,
  }) async {
    final outcome = super.fetch(
      url,
      formatOverride: formatOverride,
      ifNoneMatch: ifNoneMatch,
      ifModifiedSince: ifModifiedSince,
    );
    await _release;
    return outcome;
  }
}

/// Records the inputs of a single `fetch` invocation for later assertion.
class _FetchCall {
  _FetchCall({
    required this.url,
    required this.ifNoneMatch,
    required this.ifModifiedSince,
    required this.formatOverride,
  });

  final Uri url;
  final String? ifNoneMatch;
  final String? ifModifiedSince;
  final ManifestFormat? formatOverride;
}

/// `ManifestFetchService` requires a non-null `http.Client`; this client
/// throws if anything ever calls it, which would indicate the override
/// above is being bypassed.
class _ThrowingClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    throw StateError('HTTP client should not be called in unit tests');
  }
}

class _NoopCreds implements ManifestCredentialsLookup {
  @override
  Future<Map<String, String>> headersFor(Uri uri) async => const {};
}

/// Stub extractor that returns "no result for this URL" for everything.
/// The pipeline's manifest path skips extraction whenever the manifest
/// fully prefills metadata, so every entry in these tests carries
/// width/height/lat/lon/takenAt to keep the extractor cold.
class _NoExtractExtractor implements UrlMetadataExtractor {
  @override
  Future<UrlExtractionResult> extract(Uri uri) async {
    throw StateError(
      'Extractor should not be called when manifest is prefilled',
    );
  }
}

/// Build a fully prefilled `ManifestEntry` so the pipeline's manifest path
/// skips network extraction entirely.
ManifestEntry _entry(String key, String url, {DateTime? takenAt}) {
  return ManifestEntry(
    entryKey: key,
    url: url,
    takenAt: takenAt ?? DateTime.utc(2024, 6, 1, 12, 0, 0),
    latitude: 1.0,
    longitude: 2.0,
    width: 800,
    height: 600,
    caption: 'cap',
  );
}

ManifestParseResult _parsed(List<ManifestEntry> entries) =>
    ManifestParseResult(format: ManifestFormat.json, entries: entries);

/// Serves a fixed candidate list to [DiveLinkMatcher], so a test controls
/// which dive (if any) an entry's timestamp lands on.
class _FakeDiveRepo implements DiveRepository {
  _FakeDiveRepo(this.dives);
  final List<domain.Dive> dives;
  String? lastDiverId;

  @override
  Future<List<domain.Dive>> getDivesInRange(
    DateTime start,
    DateTime end, {
    String? diverId,
  }) async {
    lastDiverId = diverId;
    return dives;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

domain.Dive _dive(String id, DateTime start) => domain.Dive(
  id: id,
  dateTime: start,
  entryTime: start,
  exitTime: start.add(const Duration(minutes: 50)),
);

void main() {
  late AppDatabase db;
  late ManifestSubscriptionRepository subscriptions;
  late MediaRepository mediaRepo;
  late NetworkFetchPipeline pipeline;
  late DiveLinkMatcher matcher;
  late _FakeDiveRepo diveRepo;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    DatabaseService.instance.setTestDatabase(db);
    subscriptions = ManifestSubscriptionRepository();
    mediaRepo = MediaRepository();
    pipeline = NetworkFetchPipeline(db: db, extractor: _NoExtractExtractor());
    // Every fixture entry is taken at 2024-06-01 12:00 UTC; this dive's
    // window covers it, so the unattended poll has a confident match. The
    // FK on media.dive_id needs the row to exist for real.
    const epoch = 1717200000000;
    await db
        .into(db.dives)
        .insert(
          const DivesCompanion(
            id: Value('d1'),
            diveDateTime: Value(epoch),
            createdAt: Value(epoch),
            updatedAt: Value(epoch),
          ),
        );
    diveRepo = _FakeDiveRepo([_dive('d1', DateTime.utc(2024, 6, 1, 11, 50))]);
    matcher = DiveLinkMatcher(diveRepository: diveRepo);
  });

  tearDown(() async {
    await db.close();
    DatabaseService.instance.resetForTesting();
  });

  test('success: new entries are inserted and queued in pipeline', () async {
    final sub = await subscriptions.createSubscription(
      manifestUrl: 'https://feed.example.com/m.json',
      format: ManifestFormat.json,
      pollIntervalSeconds: 3600,
    );
    final fetcher = _StaticFetcher({
      'https://feed.example.com/m.json': ManifestFetchSuccess(
        parsed: _parsed([
          _entry('k1', 'https://feed.example.com/photo1.jpg'),
          _entry('k2', 'https://feed.example.com/photo2.jpg'),
        ]),
        etag: 'W/"abc"',
        lastModified: 'Sat, 12 Apr 2024 14:00:00 GMT',
      ),
    });
    final poller = SubscriptionPoller(
      subscriptions: subscriptions,
      mediaRepo: mediaRepo,
      fetchService: fetcher,
      pipeline: pipeline,
      diveLinkMatcher: matcher,
      activeDiverId: () => 'diver-42',
    );

    final now = DateTime.utc(2024, 4, 27, 10, 0, 0);
    final visited = await poller.pollAllDue(now);

    expect(visited, 1);
    final rows = await mediaRepo.getAllBySubscription(sub.id);
    expect(rows, hasLength(2));
    final keys = rows.map((m) => m.entryKey).toSet();
    expect(keys, {'k1', 'k2'});
    // Spot-check: rows have manifest-supplied scalars and the right
    // sourceType.
    final k1 = rows.firstWhere((m) => m.entryKey == 'k1');
    expect(k1.subscriptionId, sub.id);
    expect(k1.url, 'https://feed.example.com/photo1.jpg');
    expect(k1.latitude, 1.0);
    expect(k1.width, 800);
    expect(k1.isOrphaned, isFalse);
    // Unattended polling links at insert; a row with no dive never lands.
    expect(rows.every((r) => r.diveId == 'd1'), isTrue);
    // Matching is scoped to the active diver, so a multi-diver database
    // never hands a subscription photo to someone else's dive.
    expect(diveRepo.lastDiverId, 'diver-42');

    // recordPollSuccess should have written ETag + bumped nextPollAt.
    final after = await subscriptions.getById(sub.id);
    expect(after!.lastEtag, 'W/"abc"');
    expect(after.lastModified, 'Sat, 12 Apr 2024 14:00:00 GMT');
    expect(after.nextPollAt, isNotNull);
    expect(after.nextPollAt!.difference(now), const Duration(seconds: 3600));
    expect(after.lastError, isNull);

    // The fetch call should have forwarded the subscription's format
    // override but no conditional headers (no prior ETag yet).
    expect(fetcher.calls, hasLength(1));
    expect(fetcher.calls.single.formatOverride, ManifestFormat.json);
    expect(fetcher.calls.single.ifNoneMatch, isNull);
    expect(fetcher.calls.single.ifModifiedSince, isNull);
  });

  test('a poll already running is joined, not run a second time', () async {
    final sub = await subscriptions.createSubscription(
      manifestUrl: 'https://feed.example.com/m.json',
      format: ManifestFormat.json,
    );
    final release = Completer<void>();
    final fetcher = _GatedFetcher(release.future, {
      'https://feed.example.com/m.json': ManifestFetchSuccess(
        parsed: _parsed([_entry('k1', 'https://feed.example.com/photo1.jpg')]),
      ),
    });
    SubscriptionPoller poller() => SubscriptionPoller(
      subscriptions: subscriptions,
      mediaRepo: mediaRepo,
      fetchService: fetcher,
      pipeline: pipeline,
      diveLinkMatcher: matcher,
    );
    final now = DateTime.utc(2024, 4, 27, 10);

    // The scheduler's cycle and a Poll now on a second poller (a provider
    // rebuild makes a new one) reach the same subscription together.
    final cycle = poller().pollAllDue(now);
    final manual = poller().pollNow(sub.id, now);
    await pumpEventQueue();
    release.complete();
    await Future.wait([cycle, manual]);

    expect(fetcher.calls, hasLength(1));
    expect(await mediaRepo.getAllBySubscription(sub.id), hasLength(1));
    expect((await subscriptions.getById(sub.id))!.lastError, isNull);
  });

  test('demo mode polls nothing on the timer', () async {
    await subscriptions.createSubscription(
      manifestUrl: 'https://feed.example.com/m.json',
      format: ManifestFormat.json,
    );
    final fetcher = _StaticFetcher({});
    DemoModeGate.instance.markActive(true);
    addTearDown(() => DemoModeGate.instance.markActive(false));
    final visited = await SubscriptionPoller(
      subscriptions: subscriptions,
      mediaRepo: mediaRepo,
      fetchService: fetcher,
      pipeline: pipeline,
      diveLinkMatcher: matcher,
    ).pollAllDue(DateTime.utc(2024, 4, 27, 10));
    expect(visited, 0);
    expect(fetcher.calls, isEmpty);
  });

  test('a view-only browser polls nothing (issue #4165)', () async {
    await subscriptions.createSubscription(
      manifestUrl: 'https://feed.example.com/m.json',
      format: ManifestFormat.json,
    );
    final fetcher = _StaticFetcher({});
    ViewOnlyMode.instance.debugActive = true;
    addTearDown(applyGlobalTestDefaults);
    final visited = await SubscriptionPoller(
      subscriptions: subscriptions,
      mediaRepo: mediaRepo,
      fetchService: fetcher,
      pipeline: pipeline,
      diveLinkMatcher: matcher,
    ).pollAllDue(DateTime.utc(2024, 4, 27, 10));
    expect(visited, 0);
    expect(fetcher.calls, isEmpty);
  });

  test('a subscription that arrived by sync records its poll', () async {
    // Sync writes the synced row only; the per-device state row is missing.
    const id = 'synced-sub';
    await db
        .into(db.mediaSubscriptions)
        .insert(
          const MediaSubscriptionsCompanion(
            id: Value(id),
            manifestUrl: Value('https://feed.example.com/m.json'),
            format: Value('json'),
            createdAt: Value(0),
            updatedAt: Value(0),
          ),
        );
    final fetcher = _StaticFetcher({
      'https://feed.example.com/m.json': const ManifestFetchFailure(
        statusCode: 401,
        message: 'This share needs its password',
      ),
    });
    final now = DateTime.utc(2024, 4, 27, 10);
    await SubscriptionPoller(
      subscriptions: subscriptions,
      mediaRepo: mediaRepo,
      fetchService: fetcher,
      pipeline: pipeline,
      diveLinkMatcher: matcher,
    ).pollAllDue(now);

    final after = await subscriptions.getById(id);
    expect(after!.lastError, 'This share needs its password');
    expect(after.nextPollAt, isNotNull);
    // Recorded, so the next cycle waits out the backoff instead of polling
    // it again.
    expect(await subscriptions.listActiveDue(now), isEmpty);
  });

  test(
    'an entry with no confident dive is skipped and retried next poll',
    () async {
      final sub = await subscriptions.createSubscription(
        manifestUrl: 'https://feed.example.com/m.json',
        format: ManifestFormat.json,
        pollIntervalSeconds: 3600,
      );
      final unmatched = _entry(
        'k-far',
        'https://feed.example.com/far.jpg',
        takenAt: DateTime.utc(2024, 9, 1, 12),
      );
      final fetcher = _StaticFetcher({
        sub.manifestUrl: ManifestFetchSuccess(parsed: _parsed([unmatched])),
      });
      final poller = SubscriptionPoller(
        subscriptions: subscriptions,
        mediaRepo: mediaRepo,
        fetchService: fetcher,
        pipeline: pipeline,
        diveLinkMatcher: matcher,
      );

      await poller.pollNow(sub.id, DateTime.utc(2024, 9, 2));
      expect(await mediaRepo.getAllBySubscription(sub.id), isEmpty);

      // The dive gets logged later; the next poll picks the entry up.
      final later = SubscriptionPoller(
        subscriptions: subscriptions,
        mediaRepo: mediaRepo,
        fetchService: fetcher,
        pipeline: pipeline,
        diveLinkMatcher: DiveLinkMatcher(
          diveRepository: _FakeDiveRepo([
            _dive('d1', DateTime.utc(2024, 9, 1, 11, 50)),
          ]),
        ),
      );
      await later.pollNow(sub.id, DateTime.utc(2024, 9, 3));
      final rows = await mediaRepo.getAllBySubscription(sub.id);
      expect(rows.single.entryKey, 'k-far');
      expect(rows.single.diveId, 'd1');
    },
  );

  test('not-modified: 304 path bumps timestamps only', () async {
    final firstNow = DateTime.utc(2024, 4, 27, 10, 0, 0);
    final sub = await subscriptions.createSubscription(
      manifestUrl: 'https://feed.example.com/m.json',
      format: ManifestFormat.json,
      pollIntervalSeconds: 3600,
    );
    // Seed the subscription with a prior ETag + Last-Modified by
    // recording a successful poll first.
    await subscriptions.recordPollSuccess(
      sub.id,
      pollIntervalSeconds: 3600,
      etag: 'W/"abc"',
      lastModified: 'Sat, 12 Apr 2024 14:00:00 GMT',
      now: firstNow,
    );

    // Make the subscription due again so listActiveDue includes it.
    final secondNow = firstNow.add(const Duration(hours: 2));
    final fetcher = _StaticFetcher({
      'https://feed.example.com/m.json': const ManifestFetchNotModified(),
    });
    final poller = SubscriptionPoller(
      subscriptions: subscriptions,
      mediaRepo: mediaRepo,
      fetchService: fetcher,
      pipeline: pipeline,
      diveLinkMatcher: matcher,
    );

    final visited = await poller.pollAllDue(secondNow);

    expect(visited, 1);
    // No media inserted on a 304.
    final rows = await mediaRepo.getAllBySubscription(sub.id);
    expect(rows, isEmpty);

    // Conditional headers must have been forwarded from the seeded ETag.
    expect(fetcher.calls, hasLength(1));
    expect(fetcher.calls.single.ifNoneMatch, 'W/"abc"');
    expect(
      fetcher.calls.single.ifModifiedSince,
      'Sat, 12 Apr 2024 14:00:00 GMT',
    );

    // The bump moves nextPollAt forward but preserves the ETag for the
    // next conditional round.
    final after = await subscriptions.getById(sub.id);
    expect(after!.lastEtag, 'W/"abc"');
    expect(after.lastModified, 'Sat, 12 Apr 2024 14:00:00 GMT');
    expect(after.nextPollAt!.difference(secondNow), const Duration(hours: 1));
    expect(after.lastError, isNull);
  });

  test('failure: 500 records error and applies backoff', () async {
    final sub = await subscriptions.createSubscription(
      manifestUrl: 'https://feed.example.com/m.json',
      format: ManifestFormat.json,
      pollIntervalSeconds: 3600,
    );
    final fetcher = _StaticFetcher({
      'https://feed.example.com/m.json': const ManifestFetchFailure(
        statusCode: 500,
        message: 'HTTP 500',
      ),
    });
    final poller = SubscriptionPoller(
      subscriptions: subscriptions,
      mediaRepo: mediaRepo,
      fetchService: fetcher,
      pipeline: pipeline,
      diveLinkMatcher: matcher,
    );

    final now = DateTime.utc(2024, 4, 27, 10, 0, 0);
    final visited = await poller.pollAllDue(now);

    expect(visited, 1);
    // No media touched.
    final rows = await mediaRepo.getAllBySubscription(sub.id);
    expect(rows, isEmpty);

    // recordPollFailure should have written the message and doubled the
    // poll interval (capped at 24h, but 3600*2 = 7200 is well under that).
    final after = await subscriptions.getById(sub.id);
    expect(after!.lastError, 'HTTP 500');
    expect(after.lastErrorAt, isNotNull);
    expect(after.nextPollAt!.difference(now), const Duration(seconds: 7200));
  });

  test(
    'error isolation: one failing subscription does not block another',
    () async {
      final goodSub = await subscriptions.createSubscription(
        manifestUrl: 'https://good.example.com/m.json',
        format: ManifestFormat.json,
        pollIntervalSeconds: 3600,
      );
      final badSub = await subscriptions.createSubscription(
        manifestUrl: 'https://bad.example.com/m.json',
        format: ManifestFormat.json,
        pollIntervalSeconds: 3600,
      );
      // The bad URL has no fixture so `_StaticFetcher` returns 'no fixture'
      // failure; we still expect the good URL to be polled successfully.
      final fetcher = _StaticFetcher({
        'https://good.example.com/m.json': ManifestFetchSuccess(
          parsed: _parsed([_entry('g1', 'https://good.example.com/g1.jpg')]),
          etag: null,
          lastModified: null,
        ),
        // bad URL intentionally absent.
      });
      final poller = SubscriptionPoller(
        subscriptions: subscriptions,
        mediaRepo: mediaRepo,
        fetchService: fetcher,
        pipeline: pipeline,
        diveLinkMatcher: matcher,
      );

      final now = DateTime.utc(2024, 4, 27, 10, 0, 0);
      final visited = await poller.pollAllDue(now);

      expect(visited, 2);

      // Good subscription got its row.
      final goodRows = await mediaRepo.getAllBySubscription(goodSub.id);
      expect(goodRows, hasLength(1));
      expect(goodRows.single.entryKey, 'g1');
      final goodAfter = await subscriptions.getById(goodSub.id);
      expect(goodAfter!.lastError, isNull);

      // Bad subscription got an error recorded but no rows.
      final badRows = await mediaRepo.getAllBySubscription(badSub.id);
      expect(badRows, isEmpty);
      final badAfter = await subscriptions.getById(badSub.id);
      expect(badAfter!.lastError, 'no fixture');
      expect(badAfter.lastErrorAt, isNotNull);
    },
  );

  test('orphan: removed entries are flipped to isOrphaned=true', () async {
    final sub = await subscriptions.createSubscription(
      manifestUrl: 'https://feed.example.com/m.json',
      format: ManifestFormat.json,
      pollIntervalSeconds: 3600,
    );

    // First poll: two entries make it into the DB.
    final fetcher = _StaticFetcher({
      'https://feed.example.com/m.json': ManifestFetchSuccess(
        parsed: _parsed([
          _entry('k1', 'https://feed.example.com/p1.jpg'),
          _entry('k2', 'https://feed.example.com/p2.jpg'),
        ]),
        etag: null,
        lastModified: null,
      ),
    });
    final poller = SubscriptionPoller(
      subscriptions: subscriptions,
      mediaRepo: mediaRepo,
      fetchService: fetcher,
      pipeline: pipeline,
      diveLinkMatcher: matcher,
    );

    final t0 = DateTime.utc(2024, 4, 27, 10, 0, 0);
    await poller.pollAllDue(t0);
    expect(await mediaRepo.getAllBySubscription(sub.id), hasLength(2));

    // Second poll: only k1 still in the manifest. k2 should be orphaned.
    fetcher._outcomes['https://feed.example.com/m.json'] = ManifestFetchSuccess(
      parsed: _parsed([_entry('k1', 'https://feed.example.com/p1.jpg')]),
      etag: null,
      lastModified: null,
    );
    final t1 = t0.add(const Duration(hours: 2));
    await poller.pollAllDue(t1);

    final rows = await mediaRepo.getAllBySubscription(sub.id);
    expect(rows, hasLength(2)); // not deleted, just orphaned
    final k1 = rows.firstWhere((m) => m.entryKey == 'k1');
    final k2 = rows.firstWhere((m) => m.entryKey == 'k2');
    expect(k1.isOrphaned, isFalse);
    expect(k2.isOrphaned, isTrue);
  });

  test('a verifier orphaning mid-poll is not reversed', () async {
    // The window is between the poller reading its rows and writing them,
    // not during the manifest request: the read happens after the fetch.
    // A verifier landing in that window must not be reversed by a clear
    // decided from the snapshot taken just before it.
    final sub = await subscriptions.createSubscription(
      manifestUrl: 'https://feed.example.com/m.json',
      format: ManifestFormat.json,
      pollIntervalSeconds: 3600,
    );
    final fetcher = _StaticFetcher({
      'https://feed.example.com/m.json': ManifestFetchSuccess(
        parsed: _parsed([_entry('k1', 'https://feed.example.com/p1.jpg')]),
        etag: null,
        lastModified: null,
      ),
    });
    SubscriptionPoller pollerWith(MediaRepository repo) => SubscriptionPoller(
      subscriptions: subscriptions,
      mediaRepo: repo,
      fetchService: fetcher,
      pipeline: pipeline,
      diveLinkMatcher: matcher,
    );

    final t0 = DateTime.utc(2024, 4, 27, 10, 0, 0);
    await pollerWith(mediaRepo).pollAllDue(t0);
    expect(
      (await mediaRepo.getAllBySubscription(sub.id)).single.isOrphaned,
      isFalse,
    );

    await pollerWith(
      _OrphaningAfterRead(),
    ).pollAllDue(t0.add(const Duration(hours: 2)));

    expect(
      (await mediaRepo.getAllBySubscription(sub.id)).single.isOrphaned,
      isTrue,
      reason: "the verifier's newer verdict stands",
    );
  });

  test('a verifier re-confirming mid-poll is not reversed', () async {
    // The mirror of the case above. Here the snapshot ALREADY says
    // orphaned, so the clear is allowed to run and the flag guard cannot
    // help: the row the verifier leaves behind still carries the flag the
    // clear expects. Only the verification stamp says a fresher verdict
    // landed in between, and it is the better one, because the verifier
    // probed the object while the manifest merely lists it.
    final sub = await subscriptions.createSubscription(
      manifestUrl: 'https://feed.example.com/m.json',
      format: ManifestFormat.json,
      pollIntervalSeconds: 3600,
    );
    final fetcher = _StaticFetcher({
      'https://feed.example.com/m.json': ManifestFetchSuccess(
        parsed: _parsed([_entry('k1', 'https://feed.example.com/p1.jpg')]),
        etag: null,
        lastModified: null,
      ),
    });
    SubscriptionPoller pollerWith(MediaRepository repo) => SubscriptionPoller(
      subscriptions: subscriptions,
      mediaRepo: repo,
      fetchService: fetcher,
      pipeline: pipeline,
      diveLinkMatcher: matcher,
    );

    final t0 = DateTime.utc(2024, 4, 27, 10, 0, 0);
    await pollerWith(mediaRepo).pollAllDue(t0);
    final row = (await mediaRepo.getAllBySubscription(sub.id)).single;
    // An earlier manifest had dropped it, so the poller orphaned it.
    await mediaRepo.markOrphaned(row.id, true);

    await pollerWith(
      _ReverifyingAfterRead(),
    ).pollAllDue(t0.add(const Duration(hours: 2)));

    expect(
      (await mediaRepo.getAllBySubscription(sub.id)).single.isOrphaned,
      isTrue,
      reason: "the verifier's fresher probe stands over a listing",
    );
  });

  test('a clear still lands when no verifier intervened', () async {
    // The guard above must not strand a row: an ordinary reappearance,
    // with nothing racing it, still clears on the very next poll.
    final sub = await subscriptions.createSubscription(
      manifestUrl: 'https://feed.example.com/m.json',
      format: ManifestFormat.json,
      pollIntervalSeconds: 3600,
    );
    final poller = SubscriptionPoller(
      subscriptions: subscriptions,
      mediaRepo: mediaRepo,
      fetchService: _StaticFetcher({
        'https://feed.example.com/m.json': ManifestFetchSuccess(
          parsed: _parsed([_entry('k1', 'https://feed.example.com/p1.jpg')]),
          etag: null,
          lastModified: null,
        ),
      }),
      pipeline: pipeline,
      diveLinkMatcher: matcher,
    );

    final t0 = DateTime.utc(2024, 4, 27, 10, 0, 0);
    await poller.pollAllDue(t0);
    final row = (await mediaRepo.getAllBySubscription(sub.id)).single;
    // Orphaned with a verification date already on the row, so the clear
    // compares against a real stamp rather than a null one.
    await mediaRepo.stampVerification(
      row.id,
      verifiedAt: DateTime.utc(2024, 4, 27, 10, 30),
      isOrphaned: true,
    );

    await poller.pollAllDue(t0.add(const Duration(hours: 2)));

    expect(
      (await mediaRepo.getAllBySubscription(sub.id)).single.isOrphaned,
      isFalse,
    );
  });

  test('change: existing rows are patched when fields change', () async {
    final sub = await subscriptions.createSubscription(
      manifestUrl: 'https://feed.example.com/m.json',
      format: ManifestFormat.json,
      pollIntervalSeconds: 3600,
    );

    // First poll seeds k1 with caption='cap'.
    final fetcher = _StaticFetcher({
      'https://feed.example.com/m.json': ManifestFetchSuccess(
        parsed: _parsed([_entry('k1', 'https://feed.example.com/p1.jpg')]),
        etag: null,
        lastModified: null,
      ),
    });
    final poller = SubscriptionPoller(
      subscriptions: subscriptions,
      mediaRepo: mediaRepo,
      fetchService: fetcher,
      pipeline: pipeline,
      diveLinkMatcher: matcher,
    );

    final t0 = DateTime.utc(2024, 4, 27, 10, 0, 0);
    await poller.pollAllDue(t0);

    final firstRow = (await mediaRepo.getAllBySubscription(sub.id)).single;
    expect(firstRow.caption, 'cap');

    // Second poll: same entryKey, different caption + width.
    fetcher._outcomes['https://feed.example.com/m.json'] = ManifestFetchSuccess(
      parsed: _parsed([
        ManifestEntry(
          entryKey: 'k1',
          url: 'https://feed.example.com/p1.jpg',
          takenAt: DateTime.utc(2024, 6, 1, 12, 0, 0),
          latitude: 1.0,
          longitude: 2.0,
          width: 1600,
          height: 1200,
          caption: 'updated',
        ),
      ]),
      etag: null,
      lastModified: null,
    );
    final t1 = t0.add(const Duration(hours: 2));
    await poller.pollAllDue(t1);

    // Still only one row (no duplicate insert), but it's been patched.
    final rows = await mediaRepo.getAllBySubscription(sub.id);
    expect(rows, hasLength(1));
    expect(rows.single.caption, 'updated');
    expect(rows.single.width, 1600);
    expect(rows.single.height, 1200);
    // ID is preserved across the patch.
    expect(rows.single.id, firstRow.id);
  });

  test('a missing file name is filled in, a known one kept', () async {
    final sub = await subscriptions.createSubscription(
      manifestUrl: 'https://feed.example.com/m.json',
      format: ManifestFormat.json,
      pollIntervalSeconds: 3600,
    );
    final fetcher = _StaticFetcher({
      'https://feed.example.com/m.json': ManifestFetchSuccess(
        parsed: _parsed([_entry('k1', 'https://feed.example.com/p1.jpg')]),
        etag: null,
        lastModified: null,
      ),
    });
    final poller = SubscriptionPoller(
      subscriptions: subscriptions,
      mediaRepo: mediaRepo,
      fetchService: fetcher,
      pipeline: pipeline,
      diveLinkMatcher: matcher,
    );
    final t0 = DateTime.utc(2024, 4, 27, 10, 0, 0);
    await poller.pollAllDue(t0);
    expect(
      (await mediaRepo.getAllBySubscription(sub.id)).single.originalFilename,
      isNull,
    );

    ManifestFetchSuccess named(String name) => ManifestFetchSuccess(
      parsed: _parsed([
        ManifestEntry(
          entryKey: 'k1',
          url: 'https://feed.example.com/p1.jpg',
          takenAt: DateTime.utc(2024, 6, 1, 12, 0, 0),
          latitude: 1.0,
          longitude: 2.0,
          width: 800,
          height: 600,
          caption: 'cap',
          filename: name,
        ),
      ]),
      etag: null,
      lastModified: null,
    );

    fetcher._outcomes['https://feed.example.com/m.json'] = named('P1.JPG');
    await poller.pollAllDue(t0.add(const Duration(hours: 2)));
    expect(
      (await mediaRepo.getAllBySubscription(sub.id)).single.originalFilename,
      'P1.JPG',
    );

    // A rename at the source does not overwrite the stored name.
    fetcher._outcomes['https://feed.example.com/m.json'] = named('renamed.jpg');
    await poller.pollAllDue(t0.add(const Duration(hours: 4)));
    expect(
      (await mediaRepo.getAllBySubscription(sub.id)).single.originalFilename,
      'P1.JPG',
    );
  });

  test('rows a deleted subscription left behind are taken over, not imported '
      'again', () async {
    const feed = 'https://feed.example.com/m.json';
    final fetcher = _StaticFetcher({
      feed: ManifestFetchSuccess(
        parsed: _parsed([
          _entry('k1', 'https://feed.example.com/photo1.jpg'),
          _entry('k2', 'https://feed.example.com/photo2.jpg'),
        ]),
      ),
    });
    SubscriptionPoller pollerFor() => SubscriptionPoller(
      subscriptions: subscriptions,
      mediaRepo: mediaRepo,
      fetchService: fetcher,
      pipeline: pipeline,
      diveLinkMatcher: matcher,
    );
    final first = await subscriptions.createSubscription(
      manifestUrl: feed,
      format: ManifestFormat.json,
    );
    await pollerFor().pollNow(first.id, DateTime.utc(2024, 4, 27, 10));
    final before = await mediaRepo.getAllBySubscription(first.id);
    expect(before, hasLength(2));
    // The old subscription had marked one row missing.
    await mediaRepo.markOrphaned(before.first.id, true);

    // Deleting a subscription keeps its rows; subscribing again finds them.
    await subscriptions.deleteById(first.id);
    final second = await subscriptions.createSubscription(
      manifestUrl: feed,
      format: ManifestFormat.json,
    );
    await pollerFor().pollNow(second.id, DateTime.utc(2024, 4, 28, 10));

    final after = await mediaRepo.getAllBySubscription(second.id);
    expect(after.map((m) => m.id).toSet(), before.map((m) => m.id).toSet());
    expect(after.map((m) => m.entryKey).toSet(), {'k1', 'k2'});
    expect(after.every((m) => m.diveId == 'd1'), isTrue);
    expect(after.every((m) => !m.isOrphaned), isTrue);
    final all = await mediaRepo.getAllBySourceType(
      MediaSourceType.manifestEntry,
    );
    expect(all, hasLength(2));
  });

  group('naming a shared album', () {
    const share = 'https://nas.example.com:5001/mo/sharing/code1';

    Future<ManifestSubscription?> pollOnce(
      String url, {
      String? displayName,
      String? title = 'Dives',
    }) async {
      final poller = SubscriptionPoller(
        subscriptions: subscriptions,
        mediaRepo: mediaRepo,
        fetchService: _StaticFetcher({
          url: ManifestFetchSuccess(
            parsed: ManifestParseResult(
              format: ManifestFormat.json,
              title: title,
              entries: [_entry('k1', 'https://nas.example.com/p1.jpg')],
            ),
          ),
        }),
        pipeline: pipeline,
        diveLinkMatcher: matcher,
      );
      final sub = await subscriptions.createSubscription(
        manifestUrl: url,
        format: ManifestFormat.json,
        displayName: displayName,
      );
      await poller.pollNow(sub.id, DateTime.utc(2024, 4, 27, 10));
      return subscriptions.getById(sub.id);
    }

    test('an unnamed share takes the album name', () async {
      expect((await pollOnce(share))!.displayName, 'Dives');
    });

    test('a name the user gave is kept', () async {
      final sub = await pollOnce(share, displayName: 'Mine');
      expect(sub!.displayName, 'Mine');
    });

    test('a feed is not renamed', () async {
      final sub = await pollOnce('https://feed.example.com/m.json');
      expect(sub!.displayName, isNull);
    });

    test('no title, no name', () async {
      expect((await pollOnce(share, title: null))!.displayName, isNull);
    });
  });

  test('a feed that suddenly lists nothing marks nothing missing', () async {
    const feed = 'https://feed.example.com/m.json';
    final outcomes = <String, ManifestFetchOutcome>{
      feed: ManifestFetchSuccess(
        parsed: _parsed([_entry('k1', 'https://feed.example.com/photo1.jpg')]),
      ),
    };
    final fetcher = _StaticFetcher(outcomes);
    final poller = SubscriptionPoller(
      subscriptions: subscriptions,
      mediaRepo: mediaRepo,
      fetchService: fetcher,
      pipeline: pipeline,
      diveLinkMatcher: matcher,
    );
    final sub = await subscriptions.createSubscription(
      manifestUrl: feed,
      format: ManifestFormat.json,
    );
    await poller.pollNow(sub.id, DateTime.utc(2024, 4, 27, 10));
    expect(await mediaRepo.getAllBySubscription(sub.id), hasLength(1));

    outcomes[feed] = ManifestFetchSuccess(parsed: _parsed(const []));
    await poller.pollNow(sub.id, DateTime.utc(2024, 4, 28, 10));

    final rows = await mediaRepo.getAllBySubscription(sub.id);
    expect(rows.single.isOrphaned, isFalse);
    final after = await subscriptions.getById(sub.id);
    expect(after!.lastError, contains('listed no entries'));
  });

  test('an empty feed with nothing imported is a normal poll', () async {
    const feed = 'https://feed.example.com/m.json';
    final poller = SubscriptionPoller(
      subscriptions: subscriptions,
      mediaRepo: mediaRepo,
      fetchService: _StaticFetcher({
        feed: ManifestFetchSuccess(parsed: _parsed(const [])),
      }),
      pipeline: pipeline,
      diveLinkMatcher: matcher,
    );
    final sub = await subscriptions.createSubscription(
      manifestUrl: feed,
      format: ManifestFormat.json,
    );
    await poller.pollNow(sub.id, DateTime.utc(2024, 4, 27, 10));
    final after = await subscriptions.getById(sub.id);
    expect(after!.lastError, isNull);
    expect(after.lastPolledAt, isNotNull);
  });

  test('rows of a live subscription are never taken over', () async {
    const feed = 'https://feed.example.com/m.json';
    final fetcher = _StaticFetcher({
      feed: ManifestFetchSuccess(
        parsed: _parsed([_entry('k1', 'https://feed.example.com/photo1.jpg')]),
      ),
    });
    SubscriptionPoller pollerFor() => SubscriptionPoller(
      subscriptions: subscriptions,
      mediaRepo: mediaRepo,
      fetchService: fetcher,
      pipeline: pipeline,
      diveLinkMatcher: matcher,
    );
    final first = await subscriptions.createSubscription(
      manifestUrl: feed,
      format: ManifestFormat.json,
    );
    final second = await subscriptions.createSubscription(
      manifestUrl: feed,
      format: ManifestFormat.json,
    );
    await pollerFor().pollNow(first.id, DateTime.utc(2024, 4, 27, 10));
    await pollerFor().pollNow(second.id, DateTime.utc(2024, 4, 27, 10));

    expect(await mediaRepo.getAllBySubscription(first.id), hasLength(1));
    expect(await mediaRepo.getAllBySubscription(second.id), hasLength(1));
  });
}

/// Re-confirms an ALREADY orphaned row immediately after the poller has
/// read its snapshot. The flag does not move, so the only trace the verifier
/// leaves is a newer verification date: exactly what the clear has to
/// compare against, because the flag still reads as the snapshot saw it.
class _ReverifyingAfterRead extends MediaRepository {
  bool _done = false;

  @override
  Future<List<MediaItem>> getAllBySubscription(String subscriptionId) async {
    final rows = await super.getAllBySubscription(subscriptionId);
    if (!_done && rows.isNotEmpty) {
      _done = true;
      await stampVerification(
        rows.first.id,
        verifiedAt: DateTime.utc(2024, 4, 27, 11),
        isOrphaned: true,
      );
    }
    return rows;
  }
}

/// Flips the row to orphaned immediately after the poller has read its
/// snapshot, which is the window a clear decided from that snapshot would
/// reverse.
class _OrphaningAfterRead extends MediaRepository {
  bool _done = false;

  @override
  Future<List<MediaItem>> getAllBySubscription(String subscriptionId) async {
    final rows = await super.getAllBySubscription(subscriptionId);
    if (!_done && rows.isNotEmpty) {
      _done = true;
      await markOrphaned(rows.first.id, true);
    }
    return rows;
  }
}
