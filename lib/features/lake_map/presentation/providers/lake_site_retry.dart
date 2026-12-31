import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/application/spatial_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_feature_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_providers.dart';

/// Loads a failed [lakeSiteOverlayProvider] again, down to its source: a
/// provider keeps the error it ended in, so reloading the overlay alone
/// would read the same error back.
///
/// Only what failed is reloaded; the rest is shared with other screens.
void retryLakeSiteOverlay(WidgetRef ref, SiteSeascapeRequest request) {
  final siteId = request.siteId;
  // The played back variant draws no other dive, so it reads none.
  if (!request.isolatePaths && ref.exists(divesProvider)) {
    for (final dive in ref.read(divesProvider).value ?? const <Dive>[]) {
      if (dive.site?.id == siteId) _reloadPath(ref, dive.id);
    }
    _reloadFailed(ref, divesProvider);
  }
  _reloadFailed(ref, siteProvider(siteId));
  _reloadFailed(ref, siteFeaturesProvider(siteId));
  _reloadFailed(ref, sitesProvider);
  // The lake the overlay took its sites from, whatever the scene stands
  // on: a site in a pack lake drawn on its sea terrain still lists the
  // lake's sites.
  final lake = siteLakeProvider(siteId);
  final water = ref.exists(lake) ? ref.read(lake).value : null;
  _reloadFailed(ref, lake);
  if (water != null) _reloadFailed(ref, lakeSitesProvider(water.id));
  ref.invalidate(lakeSiteOverlayProvider(request));
}

/// What a dive's path is made of: its linked routes, else its own profile.
void _reloadPath(WidgetRef ref, String diveId) {
  final routes = navTracksForDiveProvider(diveId);
  if (ref.exists(routes)) {
    for (final route in ref.read(routes).value ?? const <NavTrack>[]) {
      _reloadFailed(ref, navTrackByIdProvider(route.id));
      _reloadFailed(ref, navTrackWithMarkersProvider(route.id));
    }
    _reloadFailed(ref, routes);
  }
  _reloadFailed(ref, primaryNavTrackForDiveProvider(diveId));
  _reloadFailed(ref, diveProvider(diveId));
  _reloadFailed(ref, sourceProfilesProvider(diveId));
  _reloadFailed(ref, spatialReckonedPathProvider(diveId));
}

void _reloadFailed(WidgetRef ref, FutureProvider<Object?> provider) {
  if (ref.exists(provider) && ref.read(provider).hasError) {
    ref.invalidate(provider);
  }
}
