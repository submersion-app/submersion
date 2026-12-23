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

  /// When a fetch was last refused (a 403 from a proxy, say).
  DateTime? _refusedAt;
  Future<void>? _running;

  /// When the checks began to find the release absent or half replaced;
  /// null while they do not.
  DateTime? _absentSince;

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
  ///
  /// [retryNow] skips the wait after a failed or refused fetch: for a
  /// screen whose diver asked for the lakes, or tapped retry.
  void refreshIfDue({bool retryNow = false}) {
    if (kIsWeb || _running != null) return;
    final now = DateTime.now();
    bool within(DateTime? at, Provider<Duration> wait) =>
        at != null && now.difference(at) < ref.read(wait);
    if (within(_answeredAt, lakePackRecheckIntervalProvider)) return;
    if (!retryNow &&
        (within(_refusedAt, lakePackRecheckIntervalProvider) ||
            within(_failedAt, lakePackRetryIntervalProvider))) {
      return;
    }
    _running = _refresh().whenComplete(() => _running = null);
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
      _absentSince = null;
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

/// The lake pack manifest the lake screens list and open (issue #5327).
///
/// The coverage known on the device answers at once, and a due check for a
/// newer release starts in the background. While none is known (a first
/// launch) the published release is fetched now and waited for, bounded by
/// the client's timeouts, since the diver asked for the lakes. A fetch that
/// could not reach the pack is an error, so the screen offers a retry rather
/// than "no lake data"; null means nothing is published (or the web).
final lakeScreenManifestProvider =
    FutureProvider.autoDispose<LakePackManifest?>((ref) async {
      final coverage = ref.read(lakeLocatorProvider.notifier);
      final known = await ref.watch(lakeLocatorProvider.future);
      if (known != null) {
        coverage.refreshIfDue();
        return known.manifest;
      }
      await coverage.refresh(retryNow: true);
      // Coverage the fetch brought rebuilds this through the watch above.
      if (!ref.mounted) return null;
      if (coverage.lastFetchFailed) {
        throw const LakePackException(
          LakePackFailure.network,
          'the lake pack could not be reached',
        );
      }
      return null;
    }, retry: (_, _) => null);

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
