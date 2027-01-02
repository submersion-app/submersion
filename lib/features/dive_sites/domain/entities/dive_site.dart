import 'package:equatable/equatable.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_catalogue_answers.dart';

/// Site difficulty levels
enum SiteDifficulty {
  beginner,
  intermediate,
  advanced,
  technical;

  String get displayName {
    switch (this) {
      case SiteDifficulty.beginner:
        return 'Beginner';
      case SiteDifficulty.intermediate:
        return 'Intermediate';
      case SiteDifficulty.advanced:
        return 'Advanced';
      case SiteDifficulty.technical:
        return 'Technical';
    }
  }

  static SiteDifficulty? fromString(String? value) {
    if (value == null) return null;
    return SiteDifficulty.values.cast<SiteDifficulty?>().firstWhere(
      (e) => e?.name == value.toLowerCase(),
      orElse: () => null,
    );
  }
}

/// Dive site/location entity
class DiveSite extends Equatable {
  final String id;
  final String? diverId;
  final String name;
  final String description;
  final GeoPoint? location;
  final double? minDepth; // meters - shallowest point of the site
  final double? maxDepth; // meters - deepest point of the site
  final SiteDifficulty? difficulty; // Site difficulty level
  final WaterType? waterType; // Salt / fresh / brackish
  final String? country;

  /// The country's ISO 3166-1 alpha-2 code (issue #4426): the geocoder's,
  /// or read from [country]. Null when neither named one.
  final String? countryCode;
  final String? region;
  final String? city;
  final String? island;
  final String? bodyOfWater;
  final List<String> photoIds;
  final double? rating; // 1-5 stars
  final String notes;
  final String? hazards; // Currents, boats, marine life warnings, etc.
  final String? accessNotes; // How to access the site, entry/exit points
  final String? mooringNumber; // Mooring buoy number for boat dives
  final String? parkingInfo; // Parking availability and tips

  /// Street address, free text that may span lines (issue #5073). Opens
  /// in a maps app ahead of the GPS pin.
  final String? address;

  /// Phone number for the site or its owner, as typed.
  final String? phone;
  final String? email;

  /// Website as typed; opened only through `parseWebLink`.
  final String? website;

  /// When the site is open; null when no hours are recorded.
  final OpeningHours? openingHours;
  final double?
  altitude; // Altitude above sea level in meters (for altitude diving)
  /// The ways into the water at this site (issues #1104, #2054), in enum
  /// order. Snapped onto a dive when the site is assigned only while there is
  /// exactly one ([soleEntryMethod]); the diver can always override it.
  final List<EntryMethod> entryMethods;

  /// The ways out of the water at this site. Empty means "same as entry".
  final List<EntryMethod> exitMethods;

  /// Compass bearing from the water back to shore, magnetic degrees 0-359
  /// as read on a diver's compass (issue #5686). Null when not set; 0 is
  /// north, a real bearing.
  final double? shoreBearingDeg;

  /// The dive types this site adds to a dive it is assigned to (issue
  /// #2026). Null follows the site's types and the diver's mapping; a list,
  /// even empty, replaces them.
  final List<String>? diveTypeIds;
  final bool isShared;

  /// The shared site library this site belongs to (issue #2567); null for a
  /// personal site.
  final String? sharedLibraryId;

  /// The photo chosen to stand for this site (issue #2023), or null. A soft
  /// reference: `CoverPhotoRepository` decides whether it still qualifies.
  /// Written only by the cover writer, never by a general save.
  final String? coverMediaId;

  /// The id of the built-in catalogue record this site was adopted from;
  /// null for a site the diver made by hand. It records where the site came
  /// from: written when the site is created, never by an ordinary edit.
  final String? catalogueId;

  /// What the diver has settled about catalogue records for this site:
  /// records it also stands for, records that are a different place, and
  /// details turned down. Like [catalogueId], never written by an
  /// ordinary edit.
  final SiteCatalogueAnswers catalogueAnswers;

  const DiveSite({
    required this.id,
    this.diverId,
    required this.name,
    this.description = '',
    this.location,
    this.minDepth,
    this.maxDepth,
    this.difficulty,
    this.waterType,
    this.country,
    this.countryCode,
    this.region,
    this.city,
    this.island,
    this.bodyOfWater,
    this.photoIds = const [],
    this.rating,
    this.notes = '',
    this.hazards,
    this.accessNotes,
    this.mooringNumber,
    this.parkingInfo,
    this.address,
    this.phone,
    this.email,
    this.website,
    this.openingHours,
    this.altitude,
    this.entryMethods = const [],
    this.exitMethods = const [],
    this.shoreBearingDeg,
    this.diveTypeIds,
    this.isShared = false,
    this.sharedLibraryId,
    this.coverMediaId,
    this.catalogueId,
    this.catalogueAnswers = SiteCatalogueAnswers.empty,
  });

