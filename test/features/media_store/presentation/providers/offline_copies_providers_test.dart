import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/media_store/offline_copies_policies.dart';
import 'package:submersion/features/media/data/resolvers/media_store_resolver.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/data/kept_copy_failures_repository.dart';
import 'package:submersion/features/media_store/data/kept_copy_store.dart';
import 'package:submersion/features/media_store/data/offline_copies_keeper.dart';
import 'package:submersion/features/media_store/data/offline_copies_summary_loader.dart';
import 'package:submersion/features/media_store/data/offline_copies_triggers.dart';
import 'package:submersion/features/media_store/data/offline_copy_candidates.dart';
import 'package:submersion/features/media_store/presentation/providers/kept_copies_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/offline_copies_providers.dart';

import '../../../../helpers/in_memory_media_object_store.dart';
import '../../../../helpers/test_database.dart';

/// Policies whose device storage cannot be read.
class _BrokenPolicies extends OfflineCopiesPolicies {
  @override
  Future<bool> keepVideos() => Future.error(StateError('no prefs'));
}

/// Records what the providers ask of the keeper.
class _FakeKeeper implements OfflineCopiesKeeper {
  final calls = <String>[];

  @override
  Future<void> reconcile() async => calls.add('reconcile');

  @override
  void cancelCurrent() => calls.add('cancel');

  @override
  Future<void> removeType(MediaType type) async =>
      calls.add('remove ${type.name}');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('OfflineCopiesTriggers', () {
    test('a burst of library changes reconciles once, 2 s after the last', () {
      fakeAsync((async) {
        final library = StreamController<void>.broadcast();
        final network = StreamController<Object?>.broadcast();
        var reconciles = 0;
        final triggers = OfflineCopiesTriggers(
          libraryChanges: library.stream,
          networkChanges: network.stream,
          reconcile: () => reconciles++,
        );

        for (var i = 0; i < 5; i++) {
          library.add(null);
          async.elapse(const Duration(milliseconds: 500));
        }
        expect(reconciles, 0);

        async.elapse(const Duration(seconds: 2));
        expect(reconciles, 1);

        network.add('wifi');
        async.flushMicrotasks();
        expect(reconciles, 2);

        triggers.dispose();
        library.add(null);
        async.elapse(const Duration(seconds: 5));
        expect(reconciles, 2);
      });
    });

    test('an error on either stream is not left uncaught', () async {
      final library = StreamController<void>.broadcast();
      final network = StreamController<Object?>.broadcast();
      final triggers = OfflineCopiesTriggers(
        libraryChanges: library.stream,
        networkChanges: network.stream,
        reconcile: () {},
      );
      addTearDown(triggers.dispose);

      network.addError(StateError('no NetworkManager'));
      library.addError(StateError('closed'));
      await pumpEventQueue();
    });
  });

  group('providers', () {
    late _FakeKeeper keeper;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      keeper = _FakeKeeper();
    });

