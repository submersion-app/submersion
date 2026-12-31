import 'package:equatable/equatable.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_retry.dart';
import 'package:submersion/features/lake_map/presentation/providers/sea_terrain_providers.dart';

/// What a lake scene is opened on: a dive site, or a bare position for a
/// dive that has none (issue #6203). Says where the scene reads its overlay
/// and the path played back in it from.
sealed class LakeSceneSubject extends Equatable {
  const LakeSceneSubject();

  /// The site the scene belongs to; null for a bare position.
  String? get siteId;

  /// Where the scene is, whatever it plays: another place is another scene,
  /// another path in the same place is not.
  Object get place;

  FutureProvider<LakeSiteOverlay?> get overlay;

  /// The path played back; null when the scene plays none.
  FutureProvider<LakeActivePath?>? get activePath;

  /// Loads a failed [overlay] again.
  void retry(WidgetRef ref);
}

class LakeSiteSubject extends LakeSceneSubject {
  const LakeSiteSubject(this.siteId, {this.path});

  @override
  final String siteId;
  final SiteActivePathOverlayRequest? path;

  @override
  Object get place => siteId;

  SiteSeascapeRequest get _request =>
      (siteId: siteId, isolatePaths: path != null);

  @override
  FutureProvider<LakeSiteOverlay?> get overlay =>
      lakeSiteOverlayProvider(_request);

  @override
  FutureProvider<LakeActivePath?>? get activePath => switch (path) {
    null => null,
    final path => lakeActivePathProvider(path),
  };

  @override
  void retry(WidgetRef ref) => retryLakeSiteOverlay(ref, _request);

  @override
  List<Object?> get props => [siteId, path];
}

/// A path as it was last drawn; null for a dive found to have none. One is
/// equal to itself alone, so that a long path is never compared.
class HeldLakePath {
  const HeldLakePath(this.path);

  final LakeActivePath? path;
}

class LakePositionSubject extends LakeSceneSubject {
  const LakePositionSubject(this.position, {required this.path, this.held});

  final GeoPoint position;
  final ActivePathRef path;

  /// Drawn in place of what [path] names now: a dive that is moving to
  /// another place keeps the path that belongs to the terrain still shown.
  final HeldLakePath? held;

  @override
  String? get siteId => null;

  @override
  Object get place => position;

  @override
  FutureProvider<LakeSiteOverlay?> get overlay =>
      lakePositionOverlayProvider(position);

  @override
  FutureProvider<LakeActivePath?> get activePath => switch (held) {
    null => lakePositionPathProvider((position: position, path: path)),
    final held => _heldPathProvider(held),
  };

  @override
  void retry(WidgetRef ref) {
    // Down to the source: a provider keeps the error it ended in. The lake
    // is the one the overlay took its sites from.
    final lake = positionLakeProvider(position);
    final water = ref.exists(lake) ? ref.read(lake).value : null;
    for (final source in [
      sitesProvider,
      if (water != null) lakeSitesProvider(water.id),
    ]) {
      if (ref.exists(source) && ref.read(source).hasError) {
        ref.invalidate(source);
      }
    }
    ref.invalidate(lakePositionOverlayProvider(position));
  }

  @override
  List<Object?> get props => [position, path, held];
}

/// The lake renderer's view of a bare position: the diver's own sites in
/// its pack lake, or nearby at sea, and neither features nor other dives,
/// which both belong to a site.
final lakePositionOverlayProvider = FutureProvider.autoDispose
    .family<LakeSiteOverlay?, GeoPoint>((ref, position) async {
      final water = await ref.watch(positionLakeProvider(position).future);
      return LakeSiteOverlay(
        water: water,
        center: position,
        paths: const [],
        sites: await ref.watch(
          water == null
              ? sitesNearProvider(position).future
              : lakeSitesProvider(water.id).future,
        ),
        features: const [],
      );
    });

/// Not async: a held path is there in the frame that asks for it.
final _heldPathProvider = FutureProvider.autoDispose
    .family<LakeActivePath?, HeldLakePath>((ref, held) => held.path);

/// [lakeActivePathProvider] for a scene opened at a bare position.
final lakePositionPathProvider = FutureProvider.autoDispose
    .family<LakeActivePath?, ({GeoPoint position, ActivePathRef path})>(
      (ref, request) => lakeActivePathFrom(ref, request.path, request.position),
    );
