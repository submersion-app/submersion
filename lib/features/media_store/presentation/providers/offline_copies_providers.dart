import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/local_cache_database_service.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/core/services/media_store/offline_copies_policies.dart';
import 'package:submersion/core/services/storage/device_storage_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media_store/data/kept_copy_failures_repository.dart';
import 'package:submersion/features/media_store/data/offline_copies_keeper.dart';
import 'package:submersion/features/media_store/data/offline_copies_summary_loader.dart';
import 'package:submersion/features/media_store/data/offline_copies_triggers.dart';
import 'package:submersion/features/media_store/data/offline_copy_candidates.dart';
import 'package:submersion/features/media_store/domain/offline_copies_status.dart';
import 'package:submersion/features/media_store/presentation/providers/kept_copies_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';

/// Failed offline copy downloads, for the keeper and the Offline page.
final keptCopyFailuresRepositoryProvider = Provider<KeptCopyFailuresRepository>(
  (ref) => KeptCopyFailuresRepository(
    database: LocalCacheDatabaseService.instance.database,
  ),
);

/// The offline copies keeper (issue #5443), or null where media cannot be
/// kept (the web). Built at app start-up and alive for the app's life: it
/// reconciles on start, when the library or the network changes, when a
/// switch changes, when the store becomes available and on resume.
final offlineCopiesKeeperProvider = FutureProvider<OfflineCopiesKeeper?>((
  ref,
) async {
  if (kIsWeb || !ref.watch(deviceCapabilitiesProvider).mediaAttach) {
    return null;
  }
  final kept = await ref.watch(keptCopyStoreProvider.future);
  if (kept == null) return null;
  final keeper = OfflineCopiesKeeper(
    candidates: OfflineCopyCandidates(),
    kept: kept,
    failures: ref.watch(keptCopyFailuresRepositoryProvider),
    policies: ref.watch(offlineCopiesPoliciesProvider),
    network: NetworkStatusService(),
    storage: ref.watch(deviceStorageServiceProvider),
    // Read per pass, never watched: the keeper only builds the runtime when
    // a switch is on, and a store attached later is found on the next pass.
    runtime: () async {
      final runtime = await ref.read(mediaStoreRuntimeProvider.future);
      if (runtime == null) return null;
      return (
        store: runtime.store,
        storeId: runtime.storeId,
        cache: runtime.cache,
      );
    },
    deviceId: () => ref.read(syncRepositoryProvider).getDeviceId(),
  );
  ref.onDispose(keeper.dispose);
  unawaited(keeper.reconcile());
  return keeper;
});

/// The keeper's status, for the Offline page.
final offlineCopiesStatusProvider = StreamProvider<OfflineCopiesStatus>((
  ref,
) async* {
  final keeper = await ref.watch(offlineCopiesKeeperProvider.future);
  if (keeper == null) return;
  yield keeper.current;
  yield* keeper.status;
});

/// Which media this device keeps offline: null until read from the device.
typedef OfflineCopiesSettings = ({bool videos, bool photos, bool cellular});

final offlineCopiesSettingsProvider =
    NotifierProvider<OfflineCopiesSettingsNotifier, OfflineCopiesSettings?>(
      OfflineCopiesSettingsNotifier.new,
    );

/// The three switches. A setter saves first, then asks the keeper to look
/// again. Turning a switch off stops the download under way at once; the
/// page then removes that type's copies once the diver confirms.
class OfflineCopiesSettingsNotifier extends Notifier<OfflineCopiesSettings?> {
  @override
  OfflineCopiesSettings? build() {
    unawaited(_load());
    return null;
  }

  OfflineCopiesPolicies get _policies =>
      ref.read(offlineCopiesPoliciesProvider);

  /// Switch changes run one after another, so two flipped in quick
  /// succession are saved, and read back, in the order the diver made them.
  Future<void> _turn = Future.value();

  Future<void> _inTurn(Future<void> Function() change) {
    final next = _turn.then((_) => change());
    _turn = next.then((_) {}, onError: (Object _) {});
    return next;
  }

  /// Reads the switches; any failure reads as all off, so the page never
  /// waits on settings it cannot read.
  Future<void> _load() async {
    OfflineCopiesSettings loaded;
    try {
      final policies = _policies;
      loaded = (
        videos: await policies.keepVideos(),
        photos: await policies.keepPhotos(),
        cellular: await policies.useCellular(),
      );
    } on Object {
      loaded = (videos: false, photos: false, cellular: false);
    }
    if (ref.mounted) state = loaded;
  }

  Future<OfflineCopiesKeeper?> _keeper() async {
    try {
      return await ref.read(offlineCopiesKeeperProvider.future);
    } on Object {
      return null;
    }
  }

  // Saved before the download is stopped: the keeper re-reads the switch
  // before each item, so a stop that lands between two items still holds.
  Future<void> setVideos(bool on) => _inTurn(() async {
    await _policies.setKeepVideos(on);
    if (!on) (await _keeper())?.cancelCurrent();
    await _changed();
  });

  Future<void> setPhotos(bool on) => _inTurn(() async {
    await _policies.setKeepPhotos(on);
    if (!on) (await _keeper())?.cancelCurrent();
    await _changed();
  });

  /// Turns [type]'s switch off and removes its copies in one turn, so a
  /// switch turned back on meanwhile waits for the removal and then fetches
  /// again, rather than racing it.
  Future<void> switchOffAndRemove(MediaType type) => _inTurn(() async {
    await (type == MediaType.video
        ? _policies.setKeepVideos(false)
        : _policies.setKeepPhotos(false));
    // Shown off at once: the removal waits for the pass under way.
    await _load();
    try {
      await (await _keeper())?.removeType(type);
    } finally {
      await _changed();
    }
  });