  /// Whether this site belongs to a shared site library (issue #2567).
  bool get isLibrarySite => sharedLibraryId != null;

  /// Whether the site has anything about getting in and out: parking,
  /// access notes, a mooring, entry and exit methods, or a bearing to
  /// shore.
  bool get hasAccessInfo =>
      (parkingInfo?.isNotEmpty ?? false) ||
      (accessNotes?.isNotEmpty ?? false) ||
      (mooringNumber?.isNotEmpty ?? false) ||
      entryMethods.isNotEmpty ||
      exitMethods.isNotEmpty ||
      shoreBearingDeg != null;

  /// Whether the site has an address, phone, email or website.
  bool get hasContactInfo => [
    address,
    phone,
    email,
    website,
  ].any((value) => value?.trim().isNotEmpty ?? false);

  /// The site's entry method when it lists exactly one, else null: with
  /// several there is no telling which one a given dive used.
  EntryMethod? get soleEntryMethod =>
      entryMethods.length == 1 ? entryMethods.single : null;

  /// The site's exit method when it lists exactly one, else null.
  EntryMethod? get soleExitMethod =>
      exitMethods.length == 1 ? exitMethods.single : null;

  /// The town a site belongs to: its [city], falling back to its [island],
  /// trimmed; empty when neither is set.
  String get locality => localityOf(city: city, island: island);

  /// Compact one-line location formatted as `locality · region, country`.
  /// Locality prefers [city], falling back to [island]. [bodyOfWater] is
  /// intentionally excluded to keep list tiles and map popups tight.
  String get locationString => formatLocation(
    city: city,
    island: island,
    region: region,
    country: country,
  );

  /// [locality] for loose site parts, so a row that carries only these
  /// columns (the dive list's summary, issue #5277) names the same town.
  static String localityOf({String? city, String? island}) {
    final cityTrimmed = city?.trim() ?? '';
    return cityTrimmed.isNotEmpty ? cityTrimmed : (island?.trim() ?? '');
  }

  /// [locationString] for loose site parts, so the dive list's summary row
  /// reads exactly like the full site (issue #5277).
  static String formatLocation({
    String? city,
    String? island,
    String? region,
    String? country,
  }) {
    // Trim before testing meaningfulness and before rendering so whitespace-
    // only values (e.g. from imported/synced data) are ignored and the output
    // is normalized, consistent with the save/merge paths' trim().isNotEmpty.
    final locality = localityOf(city: city, island: island);
    final regionTrimmed = region?.trim() ?? '';
    final countryTrimmed = country?.trim() ?? '';
    final base = <String>[];
    if (regionTrimmed.isNotEmpty) base.add(regionTrimmed);
    if (countryTrimmed.isNotEmpty) base.add(countryTrimmed);
    final baseStr = base.join(', ');

    if (locality.isNotEmpty && baseStr.isNotEmpty) {
      return '$locality · $baseStr';
    }
    if (locality.isNotEmpty) return locality;
    return baseStr;
  }

  bool get hasCoordinates => location != null;

  /// Depth range string (min - max)
  String? get depthRange {
    if (minDepth == null && maxDepth == null) return null;
    if (minDepth != null && maxDepth != null) {
      return '${minDepth!.toStringAsFixed(0)}-${maxDepth!.toStringAsFixed(0)}m';
    }
    if (minDepth != null) return '${minDepth!.toStringAsFixed(0)}m+';
    return 'up to ${maxDepth!.toStringAsFixed(0)}m';
  }