    ProviderContainer container({
      Future<MediaStoreRuntime?> Function()? runtime,
    }) {
      final c = ProviderContainer(
        overrides: [
          offlineCopiesPoliciesProvider.overrideWithValue(
            OfflineCopiesPolicies(prefs: prefs),
          ),
          offlineCopiesKeeperProvider.overrideWith((ref) async => keeper),
          mediaStoreRuntimeProvider.overrideWith(
            (ref) => runtime?.call() ?? Future.value(null),
          ),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    Future<void> loaded(ProviderContainer c) async {
      c.listen(offlineCopiesSettingsProvider, (_, _) {});
      for (var i = 0; i < 20; i++) {
        if (c.read(offlineCopiesSettingsProvider) != null) return;
        await pumpEventQueue();
      }
      fail('settings never loaded');
    }

    test('settings load from the device and start off', () async {
      final c = container();
      await loaded(c);

      expect(c.read(offlineCopiesSettingsProvider), (
        videos: false,
        photos: false,
        cellular: false,
      ));
    });

    test('settings that cannot be read load as all off', () async {
      final c = ProviderContainer(
        overrides: [
          offlineCopiesPoliciesProvider.overrideWithValue(_BrokenPolicies()),
          offlineCopiesKeeperProvider.overrideWith((ref) async => keeper),
        ],
      );
      addTearDown(c.dispose);
      await loaded(c);

      expect(c.read(offlineCopiesSettingsProvider), (
        videos: false,
        photos: false,
        cellular: false,
      ));
    });

    test('turning videos on saves it and reconciles', () async {
      final c = container();
      await loaded(c);

      await c.read(offlineCopiesSettingsProvider.notifier).setVideos(true);

      expect(prefs.getBool('media_keep_videos'), isTrue);
      expect(c.read(offlineCopiesSettingsProvider)!.videos, isTrue);
      expect(keeper.calls, ['reconcile']);
    });

    test('turning a switch off stops the download first', () async {
      await prefs.setBool('media_keep_photos', true);
      final c = container();
      await loaded(c);

      await c.read(offlineCopiesSettingsProvider.notifier).setPhotos(false);

      expect(keeper.calls.first, 'cancel');
      expect(prefs.getBool('media_keep_photos'), isFalse);
    });

    test(
      'the store becoming available reconciles while a switch is on',
      () async {
        await prefs.setBool('media_keep_videos', true);
        final runtime = Completer<MediaStoreRuntime?>();
        final c = container(runtime: () => runtime.future);
        await loaded(c);
        c.listen(offlineCopiesRuntimeWatchProvider, (_, _) {});
        await pumpEventQueue();
        keeper.calls.clear();

        final store = InMemoryMediaObjectStore();
        runtime.complete(
          MediaStoreRuntime(
            storeId: 's',
            store: store,
            resolver: MediaStoreResolver.inMemory(store: store),
          ),
        );
        await pumpEventQueue();

        expect(keeper.calls, contains('reconcile'));
      },
    );

    test('the triggers listen only while a switch is on', () async {
      final library = StreamController<void>.broadcast();
      final network = StreamController<Object?>.broadcast();
      addTearDown(library.close);
      addTearDown(network.close);
      final c = ProviderContainer(
        overrides: [
          offlineCopiesPoliciesProvider.overrideWithValue(
            OfflineCopiesPolicies(prefs: prefs),
          ),
          offlineCopiesKeeperProvider.overrideWith((ref) async => keeper),
          mediaStoreRuntimeProvider.overrideWith((ref) async => null),
          offlineCopiesTriggerSourcesProvider.overrideWithValue((
            library: library.stream,
            network: network.stream,
          )),
        ],
      );
      addTearDown(c.dispose);
      await c.read(offlineCopiesKeeperProvider.future);
      await loaded(c);
      c.listen(offlineCopiesRuntimeWatchProvider, (_, _) {});
      await pumpEventQueue();

      expect(library.hasListener, isFalse);
      expect(network.hasListener, isFalse);

      await c.read(offlineCopiesSettingsProvider.notifier).setVideos(true);
      await pumpEventQueue();

      expect(library.hasListener, isTrue);
      expect(network.hasListener, isTrue);
    });

    test('the summary is released when nothing reads it', () async {
      final c = ProviderContainer(
        overrides: [
          offlineCopiesPoliciesProvider.overrideWithValue(
            OfflineCopiesPolicies(prefs: prefs),
          ),
          offlineCopiesKeeperProvider.overrideWith((ref) async => keeper),
          keptCopyStoreProvider.overrideWith((ref) async => null),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(offlineCopiesSummaryProvider, (_, _) {});
      await pumpEventQueue();

      sub.close();
      await pumpEventQueue();

      expect(c.exists(offlineCopiesSummaryProvider), isFalse);
    });

    test('with both switches off the store runtime is never built', () async {
      var built = 0;
      final c = container(
        runtime: () {
          built++;
          return Future.value(null);
        },
      );
      await loaded(c);
      c.listen(offlineCopiesRuntimeWatchProvider, (_, _) {});
      await pumpEventQueue();

      expect(built, 0);
    });
  });

  group('loadOfflineCopiesSummary', () {
    late Directory temp;
    late AppDatabase db;
    late LocalCacheDatabase cacheDb;
    late KeptCopyStore kept;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('summary_test');
      db = createTestDatabase();
      cacheDb = LocalCacheDatabase(NativeDatabase.memory());
      kept = KeptCopyStore(
        database: cacheDb,
        root: Directory(p.join(temp.path, 'kept')),
      );
    });

    tearDown(() async {
      await db.close();
      await cacheDb.close();
      await temp.delete(recursive: true);
    });

    Future<void> row(String hash, String type) => db
        .into(db.media)
        .insert(
          MediaCompanion.insert(
            id: 'id-$hash',
            filePath: '/$hash',
            fileType: Value(type),
            contentHash: Value(hash),
            remoteUploadedAt: const Value(1),
            originDeviceId: const Value('peer'),
            createdAt: 0,
            updatedAt: 0,
          ),
        );

    Future<void> keep(String hash, String bytes) async {
      final file = File(p.join(temp.path, hash))..writeAsStringSync(bytes);
      await kept.put(hash, file, thumb: false);
    }

    test(
      'counts and sizes kept copies by type against what is wanted',
      () async {
        await row('v1', 'video');
        await row('v2', 'video');
        await row('v3', 'video');
        await row('p1', 'photo');
        await keep('v1', '12345');
        await keep('v2', '123');
        await keep('p1', '1');

        final summary = await loadOfflineCopiesSummary(
          candidates: OfflineCopyCandidates(db: db),
          kept: kept,
          failures: const [],
          storeId: 'store',
          deviceId: 'me',
        );

        expect(summary.videosWanted, 3);
        expect(summary.videosKept, 2);
        expect(summary.videoBytes, 8);
        expect(summary.photosWanted, 1);
        expect(summary.photosKept, 1);
        expect(summary.photoBytes, 1);
      },
    );

    test('kept counts never exceed what is wanted', () async {
      await row('v1', 'video');
      await keep('v1', '1');
      await keep('gone', '1');
      await db
          .into(db.media)
          .insert(
            MediaCompanion.insert(
              id: 'elsewhere',
              filePath: '/x',
              fileType: const Value('video'),
              contentHash: const Value('gone'),
              remoteUploadedAt: const Value(1),
              remoteStoreId: const Value('another-store'),
              createdAt: 0,
              updatedAt: 0,
            ),
          );

      final summary = await loadOfflineCopiesSummary(
        candidates: OfflineCopyCandidates(db: db),
        kept: kept,
        failures: const [],
        storeId: 'store',
        deviceId: 'me',
      );

      expect(summary.videosWanted, 1);
      expect(summary.videosKept, 1);
    });

    test('with no store the counts are of what is kept', () async {
      await row('v1', 'video');
      await keep('v1', '12');

      final summary = await loadOfflineCopiesSummary(
        candidates: OfflineCopyCandidates(db: db),
        kept: kept,
        failures: [
          const KeptCopyFailure(
            contentHash: 'v9',
            mediaId: 'x',
            attempts: 1,
            kind: KeptCopyErrorKind.notFound,
            message: null,
            nextAttemptAt: null,
          ),
        ],
        storeId: null,
        deviceId: 'me',
      );

      expect(summary.videosKept, 1);
      expect(summary.videosWanted, 1);
      expect(summary.failures, hasLength(1));
    });
  });
}
