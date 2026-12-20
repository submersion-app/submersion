import 'package:equatable/equatable.dart';

/// Where a [TripMapPoint] comes from.
enum TripMapPointKind {
  /// The site of one of the trip's dives, logged or planned.
  diveSite,

  /// A site on the trip's wish list.
  wishedSite,

  /// An itinerary day's port or anchorage.
  itineraryStop,
}

/// One place a trip is drawn at on a map (issue #5886). A trip has no
/// coordinates of its own, so its places come from its dives' sites, its
/// wished sites and its itinerary days that carry a position.
class TripMapPoint extends Equatable {
  const TripMapPoint({
    required this.tripId,
    required this.latitude,
    required this.longitude,
    required this.kind,
    required this.label,
    this.siteId,
    this.date,
  });

  /// The trip the point is drawn for: a larger trip also holds its side
  /// trips' points under its own id.
  final String tripId;
  final double latitude;
  final double longitude;
  final TripMapPointKind kind;

  /// The site's name, or the port's.
  final String label;

  /// The dive site, for a site point; null for an itinerary stop.
  final String? siteId;

  /// The itinerary day's date, for a stop; null for a site.
  final DateTime? date;

  bool get isStop => kind == TripMapPointKind.itineraryStop;

  @override
  List<Object?> get props => [
    tripId,
    latitude,
    longitude,
    kind,
    label,
    siteId,
    date,
  ];
}

/// One trip's places compared by value: every reload reads them into new
/// lists, and a card that watches its own trip's places rebuilds only when
/// they really change (issue #5886).
class TripMapPlaces extends Equatable {
  const TripMapPlaces(this.points);

  final List<TripMapPoint> points;

  @override
  List<Object?> get props => [points];
}
