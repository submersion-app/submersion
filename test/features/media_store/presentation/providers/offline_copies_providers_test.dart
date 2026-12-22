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
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/services/media_store/media_store_attach_state.dart';
import 'package:submersion/core/services/media_store/offline_copies_policies.dart';
import 'package:submersion/features/media/data/resolvers/media_store_resolver.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/data/kept_copy_failures_repository.dart';
import 'package:submersion/features/media_store/data/kept_copy_store.dart';
import 'package:submersion/features/media_store/data/offline_copies_keeper.dart';
import 'package:submersion/features/media_store/data/offline_copies_summary_loader.dart';
import 'package:submersion/features/media_store/data/offline_copies_triggers.dart';
import 'package:submersion/features/media_store/data/offline_copy_candidates.dart';
import 'package:submersion/features/media_store/domain/offline_copies_status.dart';
import 'package:submersion/features/media_store/presentation/providers/kept_copies_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/offline_copies_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';

import '../../../../helpers/in_memory_media_object_store.dart';
import '../../../../helpers/test_database.dart';

/// Policies whose device storage cannot be read.
class _BrokenPolicies extends OfflineCopiesPolicies {
  @override
  Future<bool> keepVideos() => Future.error(StateError('no prefs'));
}

/// Policies whose video write waits on [gate], and which record the order
/// the switches were written in.
class _GatedPolicies extends OfflineCopiesPolicies {
  _GatedPolicies(SharedPreferences prefs, this.gate) : super(prefs: prefs);

  final Future<void> gate;
  final writes = <String>[];

  @override
  Future<void> setKeepVideos(bool value) async {
    writes.add('videos');
    await gate;
    await super.setKeepVideos(value);
  }

  @override
  Future<void> setKeepPhotos(bool value) async {
    writes.add('photos');
    await super.setKeepPhotos(value);
  }
}

/// A device id that needs no sync set-up.
class _FixedIdSyncRepository extends SyncRepository {
  @override
  Future<String> getDeviceId() async => 'me';
}

/// Records what the providers ask of the keeper.
class _FakeKeeper implements OfflineCopiesKeeper {
  final calls = <String>[];
  final statuses = StreamController<OfflineCopiesStatus>.broadcast();

  @override
  OfflineCopiesStatus current = const OfflineCopiesStatus();

  @override
  Stream<OfflineCopiesStatus> get status => statuses.stream;

  @override
  Future<void> reconcile() async => calls.add('reconcile');

  @override
  void cancelCurrent() => calls.add('cancel');

  /// When set, a removal waits on it.
  Completer<void>? removing;

  /// When set, a removal throws it.
  Object? removeError;

  @override
  Future<void> removeType(MediaType type) async {
    calls.add('remove ${type.name}');
    await removing?.future;
    final error = removeError;
    if (error != null) throw error;
  }

  @override
  Future<void> removeAll() async {
    calls.add('removeAll');
    await removing?.future;
  }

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

    test('switch changes are saved one after another', () async {
      final gate = Completer<void>();
      final policies = _GatedPolicies(prefs, gate.future);
      final c = ProviderContainer(
        overrides: [
          offlineCopiesPoliciesProvider.overrideWithValue(policies),
          offlineCopiesKeeperProvider.overrideWith((ref) async => keeper),
        ],
      );
      addTearDown(c.dispose);
      await loaded(c);
      final notifier = c.read(offlineCopiesSettingsProvider.notifier);

      final first = notifier.setVideos(true);
      final second = notifier.setPhotos(true);
      await pumpEventQueue();

      expect(policies.writes, ['videos']);

      gate.complete();
      await Future.wait([first, second]);

      expect(policies.writes, ['videos', 'photos']);
      expect(c.read(offlineCopiesSettingsProvider), (
        videos: true,
        photos: true,
        cellular: false,
      ));
    });

    test(
      'a switch turned back on waits for the removal of its copies',
      () async {
        await prefs.setBool('media_keep_videos', true);
        keeper.removing = Completer<void>();
        final c = container();
        await loaded(c);
        final notifier = c.read(offlineCopiesSettingsProvider.notifier);

        final off = notifier.switchOffAndRemove(MediaType.video);
        final on = notifier.setVideos(true);
        await pumpEventQueue();

        expect(keeper.calls, ['remove video']);
        expect(prefs.getBool('media_keep_videos'), isFalse);
        // The switch shows off at once, not when the removal ends.
        expect(c.read(offlineCopiesSettingsProvider)!.videos, isFalse);

        keeper.removing!.complete();
        await Future.wait([off, on]);

        expect(prefs.getBool('media_keep_videos'), isTrue);
        expect(c.read(offlineCopiesSettingsProvider)!.videos, isTrue);
        expect(keeper.calls.last, 'reconcile');
      },
    );

    test(
      'a removal that fails still shows the switch off and looks again',
      () async {
        await prefs.setBool('media_keep_videos', true);
        keeper.removeError = StateError('disk');
        final c = container();
        await loaded(c);

        await expectLater(
          c
              .read(offlineCopiesSettingsProvider.notifier)
              .switchOffAndRemove(MediaType.video),
          throwsStateError,
        );

        expect(c.read(offlineCopiesSettingsProvider)!.videos, isFalse);
        expect(keeper.calls.last, 'reconcile');
      },
    );

