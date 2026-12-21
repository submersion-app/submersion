import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart'
    hide SyncStatus;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/library_epoch_store.dart';
import 'package:submersion/core/services/sync/sync_cleanup_outcome.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/media/presentation/providers/gallery_origin_backfill_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';

import '../../../../helpers/fake_cloud_storage_provider.dart';
import '../../../../helpers/test_database.dart';

/// Issue #5812: Home showed "Synced" while a long pull was still importing.
///
/// refreshState() recomputed the status from the database and wrote it back
/// as idle, without asking whether a sync was running. The launch path and
/// every visit to Cloud Sync call it, and once it had reset the status the
/// running sync never set it back: its progress ticks write only progress and
/// message. Cloud Sync kept showing "Importing library" while the Home chip,
/// reading the status, said "Synced".
///
/// Stands in for a long pull: reports an import tick, then waits for [finish].
class _HeldSyncService extends Fake implements SyncService {
  final started = Completer<void>();
  final finish = Completer<SyncResult>();
  SyncProgressCallback? _onProgress;

  @override
  void setProgressCallback(SyncProgressCallback? callback) {
    _onProgress = callback;
  }

  @override
  Future<bool> isSyncAvailable() async => true;

  @override
  Future<SyncResult> performSync({bool keepSyncRecords = false}) {
    _onProgress?.call(
      const SyncProgress(
        phase: SyncPhase.importing,
        progress: 0.4,
        message: 'Importing library',
      ),
    );
    // A pending change left after the run makes performSync run a follow-up,
    // which calls this again.
    if (!started.isCompleted) started.complete();
    return finish.future;
  }

  /// An adopt of a replaced library, held until [adoptFinish].
  final adoptFinish = Completer<SyncResult>();

  @override
  Future<SyncResult> adoptReplacedLibrary() => adoptFinish.future;

  /// A backend rebuild, held until [rebuildFinish].
  final rebuildStarted = Completer<void>();
  final rebuildFinish = Completer<SyncResult>();

  @override
  Future<SyncResult> rebuildBackendFromThisDevice({
    SyncCleanupProgress? onProgress,
  }) {
    rebuildStarted.complete();
    return rebuildFinish.future;
  }
}

/// Fails the conflict query once [failing] is set, so a test can make a
/// refresh fail while a sync runs.
class _FlakySyncRepository extends SyncRepository {
  bool failing = false;

  @override
  Future<int> getConflictCount() {
    if (failing) return Future.error(StateError('database busy'));
    return super.getConflictCount();
  }
}

/// Holds the first query of a refresh open once [armed], so a test can start
/// a sync while that refresh is still reading, as the launch path does. The
/// value is read before the hold, as a slow refresh's early query would be.
class _GatedSyncRepository extends SyncRepository {
  bool armed = false;
  final gate = Completer<void>();
  final reached = Completer<void>();

  @override
  Future<DateTime?> getLastSyncTime({String? forProvider}) async {
    final value = await super.getLastSyncTime(forProvider: forProvider);
    if (armed && !reached.isCompleted) {
      reached.complete();
      await gate.future;
    }
    return value;
  }
}

/// [_GatedSyncRepository] whose conflict query fails once [failing] is set,
/// so a newer refresh can fail while an older one is still held.
class _GatedFlakySyncRepository extends _GatedSyncRepository {
  bool failing = false;

  @override
  Future<int> getConflictCount() {
    if (failing) return Future.error(StateError('database busy'));
    return super.getConflictCount();
  }
}

/// Holds [clearPendingReplace] open, so a test can act in the step between a
/// rebuild's clear-out and its publish.
class _GatedEpochStore extends LibraryEpochStore {
  _GatedEpochStore(super.prefs);

  final reached = Completer<void>();
  final gate = Completer<void>();

