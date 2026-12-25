import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/media/data/parsers/manifest_entry.dart';
import 'package:submersion/features/media/data/parsers/manifest_format.dart';
import 'package:submersion/features/media/data/parsers/manifest_parse_result.dart';
import 'package:submersion/features/media/data/repositories/manifest_subscription_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/manifest_fetch_service.dart';
import 'package:submersion/features/media/data/services/network_fetch_pipeline.dart';
import 'package:submersion/features/media/data/services/subscription_poller.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/providers/manifest_tab_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/media/presentation/widgets/manifest_mode_panel.dart';
import 'package:submersion/features/media_store/data/media_deletion_coordinator.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';

import '../../../../helpers/l10n_test_helpers.dart';
import '../../../../helpers/mock_providers.dart'
    show MockCurrentDiverIdNotifier;

const _albumA = 'https://nas.example.com/mo/sharing/codeA';
const _albumB = 'https://nas.example.com/mo/sharing/codeB';
const _albumC = 'https://nas.example.com/mo/sharing/codeC';
final _shot = DateTime.utc(2024, 6, 1, 12);

ManifestEntry _entry(String album, int id) => ManifestEntry(
  entryKey: 'k$id',
  url: SynologyShareLink.tryParseShareUrl(
    album,
  )!.originalUri(id: id, cacheKey: '${id}_1').toString(),
  takenAt: _shot,
  mediaType: 'photo',
);

class _StubFetcher implements ManifestFetchService {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// Records what is imported.
class _FakePipeline implements NetworkFetchPipeline {
  final List<NetworkInsertRequest> inserted = [];

  @override
  Future<List<ResolvedNetworkMedia>> resolveManifestEntries(
    List<ManifestEntry> entries,
  ) async => [
    for (final e in entries)
      ResolvedNetworkMedia(uri: Uri.parse(e.url), entry: e),
  ];