    test('removing everything turns both switches off in one turn', () async {
      await prefs.setBool('media_keep_videos', true);
      await prefs.setBool('media_keep_photos', true);
      keeper.removing = Completer<void>();
      final c = container();
      await loaded(c);
      final notifier = c.read(offlineCopiesSettingsProvider.notifier);

      final off = notifier.switchOffAndRemoveAll();
      final on = notifier.setPhotos(true);
      await pumpEventQueue();

      expect(keeper.calls, ['removeAll']);
      expect(prefs.getBool('media_keep_videos'), isFalse);
      expect(prefs.getBool('media_keep_photos'), isFalse);

      keeper.removing!.complete();
      await Future.wait([off, on]);

      expect(c.read(offlineCopiesSettingsProvider), (
        videos: false,
        photos: true,
        cellular: false,
      ));
    });

    test('turning cellular on saves it and reconciles', () async {
      final c = container();
      await loaded(c);

      await c.read(offlineCopiesSettingsProvider.notifier).setCellular(true);

      expect(prefs.getBool('media_keep_on_cellular'), isTrue);
      expect(c.read(offlineCopiesSettingsProvider)!.cellular, isTrue);
      expect(keeper.calls, ['reconcile']);
    });

    test('a keeper that failed to build still lets a switch change', () async {
      await prefs.setBool('media_keep_videos', true);
      final c = ProviderContainer(
        overrides: [
          offlineCopiesPoliciesProvider.overrideWithValue(
            OfflineCopiesPolicies(prefs: prefs),
          ),
          offlineCopiesKeeperProvider.overrideWith(
            (ref) async => throw StateError('no keeper'),
          ),
        ],
      );
      addTearDown(c.dispose);
      await loaded(c);

      await c.read(offlineCopiesSettingsProvider.notifier).setVideos(false);

      expect(prefs.getBool('media_keep_videos'), isFalse);
      expect(c.read(offlineCopiesSettingsProvider)!.videos, isFalse);
    });

    test('the status starts where the keeper is, then follows it', () async {
      keeper.current = const OfflineCopiesStatus(hold: KeeperHold.offline);
      final c = container();
      final seen = <OfflineCopiesStatus>[];
      c.listen(offlineCopiesStatusProvider, (_, next) {
        final status = next.value;
        if (status != null) seen.add(status);
      });
      await pumpEventQueue();

      keeper.statuses.add(const OfflineCopiesStatus(running: true));
      await pumpEventQueue();

      expect(
        [for (final status in seen) (status.hold, status.running)],
        [(KeeperHold.offline, false), (KeeperHold.none, true)],
      );
    });

