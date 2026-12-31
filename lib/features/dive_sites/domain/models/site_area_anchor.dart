import 'package:equatable/equatable.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

/// Where a dive with no GPS of its own probably was, taken from the trip it
/// belongs to: the trip's sites lead the site picker's "Nearby" section, and
/// [point] is where "near here" is measured from.
///
/// An inferred place, not a measured one. A list built on it is sorted by
/// name, with no distances shown: distance from another dive's site says
/// little about this dive.
class SiteAreaAnchor extends Equatable {
  const SiteAreaAnchor({this.point, this.placeLabel, this.siteIds = const {}});

  /// The site of the trip's dive nearest in time that has coordinates; null
  /// when none of the trip's sites has any.
  final GeoPoint? point;

  /// The [point] site's island, else its region, else its country; null
  /// when it names none.
  final String? placeLabel;

  /// Every site of the trip's dives, located or not.
  final Set<String> siteIds;

  @override
  List<Object?> get props => [point, placeLabel, siteIds];
}