  @override
  Future<List<String>> insertResolved(
    List<NetworkInsertRequest> requests, {
    String? subscriptionId,
  }) async {
    inserted.addAll(requests);
    return [for (var i = 0; i < requests.length; i++) 'm$i'];
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _FakePoller implements SubscriptionPoller {
  final List<({String url, String? except})> handOvers = [];

  @override
  Future<void> pollOtherAlbumsOnNas(
    String manifestUrl,
    DateTime now, {
    String? exceptSubscriptionId,
  }) async => handOvers.add((url: manifestUrl, except: exceptSubscriptionId));

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _RecordingCoordinator implements MediaDeletionCoordinator {
  final List<String> deleted = [];

  @override
  Future<void> deleteMultipleMedia(
    List<String> ids, {
    bool holdRemoteDelete = false,
    bool deferDrain = false,
  }) async => deleted.addAll(ids);

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _OneDiveRepo implements DiveRepository {
  @override
  Future<List<domain.Dive>> getDivesInRange(
    DateTime start,
    DateTime end, {
    String? diverId,
  }) async => [
    domain.Dive(
      id: 'd1',
      dateTime: _shot.subtract(const Duration(minutes: 10)),
      entryTime: _shot.subtract(const Duration(minutes: 10)),
      exitTime: _shot.add(const Duration(minutes: 40)),
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Seeded extends ManifestTabNotifier {
  _Seeded(ManifestTabState seed, {required super.fetchService}) {
    state = seed;
  }
}

/// Importing a shared Synology album next to another album of its NAS
/// (issue #5983).
void main() {
  late AppDatabase db;
  late _FakePipeline pipeline;
  late _FakePoller poller;
  late _RecordingCoordinator deletion;
  final subscriptions = ManifestSubscriptionRepository();

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    DatabaseService.instance.setTestDatabase(db);
    pipeline = _FakePipeline();
    poller = _FakePoller();
    deletion = _RecordingCoordinator();
    final at = _shot.millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('d1'),
            diveDateTime: Value(at),
            createdAt: Value(at),
            updatedAt: Value(at),
          ),
        );
    // Photo 1, left by album A, which the diver deleted.
    final a = await subscriptions.createSubscription(
      manifestUrl: _albumA,
      format: ManifestFormat.json,
    );
    final entry = _entry(_albumA, 1);
    await MediaRepository().createMedia(
      MediaItem(
        id: 'left',
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.manifestEntry,
        url: entry.url,
        entryKey: entry.entryKey,
        subscriptionId: a.id,
        diveId: 'd1',
        takenAt: _shot,
        createdAt: _shot,
        updatedAt: _shot,
      ),
    );
    await subscriptions.deleteById(a.id);
  });

  tearDown(() async {
    await db.close();
    DatabaseService.instance.resetForTesting();
  });

  /// Shows album B, which lists photos 1 and 2, and imports it.
  Future<void> import(
    WidgetTester tester, {
    required bool subscribe,
    required bool addAlbumPage,
  }) async {
    final fetcher = _StubFetcher();
    final tab = addAlbumPage ? synologyAddAlbumTabProvider : null;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          manifestFetchServiceProvider.overrideWithValue(fetcher),
          networkFetchPipelineProvider.overrideWithValue(pipeline),
          subscriptionPollerProvider.overrideWithValue(poller),
          mediaDeletionCoordinatorProvider.overrideWithValue(deletion),
          diveRepositoryProvider.overrideWithValue(_OneDiveRepo()),
          currentDiverIdProvider.overrideWith(
            (ref) => MockCurrentDiverIdNotifier(),
          ),
          (tab ?? manifestTabProvider).overrideWith(
            (ref) => _Seeded(
              ManifestTabShowingPreview(
                url: _albumB,
                subscribe: subscribe,
                result: ManifestParseResult(
                  format: ManifestFormat.json,
                  entries: [_entry(_albumB, 1), _entry(_albumB, 2)],
                ),
              ),
              fetchService: fetcher,
            ),
          ),
        ],
        child: localizedMaterialApp(
          home: Scaffold(
            body: ManifestModePanel(
              tabProvider: tab,
              alwaysSubscribe: addAlbumPage,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Import 2'));
    // Not settled: that would run the snackbar's dismissal to the end.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<MediaItem> left() async =>
      (await MediaRepository().getMediaById('left'))!;

  testWidgets('a one-off import brings in what a subscription would have '
      'taken over', (tester) async {
    await import(tester, subscribe: false, addAlbumPage: false);

    expect(pipeline.inserted, hasLength(2));
    expect(find.textContaining('Linked 2 new photos'), findsOneWidget);
    expect((await left()).url, _entry(_albumA, 1).url);
  });

  testWidgets('Undo after Add album removes the album too, and asks the '
      'others for the photos it took over', (tester) async {
    await import(tester, subscribe: true, addAlbumPage: true);

    expect(pipeline.inserted, hasLength(1));
    expect(find.textContaining('took over 1'), findsOneWidget);
    final sub = (await subscriptions.findByManifestUrl(_albumB))!;
    expect((await left()).subscriptionId, sub.id);

    tester.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();
    await tester.pumpAndSettle();

    expect(await subscriptions.findByManifestUrl(_albumB), isNull);
    expect(deletion.deleted, ['m0']);
    expect(poller.handOvers, [(url: _albumB, except: sub.id)]);
  });

  /// Album C, whose photo 2 is on the diver's dive as row 'theirs'.
  Future<String> otherAlbum({
    required bool isActive,
    bool missing = false,
  }) async {
    final c = await subscriptions.createSubscription(
      manifestUrl: _albumC,
      format: ManifestFormat.json,
      isActive: isActive,
    );
    final entry = _entry(_albumC, 2);
    await MediaRepository().createMedia(
      MediaItem(
        id: 'theirs',
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.manifestEntry,
        url: entry.url,
        entryKey: 'old-key',
        subscriptionId: c.id,
        diveId: 'd1',
        isOrphaned: missing,
        takenAt: _shot,
        createdAt: _shot,
        updatedAt: _shot,
      ),
    );
    return c.id;
  }

  Future<MediaItem> theirs() async =>
      (await MediaRepository().getMediaById('theirs'))!;

  Future<void> undo(WidgetTester tester) async {
    tester.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();
    await tester.pumpAndSettle();
  }

  testWidgets('Undo after Add album gives a paused album its photo back', (
    tester,
  ) async {
    final c = await otherAlbum(isActive: false);
    await import(tester, subscribe: true, addAlbumPage: true);
    expect((await theirs()).subscriptionId, isNot(c));
    expect((await theirs()).url, _entry(_albumB, 2).url);
    // What the diver adds meanwhile stays.
    await MediaRepository().updateMedia(
      (await theirs()).copyWith(caption: 'Frogfish'),
    );

    await undo(tester);

    final row = await theirs();
    expect(row.subscriptionId, c);
    expect(row.entryKey, 'old-key');
    expect(row.url, _entry(_albumC, 2).url);
    expect(row.isOrphaned, isFalse);
    expect(row.caption, 'Frogfish');
    expect(poller.handOvers, hasLength(1));
  });

  testWidgets('Undo after Add album marks a photo missing again that was '
      'missing before', (tester) async {
    final c = await otherAlbum(isActive: true, missing: true);
    await import(tester, subscribe: true, addAlbumPage: true);
    expect((await theirs()).isOrphaned, isFalse);

    await undo(tester);

    final row = await theirs();
    expect(row.subscriptionId, c);
    expect(row.isOrphaned, isTrue);
  });

  testWidgets('Undo leaves a photo that moved on to another album '
      'meanwhile', (tester) async {
    await otherAlbum(isActive: false);
    await import(tester, subscribe: true, addAlbumPage: true);
    await MediaRepository().adoptManifestEntries({'theirs': 'k9'}, 'elsewhere');

    await undo(tester);

    expect((await theirs()).subscriptionId, 'elsewhere');
    expect((await theirs()).entryKey, 'k9');
  });

  testWidgets('Undo leaves a photo whose old place was filled '
      'meanwhile', (tester) async {
    final c = await otherAlbum(isActive: false);
    await import(tester, subscribe: true, addAlbumPage: true);
    final taken = await theirs();
    await MediaRepository().createMedia(
      taken.copyWith(id: 'again', subscriptionId: c, entryKey: 'old-key'),
    );

    await undo(tester);

    expect((await theirs()).subscriptionId, taken.subscriptionId);
  });

  testWidgets('Undo after adding a paused album again pauses it again', (
    tester,
  ) async {
    final paused = await subscriptions.createSubscription(
      manifestUrl: _albumB,
      format: ManifestFormat.json,
      isActive: false,
    );
    await import(tester, subscribe: true, addAlbumPage: true);
    expect((await subscriptions.getById(paused.id))!.isActive, isTrue);

    tester.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();
    await tester.pumpAndSettle();

    expect((await subscriptions.getById(paused.id))!.isActive, isFalse);
    expect(deletion.deleted, ['m0']);
    expect(poller.handOvers, [(url: _albumB, except: paused.id)]);
  });

  testWidgets('Undo after adding an album that was on leaves it on', (
    tester,
  ) async {
    final on = await subscriptions.createSubscription(
      manifestUrl: _albumB,
      format: ManifestFormat.json,
    );
    await import(tester, subscribe: true, addAlbumPage: true);

    tester.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();
    await tester.pumpAndSettle();

    expect((await subscriptions.getById(on.id))!.isActive, isTrue);
    expect(deletion.deleted, ['m0']);
    expect(poller.handOvers, isEmpty);
  });

  testWidgets('Undo in the photo picker keeps an album the diver chose to '
      'subscribe to', (tester) async {
    await import(tester, subscribe: true, addAlbumPage: false);

    tester.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();
    await tester.pumpAndSettle();

    expect(await subscriptions.findByManifestUrl(_albumB), isNotNull);
    expect(deletion.deleted, ['m0']);
    expect(poller.handOvers, isEmpty);
  });
}