  /// Turns both switches off and removes every copy, in one turn.
  Future<void> switchOffAndRemoveAll() => _inTurn(() async {
    await _policies.setKeepVideos(false);
    await _policies.setKeepPhotos(false);
    await _load();
    try {
      await (await _keeper())?.removeAll();
    } finally {
      await _changed();
    }
  });

  Future<void> setCellular(bool on) => _inTurn(() async {
    await _policies.setUseCellular(on);
    await _changed();
  });

  Future<void> _changed() async {
    await _load();
    final keeper = await _keeper();
    if (keeper != null) unawaited(keeper.reconcile());
  }
}

/// The storage limit on kept copies, in bytes, or null for none (issue
/// #5443, the diver's follow-up): the newest items that fit stay offline.
final offlineCopiesLimitProvider =
    AsyncNotifierProvider<OfflineCopiesLimitNotifier, int?>(
      OfflineCopiesLimitNotifier.new,
    );

class OfflineCopiesLimitNotifier extends AsyncNotifier<int?> {
  @override
  Future<int?> build() => ref.read(offlineCopiesPoliciesProvider).limitBytes();

  /// Saves [bytes] (null for no limit), then asks the keeper to look again:
  /// a lower limit removes the oldest copies, a higher one fetches more.
  Future<void> set(int? bytes) async {
    await ref.read(offlineCopiesPoliciesProvider).setLimitBytes(bytes);
    if (!ref.mounted) return;
    state = AsyncData(bytes);
    try {
      final keeper = await ref.read(offlineCopiesKeeperProvider.future);
      if (keeper != null) unawaited(keeper.reconcile());
    } on Object {
      // No keeper: nothing to reconcile.
    }
  }
}

/// What makes the keeper look again: the library's change signal and the
/// network's changes.
typedef OfflineCopiesTriggerSources = ({
  Stream<void> library,
  Stream<Object?> network,
});

final offlineCopiesTriggerSourcesProvider =
    Provider<OfflineCopiesTriggerSources>((ref) {
      Stream<void> library;
      try {
        library = OfflineCopyCandidates().changes();
      } on Object {
        // No library open yet: the start and resume passes still run.
        library = const Stream.empty();
      }
      return (library: library, network: NetworkStatusService().changes);
    });

/// Reconciles while a switch is on (issue #5443): when the library or the
/// network changes, and when the media store becomes available. Nothing
/// listens with both switches off, so a diver who keeps nothing pays no
/// watch query on every media write, and the store runtime stays as lazy as
/// before (listening holds it alive).
final offlineCopiesRuntimeWatchProvider = Provider<void>((ref) {
  final settings = ref.watch(offlineCopiesSettingsProvider);
  if (settings == null || !(settings.videos || settings.photos)) return;
  final keeper = ref.watch(offlineCopiesKeeperProvider).value;
  if (keeper != null) {
    final sources = ref.watch(offlineCopiesTriggerSourcesProvider);
    final triggers = OfflineCopiesTriggers(
      libraryChanges: sources.library,
      networkChanges: sources.network,
      reconcile: keeper.reconcile,
    );
    ref.onDispose(triggers.dispose);
  }
  ref.listen<AsyncValue<MediaStoreRuntime?>>(mediaStoreRuntimeProvider, (
    previous,
    next,
  ) {
    final now = next.value;
    if (now == null || identical(now, previous?.value)) return;
    unawaited(
      ref
          .read(offlineCopiesKeeperProvider.future)
          .then((keeper) => keeper?.reconcile(), onError: (Object _) {}),
    );
  });
});

/// The media row a failed offline copy was recorded for, to name it in the
/// failures list.
final offlineFailureItemProvider = FutureProvider.family<MediaItem?, String>((
  ref,
  mediaId,
) {
  final repository = ref.watch(mediaRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchMediaChanges());
  return repository.getMediaById(mediaId);
}, isAutoDispose: true);

/// Counts and sizes for the Offline page and its row, recomputed when an
/// item starts or finishes, when the failures change and when the library
/// does. Released when nothing shows it, so its watches stop with the page.
final offlineCopiesSummaryProvider = StreamProvider<OfflineCopiesSummary>((
  ref,
) async* {
  final keeper = await ref.watch(offlineCopiesKeeperProvider.future);
  final kept = await ref.watch(keptCopyStoreProvider.future);
  if (keeper == null || kept == null) return;
  final failuresRepository = ref.watch(keptCopyFailuresRepositoryProvider);
  final attach = ref.watch(mediaStoreAttachStateProvider);
  final candidates = OfflineCopyCandidates();
  final deviceId = await ref.read(syncRepositoryProvider).getDeviceId();
  final ticks = StreamController<void>();
  var failures = const <KeptCopyFailure>[];
  bool? running;
  String? current;
  final subscriptions = [
    keeper.status.listen((status) {
      if (status.running == running && status.currentName == current) return;
      running = status.running;
      current = status.currentName;
      ticks.add(null);
    }),
    failuresRepository.watch().listen((next) {
      failures = next;
      ticks.add(null);
    }),
    // Counts move with the library even when the keeper has nothing to do.
    candidates.changes().listen((_) => ticks.add(null)),
  ];
  ref.onDispose(() {
    for (final subscription in subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(ticks.close());
  });
  Future<OfflineCopiesSummary> load() async => loadOfflineCopiesSummary(
    candidates: candidates,
    kept: kept,
    failures: failures,
    storeId: await attach.attachedStoreId(),
    deviceId: deviceId,
  );
  yield await load();
  await for (final _ in ticks.stream) {
    yield await load();
  }
}, isAutoDispose: true);