  @override
  Future<void> clearPendingReplace() async {
    if (!reached.isCompleted) reached.complete();
    await gate.future;
    await super.clearPendingReplace();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;

  setUp(() async {
    // Every sync and rebuild here queues on the process-wide coordinator. A
    // turn another file left running (CI bundles files in one isolate, issue
    // #2500) would hold them all, so each test starts from an empty queue.
    SyncCoordinator.reset();
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  tearDown(() {
    DatabaseService.instance.resetForTesting();
    SyncCoordinator.reset();
  });

  Future<ProviderContainer> makeContainer(
    _HeldSyncService service, {
    SyncRepository? repository,
    Future<void> Function()? postSyncWork,
    LibraryEpochStore? epochStore,
  }) async {
    final container = ProviderContainer(
      overrides: [
        localeProvider.overrideWithValue('en'),
        sharedPreferencesProvider.overrideWithValue(prefs),
        cloudStorageProviderProvider.overrideWithValue(
          FakeCloudStorageProvider(),
        ),
        syncServiceProvider.overrideWithValue(service),
        if (repository != null)
          syncRepositoryProvider.overrideWithValue(repository),
        if (postSyncWork != null)
          galleryOriginBackfillProvider.overrideWithValue(postSyncWork),
        if (epochStore != null)
          libraryEpochStoreProvider.overrideWithValue(epochStore),
      ],
    );
    addTearDown(container.dispose);
    // Teardowns run last-registered first: the held sync is released before
    // the container goes. A failed expectation must not leave it holding the
    // process-wide sync coordinator, which would wedge the next test.
    addTearDown(() {
      if (!service.finish.isCompleted) {
        service.finish.complete(
          const SyncResult(status: SyncResultStatus.success),
        );
      }
      if (!service.rebuildFinish.isCompleted) {
        service.rebuildFinish.complete(
          const SyncResult(status: SyncResultStatus.error),
        );
      }
    });
    await container.read(syncStateProvider.notifier).refreshState();
    return container;
  }

  test('a refresh during a sync leaves it reading as syncing', () async {
    final service = _HeldSyncService();
    final container = await makeContainer(service);
    final notifier = container.read(syncStateProvider.notifier);

    final sync = notifier.performSync();
    await service.started.future;
    expect(container.read(syncStateProvider).status, SyncStatus.syncing);

    // What a visit to Cloud Sync, or the launch path, does mid-pull.
    await notifier.refreshState();

    final state = container.read(syncStateProvider);
    expect(state.status, SyncStatus.syncing);
    expect(container.read(isSyncingProvider), isTrue);
    expect(state.message, 'Importing library');
    expect(state.progress, 0.4);

    service.finish.complete(const SyncResult(status: SyncResultStatus.success));
    await sync;
  });

  test('a refresh that started before the sync lands as syncing', () async {
    // The launch race: refreshState's queries are already running when the
    // launch sync sets syncing, and their result lands afterwards.
    final service = _HeldSyncService();
    final repository = _GatedSyncRepository();
    final container = await makeContainer(service, repository: repository);
    final notifier = container.read(syncStateProvider.notifier);
    addTearDown(() {
      if (!repository.gate.isCompleted) repository.gate.complete();
    });

    repository.armed = true;
    final refresh = notifier.refreshState();
    await repository.reached.future;
    expect(container.read(syncStateProvider).status, SyncStatus.idle);

    final sync = notifier.performSync();
    await service.started.future;
    repository.gate.complete();
    await refresh;

    final state = container.read(syncStateProvider);
    expect(state.status, SyncStatus.syncing);
    expect(state.message, 'Importing library');

    service.finish.complete(const SyncResult(status: SyncResultStatus.success));
    await sync;
  });

  test('a refresh outlived by a failed sync keeps the failure', () async {
    // The refresh starts mid-sync, the sync fails while its queries run, and
    // the refresh lands after. Its idle reading predates the failure, so
    // publishing it would hide the error the sync just reported. Its counts
    // still land: a failed sync has no settle to land fresher ones.
    final service = _HeldSyncService();
    final repository = _GatedSyncRepository();
    final container = await makeContainer(service, repository: repository);
    final notifier = container.read(syncStateProvider.notifier);
    addTearDown(() {
      if (!repository.gate.isCompleted) repository.gate.complete();
    });

    final sync = notifier.performSync();
    await service.started.future;
    repository.armed = true;
    final refresh = notifier.refreshState();
    await repository.reached.future;

    service.finish.complete(
      const SyncResult(
        status: SyncResultStatus.error,
        message: 'Upload failed',
      ),
    );
    await sync;
    expect(container.read(syncStateProvider).status, SyncStatus.error);
    expect(container.read(syncStateProvider).pendingChanges, 0);

    // A change made while the sync ran, which the refresh reads.
    await SyncRepository().markRecordPending(
      entityType: 'dives',
      recordId: 'dive-1',
      localUpdatedAt: 1000,
    );
    repository.gate.complete();
    await refresh;

    final state = container.read(syncStateProvider);
    expect(state.status, SyncStatus.error);
    expect(state.message, 'Upload failed');
    expect(state.pendingChanges, 1);
  });

  test(
    'a refresh landing in a finished sync settle window is dropped',
    () async {
      // A successful sync shows its outcome until its own settle refresh, up
      // to half a minute later. A refresh read before that outcome must not
      // replace the sync's fresh values with its older ones meanwhile.
      final service = _HeldSyncService();
      final repository = _GatedSyncRepository();
      final container = await makeContainer(service, repository: repository);
      final notifier = container.read(syncStateProvider.notifier);
      addTearDown(() {
        if (!repository.gate.isCompleted) repository.gate.complete();
      });
      final succeeded = Completer<void>();
      container.listen<SyncState>(syncStateProvider, (_, next) {
        if (next.status == SyncStatus.success && !succeeded.isCompleted) {
          succeeded.complete();
        }
      });

      final sync = notifier.performSync();
      await service.started.future;
      repository.armed = true;
      final refresh = notifier.refreshState();
      await repository.reached.future;

      final syncedAt = DateTime.utc(2026, 12, 16, 9);
      service.finish.complete(
        SyncResult(status: SyncResultStatus.success, lastSyncTime: syncedAt),
      );
      await succeeded.future;
      repository.gate.complete();
      await refresh;

      final state = container.read(syncStateProvider);
      expect(state.status, SyncStatus.success);
      expect(state.lastSync, syncedAt);

      await sync;
    },
  );

  test('a refresh outlived by a failed adopt keeps the failure', () async {
    // An adopt sets syncing outside performSync, so it counts as a run too:
    // a refresh that started before it must not land idle over its error.
    final service = _HeldSyncService();
    final repository = _GatedSyncRepository();
    final container = await makeContainer(service, repository: repository);
    final notifier = container.read(syncStateProvider.notifier);
    addTearDown(() {
      if (!repository.gate.isCompleted) repository.gate.complete();
      if (!service.adoptFinish.isCompleted) {
        service.adoptFinish.complete(
          const SyncResult(status: SyncResultStatus.error),
        );
      }
    });

    repository.armed = true;
    final refresh = notifier.refreshState();
    await repository.reached.future;

    final adopt = notifier.adoptReplacedLibrary();
    expect(container.read(syncStateProvider).status, SyncStatus.syncing);
    service.adoptFinish.complete(
      const SyncResult(status: SyncResultStatus.error, message: 'Adopt failed'),
    );
    await adopt;

    repository.gate.complete();
    await refresh;

    final state = container.read(syncStateProvider);
    expect(state.status, SyncStatus.error);
    expect(state.message, 'Adopt failed');
  });

  test('a rebuild asked for during a sync is refused', () async {
    // A rebuild beside a running sync would relabel it idle and run two
    // cloud operations at once.
    final service = _HeldSyncService();
    final container = await makeContainer(service);
    final notifier = container.read(syncStateProvider.notifier);

    final sync = notifier.performSync();
    await service.started.future;

    expect(await notifier.rebuildBackendFromThisDevice(), isFalse);

    expect(service.rebuildStarted.isCompleted, isFalse);
    final state = container.read(syncStateProvider);
    expect(state.status, SyncStatus.syncing);
    expect(state.message, 'Importing library');

    service.finish.complete(const SyncResult(status: SyncResultStatus.success));
    await sync;
  });

  test(
    'a rebuild is refused while the flight runs, not only while syncing',
    () async {
      // The flight starts before the status reads syncing, and runs on after
      // it settles to success (the post-sync work). The status alone misses
      // both windows.
      final service = _HeldSyncService();
      final postSyncStarted = Completer<void>();
      final postSyncRelease = Completer<void>();
      final container = await makeContainer(
        service,
        postSyncWork: () {
          if (!postSyncStarted.isCompleted) postSyncStarted.complete();
          return postSyncRelease.future;
        },
      );
      addTearDown(() {
        if (!postSyncRelease.isCompleted) postSyncRelease.complete();
      });
      final notifier = container.read(syncStateProvider.notifier);

      final sync = notifier.performSync();
      await service.started.future;
      service.finish.complete(
        const SyncResult(status: SyncResultStatus.success),
      );
      await postSyncStarted.future;
      expect(container.read(syncStateProvider).status, SyncStatus.success);
      // Published, so Troubleshoot can grey Rebuild out for this window too.
      expect(container.read(syncStateProvider).inFlight, isTrue);

      expect(await notifier.rebuildBackendFromThisDevice(), isFalse);
      expect(service.rebuildStarted.isCompleted, isFalse);

      postSyncRelease.complete();
      await sync;
      expect(container.read(syncStateProvider).inFlight, isFalse);
    },
  );

  test(
    'a sync asked for while a rebuild clears its intent still waits',
    () async {
      // Until the pending Replace intent is cleared, a sync would act on it and
      // replace the library again; the rebuild's own publish follows it.
      final service = _HeldSyncService();
      final epochStore = _GatedEpochStore(prefs);
      final container = await makeContainer(service, epochStore: epochStore);
      final notifier = container.read(syncStateProvider.notifier);
      addTearDown(() {
        if (!epochStore.gate.isCompleted) epochStore.gate.complete();
      });

      final rebuild = notifier.rebuildBackendFromThisDevice();
      await service.rebuildStarted.future;
      service.rebuildFinish.complete(
        const SyncResult(status: SyncResultStatus.success),
      );
      await epochStore.reached.future;

      await notifier.performSync();
      expect(
        service.started.isCompleted,
        isFalse,
        reason: 'no sync runs before the intent is cleared',
      );
      expect(container.read(syncStateProvider).inFlight, isTrue);

      epochStore.gate.complete();
      await service.started.future;
      service.finish.complete(
        const SyncResult(status: SyncResultStatus.success),
      );
      expect(await rebuild, isTrue);
    },
  );

  test('an older refresh does not land over a newer one\'s error', () async {
    // A newer refresh that fails publishes its load error; an older one
    // still reading must not then replace that error with idle.
    final service = _HeldSyncService();
    final repository = _GatedFlakySyncRepository();
    final container = await makeContainer(service, repository: repository);
    final notifier = container.read(syncStateProvider.notifier);
    addTearDown(() {
      if (!repository.gate.isCompleted) repository.gate.complete();
    });

    repository.armed = true;
    final older = notifier.refreshState();
    await repository.reached.future;

    repository.failing = true;
    await notifier.refreshState();
    expect(container.read(syncStateProvider).status, SyncStatus.error);

    repository.failing = false;
    repository.gate.complete();
    await older;

    expect(container.read(syncStateProvider).status, SyncStatus.error);
  });

  test('a rebuild runs as a sync coordinator turn', () async {
    // The turn, and with it every browser tab's sync lock, keeps a sync in
    // another tab from publishing into the backend being cleared.
    final service = _HeldSyncService();
    final container = await makeContainer(service);
    final notifier = container.read(syncStateProvider.notifier);
    expect(SyncCoordinator.busy, isFalse);

    final rebuild = notifier.rebuildBackendFromThisDevice();
    await service.rebuildStarted.future;
    expect(SyncCoordinator.busy, isTrue);

    service.rebuildFinish.complete(
      const SyncResult(status: SyncResultStatus.error, message: 'No marker'),
    );
    expect(await rebuild, isTrue);
    expect(SyncCoordinator.busy, isFalse);
  });

  test('a slow refresh landing after the sync settle is dropped', () async {
    // The refresh read its values mid-sync; the sync's own settle has since
    // landed fresher ones. Publishing the older reading would bring back the
    // pre-sync last-sync time (and any mid-publish pending count).
    final service = _HeldSyncService();
    final repository = _GatedSyncRepository();
    final container = await makeContainer(service, repository: repository);
    final notifier = container.read(syncStateProvider.notifier);
    addTearDown(() {
      if (!repository.gate.isCompleted) repository.gate.complete();
    });

    final sync = notifier.performSync();
    await service.started.future;
    repository.armed = true;
    final refresh = notifier.refreshState();
    await repository.reached.future;

    // What the pull records as it finishes.
    final syncedAt = DateTime.fromMillisecondsSinceEpoch(1765875600000);
    await SyncRepository().updateLastSyncTime(
      syncedAt,
      providerId: container.read(cloudStorageProviderProvider)!.providerId,
    );
    service.finish.complete(const SyncResult(status: SyncResultStatus.success));
    await sync;
    expect(container.read(syncStateProvider).lastSync, syncedAt);

    repository.gate.complete();
    await refresh;

    final state = container.read(syncStateProvider);
    expect(state.lastSync, syncedAt);
    expect(state.status, SyncStatus.idle);
  });

  test('a sync asked for during a rebuild waits for it', () async {
    // The rebuild clears the backend; a sync running into that would publish
    // into a half-cleared backend.
    final service = _HeldSyncService();
    final container = await makeContainer(service);
    final notifier = container.read(syncStateProvider.notifier);

    final rebuild = notifier.rebuildBackendFromThisDevice();
    await service.rebuildStarted.future;

    await notifier.performSync();
    expect(
      service.started.isCompleted,
      isFalse,
      reason: 'no sync runs beside the rebuild',
    );

    service.rebuildFinish.complete(
      const SyncResult(status: SyncResultStatus.success),
    );
    await service.started.future;
    service.finish.complete(const SyncResult(status: SyncResultStatus.success));
    expect(await rebuild, isTrue);
    expect(container.read(syncStateProvider).status, isNot(SyncStatus.error));
  });

  test('a refresh during a sync still updates the counts', () async {
    final service = _HeldSyncService();
    final container = await makeContainer(service);
    final notifier = container.read(syncStateProvider.notifier);
    expect(container.read(syncStateProvider).pendingChanges, 0);

    final sync = notifier.performSync();
    await service.started.future;
    await SyncRepository().markRecordPending(
      entityType: 'dives',
      recordId: 'dive-1',
      localUpdatedAt: 1000,
    );

    await notifier.refreshState();

    final state = container.read(syncStateProvider);
    expect(state.pendingChanges, 1);
    expect(state.isAuthenticated, isTrue);
    expect(state.status, SyncStatus.syncing);

    service.finish.complete(const SyncResult(status: SyncResultStatus.success));
    await sync;
    // The follow-up run for the pending change ends cleanly too.
    expect(container.read(syncStateProvider).status, SyncStatus.idle);
  });

  test('a failed refresh during a sync does not end it as an error', () async {
    final service = _HeldSyncService();
    final repository = _FlakySyncRepository();
    final container = await makeContainer(service, repository: repository);
    final notifier = container.read(syncStateProvider.notifier);

    final sync = notifier.performSync();
    await service.started.future;
    repository.failing = true;

    await notifier.refreshState();

    final state = container.read(syncStateProvider);
    expect(state.status, SyncStatus.syncing);
    expect(state.message, 'Importing library');

    repository.failing = false;
    service.finish.complete(const SyncResult(status: SyncResultStatus.success));
    await sync;
  });

  test('the sync still settles to idle once it finishes', () async {
    final service = _HeldSyncService();
    final container = await makeContainer(service);
    final notifier = container.read(syncStateProvider.notifier);

    final sync = notifier.performSync();
    await service.started.future;
    await notifier.refreshState();

    service.finish.complete(const SyncResult(status: SyncResultStatus.success));
    await sync;

    final state = container.read(syncStateProvider);
    expect(state.status, SyncStatus.idle);
    expect(state.message, isNull);
    expect(container.read(isSyncingProvider), isFalse);
  });
}
