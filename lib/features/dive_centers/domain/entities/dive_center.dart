import 'dart:typed_data';

import 'package:equatable/equatable.dart';

import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/features/dive_centers/domain/affiliation_numbers.dart';

/// Represents a dive center/operator
class DiveCenter extends Equatable {
  final String id;
  final String? diverId;
  final String name;
  final String? street; // Street address
  final String? city;
  final String? stateProvince; // State, province, or region
  final String? postalCode;
  final double? latitude;
  final double? longitude;
  final String? country;
  final String? phone;

  /// WhatsApp number or link (v650, issue #5660), as typed; `whatsAppUri`
  /// reads the chat it opens.
  final String? whatsapp;
  final String? email;
  final String? website;
  final List<String> affiliations; // PADI, SSI, etc.

  /// The number each agency gives this center (v590, issue #5661), by its
  /// name in [affiliations]. An affiliation with no number has no entry.
  final Map<String, String> affiliationNumbers;
  final double? rating;
  final String notes;

  /// Fill hours (v249), minutes after local midnight: when the station fills
  /// cylinders, for the trip fill forecast's deadline. Both or neither.
  final int? fillOpensAt;
  final int? fillClosesAt;

  /// When the center is open, day by day (v570, issue #4667); null when not
  /// recorded. Apart from the fill hours, which the forecast reads.
  final OpeningHours? openingHours;

  /// Out of business (v313, #3379). Kept for past dives and statistics, but
  /// never offered as a nearby center in the picker.
  final bool isPermanentlyClosed;

  /// Logo (v373, #4460): a 512x512 square JPEG from the profile photo codec,
  /// or null to draw the store icon. Pass the repository's instance through
  /// unchanged: avatar image caching is keyed by its identity.
  final Uint8List? logo;

  /// Stamp (v500, #6013): the center's stamp as a one-colour SVG document
  /// written by the stamp vectorizer, or null when the diver has none.
  /// Validate it with `StampSvg.parse` before drawing it: it can arrive by
  /// sync or restore.
  final String? stampSvg;

  /// When the diver last checked the price list (v414, issue #5286): UTC
  /// midnight of that day, or null when never set.
  final DateTime? pricesAsOf;
  final DateTime createdAt;
  final DateTime updatedAt;

  const DiveCenter({
    required this.id,
    this.diverId,
    required this.name,
    this.street,
    this.city,
    this.stateProvince,
    this.postalCode,
    this.latitude,
    this.longitude,
    this.country,
    this.phone,
    this.whatsapp,
    this.email,
    this.website,
    this.affiliations = const [],
    this.affiliationNumbers = const {},
    this.rating,
    this.notes = '',
    this.fillOpensAt,
    this.fillClosesAt,
    this.openingHours,
    this.isPermanentlyClosed = false,
    this.logo,
    this.stampSvg,
    this.pricesAsOf,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Check if dive center has location coordinates
  bool get hasCoordinates => latitude != null && longitude != null;

  /// Check if dive center has a street address
  bool get hasStreetAddress =>
      street != null ||
      city != null ||
      stateProvince != null ||
      postalCode != null;

  /// Get display location (city or country)
  String? get displayLocation => city ?? country;

  /// Get formatted street address (multi-line)
  String? get formattedAddress {
    final parts = <String>[];
    if (street != null && street!.isNotEmpty) parts.add(street!);

    // Build city/state/postal line
    final cityLine = <String>[];
    if (city != null && city!.isNotEmpty) cityLine.add(city!);
    if (stateProvince != null && stateProvince!.isNotEmpty) {
      cityLine.add(stateProvince!);
    }
    if (postalCode != null && postalCode!.isNotEmpty) {
      cityLine.add(postalCode!);
    }
    if (cityLine.isNotEmpty) parts.add(cityLine.join(', '));

    if (country != null && country!.isNotEmpty) parts.add(country!);

    return parts.isEmpty ? null : parts.join('\n');
  }

  /// Get full location string (city, state/province, country)
  String? get fullLocationString {
    final parts = <String>[];
    if (city != null && city!.isNotEmpty) parts.add(city!);
    if (stateProvince != null && stateProvince!.isNotEmpty) {
      parts.add(stateProvince!);
    }
    if (country != null && country!.isNotEmpty) parts.add(country!);
    return parts.isEmpty ? null : parts.join(', ');
  }

  /// Get affiliations as display string
  String get affiliationsDisplay =>
      affiliations.isEmpty ? '' : affiliations.join(', ');

  /// [affiliation] with the number its agency gives this center, such as
  /// "SSI #810100", or its name alone when it has none.
  String affiliationLabel(String affiliation) =>
      affiliationWithNumber(affiliation, affiliationNumbers[affiliation] ?? '');

  /// Create a copy with updated fields
  DiveCenter copyWith({
    String? id,
    String? diverId,
    String? name,
    String? street,
    String? city,
    String? stateProvince,
    String? postalCode,
    double? latitude,
    double? longitude,
    String? country,
    String? phone,
    String? whatsapp,
    String? email,
    String? website,
    List<String>? affiliations,
    Map<String, String>? affiliationNumbers,
    double? rating,
    String? notes,
    Object? fillOpensAt = _undefined,
    Object? fillClosesAt = _undefined,
    Object? openingHours = _undefined,
    bool? isPermanentlyClosed,
    Object? logo = _undefined,
    Object? stampSvg = _undefined,
    Object? pricesAsOf = _undefined,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return DiveCenter(
      id: id ?? this.id,
      diverId: diverId ?? this.diverId,
      name: name ?? this.name,
      street: street ?? this.street,
      city: city ?? this.city,
      stateProvince: stateProvince ?? this.stateProvince,
      postalCode: postalCode ?? this.postalCode,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      country: country ?? this.country,
      phone: phone ?? this.phone,
      whatsapp: whatsapp ?? this.whatsapp,
      email: email ?? this.email,
      website: website ?? this.website,
      affiliations: affiliations ?? this.affiliations,
      affiliationNumbers: affiliationNumbers ?? this.affiliationNumbers,
      rating: rating ?? this.rating,
      notes: notes ?? this.notes,
      fillOpensAt: fillOpensAt == _undefined
          ? this.fillOpensAt
          : fillOpensAt as int?,
      fillClosesAt: fillClosesAt == _undefined
          ? this.fillClosesAt
          : fillClosesAt as int?,
      openingHours: openingHours == _undefined
          ? this.openingHours
          : openingHours as OpeningHours?,
      isPermanentlyClosed: isPermanentlyClosed ?? this.isPermanentlyClosed,
      logo: logo == _undefined ? this.logo : logo as Uint8List?,
      stampSvg: stampSvg == _undefined ? this.stampSvg : stampSvg as String?,
      pricesAsOf: pricesAsOf == _undefined
          ? this.pricesAsOf
          : pricesAsOf as DateTime?,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Create a new empty dive center
  factory DiveCenter.empty() {
    final now = DateTime.now();
    return DiveCenter(id: '', name: '', createdAt: now, updatedAt: now);
  }

  @override
  List<Object?> get props => [
    id,
    diverId,
    name,
    street,
    city,
    stateProvince,
    postalCode,
    latitude,
    longitude,
    country,
    phone,
    whatsapp,
    email,
    website,
    affiliations,
    affiliationNumbers,
    rating,
    notes,
    fillOpensAt,
    fillClosesAt,
    openingHours,
    isPermanentlyClosed,
    logo,
    stampSvg,
    pricesAsOf,
    createdAt,
    updatedAt,
  ];
}

// Sentinel value for distinguishing null from undefined in copyWith
const _undefined = Object();
