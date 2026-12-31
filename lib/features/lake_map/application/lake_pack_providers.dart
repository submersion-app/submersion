import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/storage/cache_location.dart';
import 'package:submersion/core/services/storage/device_storage_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/data/lake_pack_coverage_store.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';

final _log = LoggerService.forClass(LakePackClient);

final lakePackClientProvider = Provider<LakePackClient>((ref) {
  final client = LakePackClient();
  ref.onDispose(client.close);
  return client;
});

/// Where the lake pack's coverage is kept between launches; null on the
/// web, which reads no lake pack (release assets send no CORS headers).
///
/// Opening it excludes the folder from device backups: 15 MB (December 2026)
/// that a new device downloads again. Android's rule files leave it out.
final lakePackCoverageStoreProvider = FutureProvider<LakePackCoverageStore?>((
  ref,
) async {
  if (kIsWeb) return null;
  final root = (await cacheLocation()).lakePack;
  try {
    // Apple marks a folder that is there.
    await root.create(recursive: true);
    await ref.read(deviceStorageServiceProvider).excludeFromBackup(root.path);
  } on FileSystemException catch (e) {
    // The store then keeps nothing, and says so itself.
    _log.warning('No folder for the lake pack', error: e);
  }
  return LakePackCoverageStore(root);
});

/// How long after a failed fetch of the published release the next one may
/// start.
final lakePackRetryIntervalProvider = Provider<Duration>(
  (ref) => const Duration(minutes: 10),
);

/// How long a fetch that answered (a release, or none published) stands
/// before the release is asked for again, so an app left open for days still
/// picks up a corrected lake. Counted across restarts, by the kept copy.
final lakePackRecheckIntervalProvider = Provider<Duration>(
  (ref) => const Duration(days: 1),
);

/// The lake pack coverage known on this device (issue #1511): the copy kept
/// from an earlier fetch at once, then the published release once a
/// background fetch brings it. Never an error, and never waits on the pack
/// host: null while no coverage is known (none kept and none fetched yet,
/// nothing published, a schema this build does not know, or the web).
///
/// Nothing here fetches on its own; [LakeCoverageNotifier.refreshIfDue] does,
/// called where bathymetry is in use, so a diver who never opens terrain
/// sends no request.
final lakeLocatorProvider =
    AsyncNotifierProvider<LakeCoverageNotifier, LakeLocator?>(
      LakeCoverageNotifier.new,
    );

class LakeCoverageNotifier extends AsyncNotifier<LakeLocator?> {
  /// When the published release last answered.
  DateTime? _answeredAt;
  DateTime? _failedAt;

  /// When a fetch was last refused (a 403 from a proxy, say).
  DateTime? _refusedAt;
  Future<void>? _running;

  /// When the checks began to find the release absent or half replaced;
  /// null while they do not.
  DateTime? _absentSince;

  /// What this notifier last made the process-wide coverage.
  LakeLocator? _published;

  /// The release the device keeps, which a fetch need not bring again; null
  /// while none is kept.
  KnownLakePack? _kept;

  @override
  Future<LakeLocator?> build() async {
    if (kIsWeb) return null;
    // A disposed container must not leave its coverage behind for the next
    // one (tests bundle many in one isolate).
    ref.onDispose(() {
      if (identical(LakePackCoverage.locator, _published)) {
        LakePackCoverage.locator = null;
      }
    });
    LakePackRelease? kept;
    try {
      final store = await ref.read(lakePackCoverageStoreProvider.future);
      kept = await store?.load();
      if (kept != null) {
        _kept = (manifest: kept.manifest, outlines: kept.outlines);
        _answeredAt ??= _keptAnswer(await store?.answeredAt());
      }
    } on Object catch (e) {
      // No kept coverage on this device: the next fetch brings it.
      _log.warning('Kept lake pack coverage unavailable', error: e);
    }
    final locator = kept == null ? null : _locatorOf(kept);
    LakePackCoverage.locator = _published = locator;
    return locator;
  }

  /// The kept release's last answer as [_answeredAt]. Not one from the
  /// future (the clock was set back since), which would put the checks off
  /// until then, nor in a build that reads a pack of its own: that one is
  /// rebuilt between two starts.
  static DateTime? _keptAnswer(DateTime? at) =>
      const bool.hasEnvironment('LAKE_PACK_MANIFEST_URL') ||
          at == null ||
          at.isAfter(DateTime.now())
      ? null
      : at;

  /// Whether the release answered recently enough not to be asked for again.
  bool get _answered => _within(_answeredAt, lakePackRecheckIntervalProvider);

  bool _within(DateTime? at, Provider<Duration> wait) =>
      at != null && DateTime.now().difference(at) < ref.read(wait);

