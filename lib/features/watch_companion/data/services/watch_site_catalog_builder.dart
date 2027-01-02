import 'package:submersion/features/dive_sites/data/repositories/site_feature_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/watch_companion/domain/entities/watch_site_catalog.dart';

/// Builds the site list the watch offers as compass targets (issue #637):
/// every site the diver can see that has a position, with its bearing to
/// shore and the points placed on its map.
class WatchSiteCatalogBuilder {
  WatchSiteCatalogBuilder({
    required SiteRepository sites,
    required SiteFeatureRepository features,
  }) : _sites = sites,
       _features = features;

  final SiteRepository _sites;
  final SiteFeatureRepository _features;

  Future<WatchSiteCatalog> build({required String diverId}) async {
    final placed = [
      for (final site in await _sites.getAllSites(diverId: diverId))
        if (site.location != null) site,
    ];
    final featuresBySite = await _features.getFeaturesForSites([
      for (final site in placed) site.id,
    ]);
    return WatchSiteCatalog([
      for (final site in placed)
        WatchSite(
          id: site.id,
          name: site.name,
          position: site.location!,
          shoreBearingDeg: site.shoreBearingDeg,
          features: [
            for (final feature in featuresBySite[site.id] ?? const [])
              WatchSiteFeature(
                id: feature.id,
                name: feature.name,
                type: feature.typeName,
                position: GeoPoint(feature.latitude, feature.longitude),
              ),
          ],
        ),
    ]);
  }
}
