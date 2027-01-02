import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:equatable/equatable.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

/// A point a diver placed on a site's map, as the watch offers it as a
/// target: a mooring, an entry, a wreck.
class WatchSiteFeature extends Equatable {
  const WatchSiteFeature({
    required this.id,
    required this.name,
    required this.type,
    required this.position,
  });

  final String id;

  /// May be empty; the watch then shows the type.
  final String name;

  /// The feature's type name ("mooring", "wreck", ...).
  final String type;
  final GeoPoint position;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'type': type,
    'lat': position.latitude,
    'lon': position.longitude,
  };

  @override
  List<Object?> get props => [id, name, type, position];
}

/// A dive site with a position, as the watch offers it as a target.
class WatchSite extends Equatable {
  const WatchSite({
    required this.id,
    required this.name,
    required this.position,
    this.shoreBearingDeg,
    this.features = const [],
  });

  final String id;
  final String name;
  final GeoPoint position;

  /// Magnetic degrees from the water back to shore, when the diver set one.
  final double? shoreBearingDeg;
  final List<WatchSiteFeature> features;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'lat': position.latitude,
    'lon': position.longitude,
    if (shoreBearingDeg != null) 'shoreBearingDeg': shoreBearingDeg,
    'features': [for (final feature in features) feature.toJson()],
  };

  @override
  List<Object?> get props => [id, name, position, shoreBearingDeg, features];
}

/// The bound diver's sites for the watch (issue #637, wire format 1).
///
/// The whole list goes to the watch, which picks the nearest with its own
/// GPS, so it is right wherever the diver has travelled without the phone
/// knowing. Sites and features are kept sorted by id, so the same list
/// always has the same [hash] and is sent once.
class WatchSiteCatalog {
  WatchSiteCatalog(List<WatchSite> sites)
    : sites = List.unmodifiable(
        [
          for (final site in sites)
            WatchSite(
              id: site.id,
              name: site.name,
              position: site.position,
              shoreBearingDeg: site.shoreBearingDeg,
              features: List.unmodifiable(
                [...site.features]..sort((a, b) => a.id.compareTo(b.id)),
              ),
            ),
        ]..sort((a, b) => a.id.compareTo(b.id)),
      );

  final List<WatchSite> sites;

  static const wireVersion = 1;

  late final String _sitesJson = jsonEncode([
    for (final site in sites) site.toJson(),
  ]);

  /// SHA-256 of the sites as they are sent.
  late final String hash = sha256.convert(utf8.encode(_sitesJson)).toString();

  String toJsonString() =>
      '{"v":$wireVersion,"hash":"$hash","sites":$_sitesJson}';
}
