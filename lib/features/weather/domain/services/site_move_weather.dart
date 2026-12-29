import 'package:submersion/core/utils/geo_math.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

/// What a saved change of a site's coordinates means for the weather of the
/// dives there (issue #6273).
enum SiteMoveWeather {
  /// The coordinates did not change, moved only a little, or were removed.
  none,

  /// The site has coordinates for the first time: weather that could not be
  /// fetched before now can be.
  offerFetch,

  /// The site moved far: weather fetched for the old place may be wrong.
  askToReplace,
}

/// What saving a site at [after], from [before], means for its dives'
/// weather. A move of more than [farMeters] counts as far.
SiteMoveWeather siteMoveWeather({
  required GeoPoint? before,
  required GeoPoint? after,
  required double farMeters,
}) {
  if (after == null) return SiteMoveWeather.none;
  if (before == null) return SiteMoveWeather.offerFetch;
  return distanceMeters(before, after) > farMeters
      ? SiteMoveWeather.askToReplace
      : SiteMoveWeather.none;
}