    test('the summary counts again when the keeper moves on', () async {
      final temp = await Directory.systemTemp.createTemp('summary_provider');
      final db = await setUpTestDatabase();
      final cacheDb = LocalCacheDatabase(NativeDatabase.memory());
      addTearDown(() async {
        await tearDownTestDatabase();
        await cacheDb.close();
        await temp.delete(recursive: true);
      });
      final kept = KeptCopyStore(
        database: cacheDb,
        root: Directory(p.join(temp.path, 'kept')),
      );
      await db
          .into(db.media)
          .insert(
            MediaCompanion.insert(
              id: 'v',
              filePath: '/v',
              fileType: const Value('video'),
              contentHash: const Value('v1'),
              remoteUploadedAt: const Value(1),
              originDeviceId: const Value('peer'),
              createdAt: 0,
              updatedAt: 0,
            ),
          );
      final source = File(p.join(temp.path, 'v1'))..writeAsStringSync('1234');
      await kept.put('v1', source, thumb: false);
      final c = ProviderContainer(
        overrides: [
          offlineCopiesPoliciesProvider.overrideWithValue(
            OfflineCopiesPolicies(prefs: prefs),
          ),
          offlineCopiesKeeperProvider.overrideWith((ref) async => keeper),
          keptCopyStoreProvider.overrideWith((ref) async => kept),
          keptCopyFailuresRepositoryProvider.overrideWithValue(
            KeptCopyFailuresRepository(database: cacheDb),
          ),
          mediaStoreAttachStateProvider.overrideWithValue(
            MediaStoreAttachState(prefs: prefs),
          ),
          syncRepositoryProvider.overrideWithValue(_FixedIdSyncRepository()),
        ],
      );
      addTearDown(c.dispose);
      final summaries = <OfflineCopiesSummary>[];
      c.listen(offlineCopiesSummaryProvider, (_, next) {
        final summary = next.value;
        if (summary != null) summaries.add(summary);
      });
      for (var i = 0; i < 20 && summaries.isEmpty; i++) {
        await pumpEventQueue();
      }
      final before = summaries.length;

      keeper.statuses.add(
        const OfflineCopiesStatus(running: true, currentName: 'v.mp4'),
      );
      for (var i = 0; i < 20 && summaries.length == before; i++) {
        await pumpEventQueue();
      }

      expect(before, greaterThan(0));
      expect(summaries.length, greaterThan(before));
      expect(summaries.last.videosKept, 1);
      expect(summaries.last.videoBytes, 4);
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

  group('offlineCopiesKeeperProvider', () {
    late Directory temp;
    late LocalCacheDatabase cacheDb;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      temp = await Directory.systemTemp.createTemp('keeper_provider');
      cacheDb = LocalCacheDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await cacheDb.close();
      await temp.delete(recursive: true);
    });

    ProviderContainer container({
      KeptCopyStore? kept,
      DeviceCapabilities? capabilities,
    }) {
      final c = ProviderContainer(
        overrides: [
          offlineCopiesPoliciesProvider.overrideWithValue(
            OfflineCopiesPolicies(prefs: prefs),
          ),
          keptCopyStoreProvider.overrideWith((ref) async => kept),
          keptCopyFailuresRepositoryProvider.overrideWithValue(
            KeptCopyFailuresRepository(database: cacheDb),
          ),
          mediaStoreRuntimeProvider.overrideWith((ref) async => null),
          if (capabilities != null)
            deviceCapabilitiesProvider.overrideWithValue(capabilities),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('builds over the kept pool and looks at once', () async {
      final c = container(
        kept: KeptCopyStore(
          database: cacheDb,
          root: Directory(p.join(temp.path, 'kept')),
        ),
      );

      final keeper = await c.read(offlineCopiesKeeperProvider.future);
      for (var i = 0; i < 20 && keeper!.current.hold != KeeperHold.off; i++) {
        await pumpEventQueue();
      }

      expect(keeper, isA<OfflineCopiesKeeper>());
      // Both switches start off, so the first pass holds at off.
      expect(keeper!.current.hold, KeeperHold.off);
    });

    test('no kept pool means no keeper', () async {
      final c = container();

      expect(await c.read(offlineCopiesKeeperProvider.future), isNull);
    });

    test('a device that cannot attach media has no keeper', () async {
      final c = container(
        kept: KeptCopyStore(
          database: cacheDb,
          root: Directory(p.join(temp.path, 'kept')),
        ),
        capabilities: DeviceCapabilities.web,
      );

      expect(await c.read(offlineCopiesKeeperProvider.future), isNull);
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

    test(
      'a copy the store does not want never stands in for one still to come',
      () async {
        await row('v1', 'video');
        await row('v2', 'video');
        await keep('v1', '1');
        await keep('elsewhere', '1');
        await db
            .into(db.media)
            .insert(
              MediaCompanion.insert(
                id: 'other',
                filePath: '/other',
                fileType: const Value('video'),
                contentHash: const Value('elsewhere'),
                remoteUploadedAt: const Value(1),
                remoteStoreId: const Value('another-store'),
                originDeviceId: const Value('peer'),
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

        expect(summary.videosWanted, 2);
        expect(summary.videosKept, 1);
        expect(summary.videoCopies, 2);
      },
    );

    test(
      'a poster left without its copy counts towards removing its type',
      () async {
        await row('v1', 'video');
        final poster = File(p.join(temp.path, 'poster'))
          ..writeAsStringSync('12');
        await kept.put('v1', poster, thumb: true);

        final summary = await loadOfflineCopiesSummary(
          candidates: OfflineCopyCandidates(db: db),
          kept: kept,
          failures: const [],
          storeId: 'store',
          deviceId: 'me',
        );

        expect(summary.videosKept, 0);
        expect(summary.videoCopies, 1);
        expect(summary.videoBytes, 2);
        expect(summary.keptCount, 1);
      },
    );

    test('copies of another store count towards removing their type', () async {
      await db
          .into(db.media)
          .insert(
            MediaCompanion.insert(
              id: 'old',
              filePath: '/old',
              fileType: const Value('video'),
              contentHash: const Value('v1'),
              remoteUploadedAt: const Value(1),
              remoteStoreId: const Value('old-store'),
              originDeviceId: const Value('peer'),
              createdAt: 0,
              updatedAt: 0,
            ),
          );
      await keep('v1', '12');
      await keep('gone', '123');

      final summary = await loadOfflineCopiesSummary(
        candidates: OfflineCopyCandidates(db: db),
        kept: kept,
        failures: const [],
        storeId: 'store',
        deviceId: 'me',
      );

      expect(summary.videosKept, 0);
      expect(summary.videoCopies, 1);
      expect(summary.strayCopies, 1);
      expect(summary.strayBytes, 3);
      expect(summary.keptCount, 2);
    });

    test(
      'a copy no row names still counts towards removing them all',
      () async {
        await row('v1', 'video');
        await keep('v1', '12');
        await keep('gone', '123');

        final summary = await loadOfflineCopiesSummary(
          candidates: OfflineCopyCandidates(db: db),
          kept: kept,
          failures: const [],
          storeId: null,
          deviceId: 'me',
        );

        expect(summary.videosKept, 1);
        expect(summary.keptCount, 2);
        expect(summary.totalBytes, 5);
      },
    );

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
