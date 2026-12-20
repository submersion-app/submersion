import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_extents.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

final _log = LoggerService.forClass(LakePackClient);

final lakePackClientProvider = Provider<LakePackClient>((ref) {
  final client = LakePackClient();
  ref.onDispose(client.close);
  return client;
});

/// The published lake pack manifest; null when its schema is newer than
/// this build knows, or on the web (release assets send no CORS headers,
/// issue #1511).
///
/// Every other failure stays an error, at once (a request waiting on the
/// pack fails fast instead of hanging through retries), and the provider
/// reads again [lakePackRetryDelay] later, for as long as the app runs
/// (Riverpod's own retry gives up after 10 tries, which kept the pack off
/// for the session after a short outage at launch): a network failure,
/// but also a missing
/// manifest (HTTP 404, as while a release is re-uploaded) and an unreadable
/// one (a captive portal's login page). Taking those as "no pack" would turn
/// the pack off for the session and let other sources' grids be cached as
/// final for its lakes (PR review).
final lakePackManifestProvider = FutureProvider<LakePackManifest?>((ref) async {
  if (kIsWeb) return null;
  final LakePackManifest? manifest;
  try {
    manifest = await ref.watch(lakePackClientProvider).fetchManifest();
  } on LakePackException catch (e) {
    if (e.reason == LakePackFailure.unsupportedFormat) {
      _log.warning('Lake pack manifest needs a newer app: $e');
      return null;
    }
    _readAgainLater(ref);
    rethrow;
  }
  if (manifest == null) {
    _readAgainLater(ref);
    throw const LakePackException(
      LakePackFailure.httpStatus,
      'HTTP 404: no manifest published',
    );
  }
  return manifest;
}, retry: _noRetry);

/// Finds the lake of a point; null without a manifest. Outlines that cannot
/// be read or verified stay an error and are read again later, like the
/// manifest.
final lakeLocatorProvider = FutureProvider<LakeLocator?>((ref) async {
  final manifest = await ref.watch(lakePackManifestProvider.future);
  if (manifest == null) return null;
  try {
    final outlines = await ref
        .watch(lakePackClientProvider)
        .fetchOutlines(manifest);
    return LakeLocator(manifest: manifest, outlines: outlines);
  } on LakePackException {
    _readAgainLater(ref);
    rethrow;
  }
}, retry: _noRetry);

/// The lake pack water a point (a dive site) lies in or next to.
final lakeAtProvider = FutureProvider.autoDispose.family<LakeWater?, GeoPoint>((
  ref,
  point,
) async {
  final locator = await ref.watch(lakeLocatorProvider.future);
  return locator?.waterAt(point);
});

/// Where the pack has waters, known without the network, so a bathymetry
/// request elsewhere never waits on the manifest: the last manifest read on
/// this device, or release v0's region before any was read. Stored per
/// device; it describes published data, not the diver.
class LakePackExtentsNotifier extends Notifier<LakePackExtents> {
  static const _key = 'lake_pack_extents';

  @override
  LakePackExtents build() =>
      LakePackExtents.decode(
        ref.read(sharedPreferencesProvider).getString(_key),
      ) ??
      LakePackExtents.releaseV0;

  static const _seenKey = 'lake_pack_waters_seen';

  /// Takes the extents of [manifest], for this launch and the next ones,
  /// and returns those of its waters this device has not seen before: the
  /// bathymetry cache drops older answers there once, so the pack serves
  /// them (a cache-wide generation bump would have dropped every grid).
  List<LakeBbox> remember(LakePackManifest manifest) {
    final prefs = ref.read(sharedPreferencesProvider);
    final extents = LakePackExtents.of(manifest);
    state = extents;
    prefs.setString(_key, extents.encode()).ignore();
    final seen = {...?prefs.getStringList(_seenKey)};
    final fresh = [
      for (final w in manifest.waters)
        if (!seen.contains(w.id)) w,
    ];
    if (fresh.isNotEmpty) {
      prefs.setStringList(_seenKey, [
        ...seen,
        for (final w in fresh) w.id,
      ]).ignore();
    }
    return [for (final w in fresh) w.bbox];
  }
}

final lakePackExtentsProvider =
    NotifierProvider<LakePackExtentsNotifier, LakePackExtents>(
      LakePackExtentsNotifier.new,
    );

/// How long the lake pack providers wait before reading again after a
/// failure.
const lakePackRetryDelay = Duration(minutes: 1);

/// Fails at once; [_readAgainLater] schedules the next read.
Duration? _noRetry(int retryCount, Object error) => null;

void _readAgainLater(Ref ref) {
  final timer = Timer(lakePackRetryDelay, ref.invalidateSelf);
  ref.onDispose(timer.cancel);
}
