import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/storage/cache_location.dart';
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
final lakePackCoverageStoreProvider = FutureProvider<LakePackCoverageStore?>((
  ref,
) async {
  if (kIsWeb) return null;
  return LakePackCoverageStore((await cacheLocation()).lakePack);
});

/// How long after a failed fetch of the published release the next one may
/// start.
final lakePackRetryIntervalProvider = Provider<Duration>(
  (ref) => const Duration(minutes: 10),
);

/// How long a fetch that answered (a release, or none published) stands
/// before the release is asked for again, so an app left open for days still
/// picks up a corrected lake.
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
  Future<void>? _running;

  /// Whether the last check found the release absent or half replaced.
  bool _absent = false;

  /// Whether the last check was refused (an HTTP status that says nothing
  /// about the pack, a proxy's 403 say), with no release answering since.
  bool _refused = false;

  /// What this notifier last made the process-wide coverage.
  LakeLocator? _published;

  /// The coverage the published release gave in this run of the app; null
  /// while only the copy kept from an earlier run is known.
  LakeLocator? _fetched;

  /// Whether [manifest] is the published release as fetched in this run of
  /// the app, not the copy kept from an earlier one: only that one says a
  /// lake is no longer published.
  bool isFetched(LakePackManifest manifest) =>
      identical(manifest, _fetched?.manifest);

  /// Whether the last check of the published release could not reach it,
  /// or was refused, and no release answered since: a screen with no
  /// coverage to show offers to try again. A release found absent is no
  /// failure: it shows as nothing published.
  bool get lastCheckFailed {
    if (_absent) return false;
    if (_refused) return true;
    final failedAt = _failedAt;
    final answeredAt = _answeredAt;
    return failedAt != null &&
        (answeredAt == null || failedAt.isAfter(answeredAt));
  }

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
      kept = await (await ref.read(
        lakePackCoverageStoreProvider.future,
      ))?.load();
    } on Object catch (e) {
      // No kept coverage on this device: the next fetch brings it.
      _log.warning('Kept lake pack coverage unavailable', error: e);
    }
    final locator = kept == null ? null : _locatorOf(kept);
    LakePackCoverage.locator = _published = locator;
    return locator;
  }

  /// Fetches the published release in the background, unless it answered
  /// within [lakePackRecheckIntervalProvider] or a failed fetch is more
  /// recent than [lakePackRetryIntervalProvider]. Returns at once.
  void refreshIfDue() {
    if (kIsWeb || _running != null) return;
    final now = DateTime.now();
    final answeredAt = _answeredAt;
    if (answeredAt != null &&
        now.difference(answeredAt) <
            ref.read(lakePackRecheckIntervalProvider)) {
      return;
    }
    final failedAt = _failedAt;
    if (failedAt != null &&
        now.difference(failedAt) < ref.read(lakePackRetryIntervalProvider)) {
      return;
    }
    _running = _check();
  }

  /// Fetches the published release now, whatever the intervals since the
  /// last failed, refused or answered fetch: a diver's own retry. Returns
  /// the fetch to wait on (the one running, if any).
  Future<void> retry() {
    if (kIsWeb) return Future<void>.value();
    return _running ??= _check();
  }

  /// [refreshIfDue], and the fetch it started (or the one running) to wait
  /// on.
  Future<void> refresh() {
    refreshIfDue();
    return _running ?? Future<void>.value();
  }

  /// [_refresh], told to [lakePackCheckProvider] as it starts and ends.
  Future<void> _check() {
    _report(LakePackCheck.running);
    return _refresh().whenComplete(() {
      _running = null;
      _report(lastCheckFailed ? LakePackCheck.failed : LakePackCheck.idle);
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
    // The kept copy first, so it never replaces a fetched release.
    await future;
    try {
      final release = await ref.read(lakePackClientProvider).fetchRelease();
      if (release == null) {
        await _absentOnce('nothing published');
        return;
      }
      _answeredAt = DateTime.now();
      _absent = false;
      _refused = false;
      final locator = _locatorOf(release);
      _fetched = locator;
      _publish(locator);
      try {
        await (await ref.read(
          lakePackCoverageStoreProvider.future,
        ))?.save(release);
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
      _answeredAt = DateTime.now();
      if (e.reason == LakePackFailure.httpStatus) {
        // Refused (a 403 from a proxy, say), which says nothing about the
        // pack: the known coverage stays, and asking again waits for the
        // next recheck.
        _log.warning('Lake pack refused: $e');
        _refused = true;
        return;
      }
      await _forget('unusable: $e');
    } on Object catch (e) {
      _failedAt = DateTime.now();
      _log.warning('Lake pack fetch failed', error: e);
    }
  }

  /// The release is absent, or its outlines are missing or do not match:
  /// what a release answers for a few minutes while the pack re-uploads it
  /// in place. The first time, the known coverage stays and the release is
  /// asked for again after [lakePackRetryIntervalProvider]; when the next
  /// check answers the same, the pack is gone and is forgotten.
  Future<void> _absentOnce(String why) async {
    if (!_absent) {
      _absent = true;
      _failedAt = DateTime.now();
      _log.info('Lake pack $why; asking again later');
      return;
    }
    _absent = false;
    _answeredAt = DateTime.now();
    await _forget(why);
  }

  /// The pack is gone or unusable: no coverage, here or on the device.
  Future<void> _forget(String why) async {
    _log.warning('Lake pack $why');
    _refused = false;
    _fetched = null;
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
/// (issue #6036): [LakePackCheck.running] while the kept copy is read or the
/// published release is fetched, [LakePackCheck.failed] when that fetch
/// failed, so "still loading" is not shown as "no data here". Idle as soon
/// as any coverage is known: the daily recheck of a known pack stays silent.
final lakePackPendingProvider = Provider<LakePackCheck>((ref) {
  final known = ref.watch(lakeLocatorProvider);
  if (known.value != null) return LakePackCheck.idle;
  if (!known.hasValue && !known.hasError) return LakePackCheck.running;
  return ref.watch(lakePackCheckProvider);
});

/// The lake pack manifest the lake map shows (issue #5327): the coverage
/// known on the device ([lakeLocatorProvider]), kept current by starting the
/// check of the published release, when one is due, while a screen shows
/// it. With no coverage known yet it waits for that check, and fails when
/// the check did, so the screen offers to try again ([retryLakePackManifest]).
/// Null when nothing is published, and on the web.
final lakePackManifestProvider = FutureProvider.autoDispose<LakePackManifest?>(
  (ref) async {
    if (kIsWeb) return null;
    final coverage = ref.watch(lakeLocatorProvider.notifier);
    final known = await ref.watch(lakeLocatorProvider.future);
    if (known != null) {
      coverage.refreshIfDue();
      return known.manifest;
    }
    // A release the check brings rebuilds this provider.
    await coverage.refresh();
    if (ref.mounted && coverage.lastCheckFailed) {
      throw const LakePackException(
        LakePackFailure.network,
        'lake pack unreachable',
      );
    }
    return null;
  },
  // A retry would only meet the interval a failed check waits.
  retry: (_, _) => null,
);

/// A diver's retry after [lakePackManifestProvider] failed: checks the
/// published release now, not after the interval a failed check waits, and
/// shows the outcome. Invalidating the coverage would not do: a notifier
/// keeps its state through a rebuild.
void retryLakePackManifest(WidgetRef ref) {
  unawaited(ref.read(lakeLocatorProvider.notifier).retry());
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