  /// Fetches the published release in the background, unless it answered
  /// within [lakePackRecheckIntervalProvider] or a failed fetch is more
  /// recent than [lakePackRetryIntervalProvider]. Returns at once.
  ///
  /// [retryNow] skips the wait after a failed or refused fetch: for a
  /// screen whose diver asked for the lakes, or tapped retry.
  void refreshIfDue({bool retryNow = false}) {
    if (kIsWeb || _running != null || _answered) return;
    if (!retryNow &&
        (_within(_refusedAt, lakePackRecheckIntervalProvider) ||
            _within(_failedAt, lakePackRetryIntervalProvider))) {
      return;
    }
    _running = _check();
  }

  /// [refreshIfDue], and the fetch it started (or the one running) to wait
  /// on.
  Future<void> refresh({bool retryNow = false}) {
    refreshIfDue(retryNow: retryNow);
    return _running ?? Future<void>.value();
  }

  /// Whether the latest fetch of the published release failed to get an
  /// answer (no connection, a server error, a refusal, or a release being
  /// replaced), as opposed to one that answered or none tried yet. Lets a
  /// screen tell "could not reach the pack" from "no lake data published".
  bool get lastFetchFailed {
    final answeredAt = _answeredAt;
    bool sinceAnswer(DateTime? at) =>
        at != null && (answeredAt == null || at.isAfter(answeredAt));
    return sinceAnswer(_failedAt) || sinceAnswer(_refusedAt);
  }

  /// [_refresh], told to [lakePackCheckProvider] as it starts and ends.
  Future<void> _check() {
    _report(LakePackCheck.running);
    return _refresh().whenComplete(() {
      _running = null;
      _report(lastFetchFailed ? LakePackCheck.failed : LakePackCheck.idle);
    });
  }

  /// In a microtask: a check starts from within other providers' builds
  /// ([lakePackManifestProvider]), which must not change a provider. The
  /// two reports of one check keep their order.
  void _report(LakePackCheck check) => scheduleMicrotask(() {
    if (!ref.mounted) return;
    ref.read(lakePackCheckProvider.notifier).report(check);
  });

  Future<void> _refresh() async {
    // The kept copy first, so it never replaces a fetched release. It may
    // also say that the release answered recently, before this start.
    await future;
    if (!ref.mounted || _answered) return;
    try {
      final known = _kept;
      final release = await ref
          .read(lakePackClientProvider)
          .fetchRelease(known: known);
      if (release == null) {
        await _absentOnce('nothing published');
        return;
      }
      final answeredAt = _answeredAt = DateTime.now();
      _absentSince = null;
      // The release known already is not published again: every map and
      // terrain that watches the coverage would start over for nothing.
      final unchanged =
          release.outlinesSource == null && release.manifest == known?.manifest;
      if (!unchanged) _publish(_locatorOf(release));
      try {
        final store = await ref.read(lakePackCoverageStoreProvider.future);
        if (unchanged) {
          await store?.confirm(answeredAt);
        } else if (store != null) {
          // Nothing counts as kept while the files are being replaced, nor
          // after that failed: the next fetch then brings all of it.
          _kept = null;
          await store.save(release);
          _kept = (manifest: release.manifest, outlines: release.outlines);
        }
      } on Object catch (e) {
        _log.warning('Could not keep the lake pack coverage', error: e);
      }
    } on LakePackException catch (e) {
      if (_transient(e)) {
        // The known coverage stays; a later use tries again.
        _failedAt = DateTime.now();
        _log.debug('Lake pack unreachable', error: e);
        return;
      }
      if (e.reason == LakePackFailure.missing ||
          e.reason == LakePackFailure.checksumMismatch) {
        await _absentOnce('outlines unusable: $e');
        return;
      }
      if (e.reason == LakePackFailure.httpStatus) {
        // Refused (a 403 from a proxy, say), which says nothing about the
        // pack: the known coverage stays, and asking again waits for the
        // next recheck, or for the diver to ask.
        _refusedAt = DateTime.now();
        _log.warning('Lake pack refused: $e');
        return;
      }
      _answeredAt = DateTime.now();
      await _forget('unusable: $e');
    } on Object catch (e) {
      _failedAt = DateTime.now();
      _log.warning('Lake pack fetch failed', error: e);
    }
  }

  /// The release is absent, or its outlines are missing or do not match:
  /// what a release answers for a few minutes while the pack re-uploads it
  /// in place. The known coverage stays and the release is asked for again
  /// after [lakePackRetryIntervalProvider]; when a check that much later
  /// answers the same, the pack is gone and is forgotten. A diver who taps
  /// retry asks sooner, which says nothing new.
  Future<void> _absentOnce(String why) async {
    if (!ref.mounted) return;
    final now = DateTime.now();
    final since = _absentSince ??= now;
    if (identical(since, now) ||
        now.difference(since) < ref.read(lakePackRetryIntervalProvider)) {
      _failedAt = now;
      _log.info('Lake pack $why; asking again later');
      return;
    }
    _absentSince = null;
    _answeredAt = now;
    await _forget(why);
  }

