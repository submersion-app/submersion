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

/// The published lake pack manifest; null when none is published, its
/// schema is too new or broken, or on the web (release assets send no CORS
/// headers, issue #1511). Network failures stay errors, so Riverpod retries
/// them instead of keeping the pack off until the app restarts.
final lakePackManifestProvider = FutureProvider<LakePackManifest?>((ref) async {
  if (kIsWeb) return null;
  try {
    return await ref.watch(lakePackClientProvider).fetchManifest();
  } on LakePackException catch (e) {
    if (_transient(e)) rethrow;
    _log.warning('Lake pack manifest unusable: $e');
    return null;
  }
});

/// Finds the lake of a point; null without a manifest or usable outlines.
final lakeLocatorProvider = FutureProvider<LakeLocator?>((ref) async {
  final manifest = await ref.watch(lakePackManifestProvider.future);
  if (manifest == null) return null;
  try {
    final outlines = await ref
        .watch(lakePackClientProvider)
        .fetchOutlines(manifest);
    return LakeLocator(manifest: manifest, outlines: outlines);
  } on LakePackException catch (e) {
    if (_transient(e)) rethrow;
    _log.warning('Lake outlines unusable: $e');
    return null;
  }
});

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

  /// Takes the extents of [manifest], for this launch and the next ones.
  void remember(LakePackManifest manifest) {
    final extents = LakePackExtents.of(manifest);
    state = extents;
    ref
        .read(sharedPreferencesProvider)
        .setString(_key, extents.encode())
        .ignore();
  }
}

final lakePackExtentsProvider =
    NotifierProvider<LakePackExtentsNotifier, LakePackExtents>(
      LakePackExtentsNotifier.new,
    );

bool _transient(LakePackException e) =>
    e.reason == LakePackFailure.network ||
    e.reason == LakePackFailure.httpStatus;
