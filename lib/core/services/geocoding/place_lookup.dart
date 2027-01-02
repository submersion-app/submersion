import 'package:submersion/core/services/geocoding/water_evidence.dart';

/// What a reverse geocode of one coordinate found.
///
/// Every field is optional: a point in open sea has no locality, a point on
/// land has no body of water. [networkFailed] is true when the lookup could
/// not reach the geocoder at all, so a caller iterating many sites can stop
/// early instead of collecting one failure per site.
class PlaceLookup {
  const PlaceLookup({
    this.country,
    this.countryCode,
    this.region,
    this.locality,
    this.bodyOfWater,
    this.water,
    this.networkFailed = false,
    this.bodyOfWaterUnknown = false,
    this.addressUnknown = false,
  });

  const PlaceLookup.empty() : this();

  const PlaceLookup.unavailable() : this(networkFailed: true);

  final String? country;

  /// The geocoder's ISO 3166-1 alpha-2 code for [country], upper-cased,
  /// when it gave one (issue #4426).
  final String? countryCode;
  final String? region;
  final String? locality;
  final String? bodyOfWater;

  /// What the position says about the kind of water (issue #6387).
  final WaterEvidence? water;
  final bool networkFailed;

  /// True when the body-of-water lookup itself failed (a throttled or
  /// unreachable natural layer), so an empty [bodyOfWater] means "not
  /// asked", not "no water here". The address fields are unaffected.
  final bool bodyOfWaterUnknown;

  /// True when the address request reached the geocoder but failed in a way
  /// it could not classify (a TLS error, a malformed or stalled response),
  /// so empty [country], [region] and [locality] mean "not answered", not
  /// "nothing here". A body of water may still be present: the bundled sea
  /// table answers without the network.
  final bool addressUnknown;

  bool get isEmpty =>
      country == null &&
      region == null &&
      locality == null &&
      bodyOfWater == null &&
      water == null;

  PlaceLookup copyWith({
    String? bodyOfWater,
    WaterEvidence? water,
    bool? bodyOfWaterUnknown,
  }) => PlaceLookup(
    country: country,
    countryCode: countryCode,
    region: region,
    locality: locality,
    bodyOfWater: bodyOfWater ?? this.bodyOfWater,
    water: water ?? this.water,
    networkFailed: networkFailed,
    bodyOfWaterUnknown: bodyOfWaterUnknown ?? this.bodyOfWaterUnknown,
    addressUnknown: addressUnknown,
  );

  @override
  String toString() =>
      'PlaceLookup(country: $country, countryCode: $countryCode, region: $region, locality: $locality, '
      'bodyOfWater: $bodyOfWater, water: $water, networkFailed: $networkFailed, '
      'bodyOfWaterUnknown: $bodyOfWaterUnknown, '
      'addressUnknown: $addressUnknown)';
}