  /// The pack is gone or unusable: no coverage, here or on the device.
  Future<void> _forget(String why) async {
    _log.warning('Lake pack $why');
    _kept = null;
    _publish(null);
    try {
      await (await ref.read(lakePackCoverageStoreProvider.future))?.clear();
    } on Object catch (e) {
      _log.warning('Could not forget the lake pack coverage', error: e);
    }
  }

  void _publish(LakeLocator? locator) {
    if (!ref.mounted) return;
    LakePackCoverage.locator = _published = locator;
    state = AsyncData(locator);
  }

  static LakeLocator _locatorOf(LakePackRelease release) =>
      LakeLocator(manifest: release.manifest, outlines: release.outlines);
}

/// Where the check of the published lake pack stands (issue #6036).
enum LakePackCheck {
  /// No check is running, and the last one answered (or none ran yet).
  idle,

  /// A check is fetching the published release.
  running,

  /// The last check could not reach the release, or was refused.
  failed,
}

/// The check of the published release as [LakeCoverageNotifier] runs it.
/// Screens read [lakePackPendingProvider], which leaves out the checks of a
/// pack already known.
final lakePackCheckProvider =
    NotifierProvider<LakePackCheckNotifier, LakePackCheck>(
      LakePackCheckNotifier.new,
    );

class LakePackCheckNotifier extends Notifier<LakePackCheck> {
  @override
  LakePackCheck build() => LakePackCheck.idle;

  void report(LakePackCheck check) => state = check;
}

/// Whether a screen without lake coverage is waiting for the lake pack
/// (issue #6036): [LakePackCheck.running] while the published release is
/// fetched, [LakePackCheck.failed] when that fetch failed, so "still
/// loading" is not shown as "no data here". Idle as soon as any coverage is
/// known: the daily recheck of a known pack stays silent.
final lakePackPendingProvider = Provider<LakePackCheck>((ref) {
  final known = ref.watch(lakeLocatorProvider);
  if (known.value != null) return LakePackCheck.idle;
  return ref.watch(lakePackCheckProvider);
});

/// The lake pack manifest this device knows, for what outlives one lake
/// screen (the offline lakes, a site's lake view): the coverage's manifest.
/// The lake list and the lake map watch `lakeScreenManifestProvider`. While no coverage is known yet
/// (a first launch) it waits for a fetch of the published release, so a
/// screen shows its loading state rather than no lakes, and fails when that
/// fetch did, so the screen offers to try again ([retryLakePackManifest]).
/// Null when nothing is published, and on the web.
///
/// Each screen that starts listening asks for a due fetch as well: this
/// provider is kept, so a first fetch that failed would otherwise leave the
/// lakes unknown for the whole session (review on #5739).
final lakePackManifestProvider = FutureProvider<LakePackManifest?>((ref) async {
  final coverage = ref.read(lakeLocatorProvider.notifier);
  // After the listener is added, not inside its callback, where Riverpod
  // allows no provider to be read.
  ref.onAddListener(
    () => scheduleMicrotask(() {
      try {
        coverage.refreshIfDue();
      } on Object catch (e) {
        _log.debug('Lake pack refresh not started', error: e);
      }
    }),
  );
  if (await ref.read(lakeLocatorProvider.future) == null) {
    await coverage.refresh();
  } else {
    coverage.refreshIfDue();
  }
  // Watched only now: watched before, the fetch this waits on would rebuild
  // it mid-load as it changes the coverage, and that load never completes.
  final known = await ref.watch(lakeLocatorProvider.future);
  if (known == null && coverage.lastFetchFailed) {
    throw const LakePackException(
      LakePackFailure.network,
      'lake pack unreachable',
    );
  }
  return known?.manifest;
}, retry: noLakePackRetry);

/// For the providers that need the pack's manifest: an automatic retry would
/// only meet the interval a failed check waits ([lakePackRetryIntervalProvider])
/// and hold the failure back from the screen, which offers its own retry.
Duration? noLakePackRetry(int retryCount, Object error) => null;

/// A diver's retry after [lakePackManifestProvider] failed: checks the
/// published release now, not after the interval a failed check waits, and
/// shows the outcome. Invalidating the coverage would not do: a notifier
/// keeps its state through a rebuild.
void retryLakePackManifest(WidgetRef ref) {
  unawaited(ref.read(lakeLocatorProvider.notifier).refresh(retryNow: true));
  ref.invalidate(lakePackManifestProvider);
}

/// The lake pack water a point (a dive site) lies in or next to.
final lakeAtProvider = FutureProvider.autoDispose.family<LakeWater?, GeoPoint>((
  ref,
  point,
) async {
  final locator = await ref.watch(lakeLocatorProvider.future);
  return locator?.waterAt(point);
});

/// A failure that may pass by itself: no connection, or a server error or
/// rate limit. A 4xx such as 403 or 410 will not.
bool _transient(LakePackException e) => switch (e.reason) {
  LakePackFailure.network => true,
  LakePackFailure.httpStatus => switch (e.statusCode) {
    null || 408 || 429 => true,
    final code => code >= 500,
  },
  _ => false,
};