  DiveSite copyWith({
    String? id,
    String? diverId,
    String? name,
    String? description,
    GeoPoint? location,
    double? minDepth,
    double? maxDepth,
    SiteDifficulty? difficulty,
    WaterType? waterType,
    String? country,
    String? countryCode,
    String? region,
    String? city,
    String? island,
    String? bodyOfWater,
    List<String>? photoIds,
    double? rating,
    String? notes,
    String? hazards,
    String? accessNotes,
    String? mooringNumber,
    String? parkingInfo,
    String? address,
    String? phone,
    String? email,
    String? website,
    OpeningHours? openingHours,
    double? altitude,
    List<EntryMethod>? entryMethods,
    List<EntryMethod>? exitMethods,
    double? shoreBearingDeg,
    bool clearShoreBearingDeg = false,
    List<String>? diveTypeIds,
    bool clearDiveTypeIds = false,
    bool? isShared,
    String? sharedLibraryId,
    bool clearSharedLibraryId = false,
    String? coverMediaId,
    bool clearCoverMediaId = false,
    String? catalogueId,
    bool clearCatalogueId = false,
    SiteCatalogueAnswers? catalogueAnswers,
    bool clearRating = false,
    bool clearLocation = false,
    bool clearMinDepth = false,
    bool clearMaxDepth = false,
    bool clearDifficulty = false,
    bool clearWaterType = false,
    bool clearCountry = false,
    bool clearCountryCode = false,
    bool clearRegion = false,
    bool clearCity = false,
    bool clearIsland = false,
    bool clearBodyOfWater = false,
    bool clearHazards = false,
    bool clearAccessNotes = false,
    bool clearMooringNumber = false,
    bool clearParkingInfo = false,
    bool clearAddress = false,
    bool clearPhone = false,
    bool clearEmail = false,
    bool clearWebsite = false,
    bool clearOpeningHours = false,
    bool clearAltitude = false,
  }) {
    return DiveSite(
      id: id ?? this.id,
      diverId: diverId ?? this.diverId,
      name: name ?? this.name,
      description: description ?? this.description,
      location: clearLocation ? null : location ?? this.location,
      minDepth: clearMinDepth ? null : minDepth ?? this.minDepth,
      maxDepth: clearMaxDepth ? null : maxDepth ?? this.maxDepth,
      difficulty: clearDifficulty ? null : difficulty ?? this.difficulty,
      waterType: clearWaterType ? null : waterType ?? this.waterType,
      country: clearCountry ? null : country ?? this.country,
      // A code names its country: clearing the country clears it too.
      countryCode: clearCountry || clearCountryCode
          ? null
          : countryCode ?? this.countryCode,
      region: clearRegion ? null : region ?? this.region,
      city: clearCity ? null : city ?? this.city,
      island: clearIsland ? null : island ?? this.island,
      bodyOfWater: clearBodyOfWater ? null : bodyOfWater ?? this.bodyOfWater,
      photoIds: photoIds ?? this.photoIds,
      rating: clearRating ? null : rating ?? this.rating,
      notes: notes ?? this.notes,
      hazards: clearHazards ? null : hazards ?? this.hazards,
      accessNotes: clearAccessNotes ? null : accessNotes ?? this.accessNotes,
      mooringNumber: clearMooringNumber
          ? null
          : mooringNumber ?? this.mooringNumber,
      parkingInfo: clearParkingInfo ? null : parkingInfo ?? this.parkingInfo,
      address: clearAddress ? null : address ?? this.address,
      phone: clearPhone ? null : phone ?? this.phone,
      email: clearEmail ? null : email ?? this.email,
      website: clearWebsite ? null : website ?? this.website,
      openingHours: clearOpeningHours
          ? null
          : openingHours ?? this.openingHours,
      altitude: clearAltitude ? null : altitude ?? this.altitude,
      entryMethods: entryMethods ?? this.entryMethods,
      diveTypeIds: clearDiveTypeIds ? null : diveTypeIds ?? this.diveTypeIds,
      exitMethods: exitMethods ?? this.exitMethods,
      shoreBearingDeg: clearShoreBearingDeg
          ? null
          : shoreBearingDeg ?? this.shoreBearingDeg,
      isShared: isShared ?? this.isShared,
      sharedLibraryId: clearSharedLibraryId
          ? null
          : (sharedLibraryId ?? this.sharedLibraryId),
      coverMediaId: clearCoverMediaId
          ? null
          : (coverMediaId ?? this.coverMediaId),
      catalogueId: clearCatalogueId ? null : (catalogueId ?? this.catalogueId),
      catalogueAnswers: catalogueAnswers ?? this.catalogueAnswers,
    );
  }

  @override
  List<Object?> get props => [
    id,
    diverId,
    name,
    description,
    location,
    minDepth,
    maxDepth,
    difficulty,
    waterType,
    country,
    countryCode,
    region,
    city,
    island,
    bodyOfWater,
    photoIds,
    rating,
    notes,
    hazards,
    accessNotes,
    mooringNumber,
    parkingInfo,
    address,
    phone,
    email,
    website,
    openingHours,
    altitude,
    entryMethods,
    exitMethods,
    shoreBearingDeg,
    diveTypeIds,
    isShared,
    sharedLibraryId,
    coverMediaId,
    catalogueId,
    catalogueAnswers,
  ];
}

/// Geographic coordinates
class GeoPoint extends Equatable {
  final double latitude;
  final double longitude;

  const GeoPoint(this.latitude, this.longitude);

  @override
  List<Object?> get props => [latitude, longitude];

  @override
  String toString() =>
      '${latitude.toStringAsFixed(6)}, ${longitude.toStringAsFixed(6)}';
}
