import 'package:equatable/equatable.dart';

/// A place OpenStreetMap found for a dive center's name (issue #4663).
///
/// Every detail is optional: most places carry an address, and fewer than
/// half carry contact details.
class OsmPlace extends Equatable {
  const OsmPlace({
    required this.name,
    required this.isDiveBusiness,
    this.street,
    this.city,
    this.stateProvince,
    this.postalCode,
    this.country,
    this.latitude,
    this.longitude,
    this.phone,
    this.whatsapp,
    this.email,
    this.website,
    this.openingHours,
  });

  final String name;

  /// Whether OpenStreetMap tags it as a dive center, shop or club, rather
  /// than as the hotel or bar the center shares an address with.
  final bool isDiveBusiness;

  final String? street;
  final String? city;
  final String? stateProvince;
  final String? postalCode;
  final String? country;

  /// Both or neither of [latitude] and [longitude] are set.
  final double? latitude;
  final double? longitude;

  final String? phone;
  final String? whatsapp;
  final String? email;
  final String? website;

  /// OpenStreetMap's own text, such as `Mo-Fr 10:00-18:00`.
  final String? openingHours;

  /// The address on one line, leaving out what is not known.
  String get addressLine =>
      [street, city, stateProvince, country].nonNulls.join(', ');

  @override
  List<Object?> get props => [
    name,
    isDiveBusiness,
    street,
    city,
    stateProvince,
    postalCode,
    country,
    latitude,
    longitude,
    phone,
    whatsapp,
    email,
    website,
    openingHours,
  ];
}
