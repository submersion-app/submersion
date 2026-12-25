import 'package:equatable/equatable.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

/// A dive site as SSI's dive site locator lists it (issue #5659): what its
/// public page says that a site here can take.
class SsiDiveSite extends Equatable {
  const SsiDiveSite({
    required this.id,
    this.name,
    this.location,
    required this.pageUrl,
  });

  /// SSI's number for the site, as digits.
  final String id;

  /// Null when the page names no site.
  final String? name;

  /// Null when the page gives no position that can be used.
  final GeoPoint? location;

  /// The site's page on the locator.
  final Uri pageUrl;

  @override
  List<Object?> get props => [id, name, location, pageUrl];
}
