import 'dart:typed_data';

import 'package:submersion/features/universal_import/data/services/divemate_raw_types.dart';

/// Quotes [name] as a SQL identifier, doubling any embedded quote.
///
/// Table and column names here come out of a file someone else wrote, so
/// interpolating them raw lets a crafted name change the statement.
String quoteSqlIdentifier(String name) => '"${name.replaceAll('"', '""')}"';

/// Which tables and columns a particular Diving Log file actually has.
///
/// Diving Log 5.0, Diving Log 6.0 and DiveLogDT have drifted apart, so
/// every query is narrowed to columns this reports. A missing table skips
/// one entity, a missing column reads as null, and neither aborts the
/// import.
class DivingLogCapabilities {
  final Set<String> tables;
  final Map<String, Set<String>> columns;

  const DivingLogCapabilities({required this.tables, required this.columns});

  /// This file's spelling of [table], or null when it has no such table.
  ///
  /// Matching ignores case on purpose. The real DiveLogDT export writes
  /// `Tanksize` where we say `TankSize`, and an exact-case miss drops the
  /// column from the SELECT silently: every dive keeps its cylinder but
  /// loses its volume, and with it gas consumption and SAC. That is the
  /// same silent-loss failure this importer exists to fix, so the lookup
  /// resolves the file's own spelling rather than assuming ours.
  String? actualTable(String table) {
    final wanted = table.toLowerCase();
    for (final t in tables) {
      if (t.toLowerCase() == wanted) return t;
    }
    return null;
  }

  /// This file's spelling of [column] in [table], or null when absent.
  String? actualColumn(String table, String column) {
    final t = actualTable(table);
    if (t == null) return null;
    final wanted = column.toLowerCase();
    for (final c in columns[t] ?? const <String>{}) {
      if (c.toLowerCase() == wanted) return c;
    }
    return null;
  }

  bool hasTable(String table) => actualTable(table) != null;

  bool hasColumn(String table, String column) =>
      actualColumn(table, column) != null;

  /// A SELECT column list that aliases each of [wanted] the file has from
  /// its own spelling to ours, so row lookups use our canonical names.
  /// Returns an empty string when none are present.
  String selectList(String table, List<String> wanted) {
    final parts = <String>[];
    for (final c in wanted) {
      final actual = actualColumn(table, c);
      if (actual != null) {
        parts.add('${quoteSqlIdentifier(actual)} AS ${quoteSqlIdentifier(c)}');
      }
    }
    return parts.join(', ');
  }

  /// The subset of [wanted] this file lacks, for the diagnostic warning.
  List<String> missingColumns(String table, List<String> wanted) => [
    for (final c in wanted)
      if (!hasColumn(table, c)) c,
  ];
}

/// One decoded profile sample. Every field beyond time and depth is
/// optional because the five packed columns are independently present.
class DivingLogRawSample {
  final int timeSeconds;
  final double depthMeters;
  final bool inDeco;
  final bool ascentWarning;
  final double? temperatureCelsius;
  final double? pressureBar;
  final int? tankId;

  /// Transmitter readings from `Profile3`, one per cylinder, in bar. DiveMate
  /// records both transmitters here while `Profile2` carries only the
  /// cylinder in use (#3110).
  final double? tank1PressureBar;
  final double? tank2PressureBar;
  final int? rbtSeconds;
  final int? heartRate;
  final int? ndlSeconds;
  final int? ttsSeconds;
  final double? stopDepthMeters;
  final double? ppO2Cell1;
  final double? ppO2Cell2;
  final double? ppO2Cell3;
  final double? otu;
  final double? cns;
  final double? setpoint;

  const DivingLogRawSample({
    required this.timeSeconds,
    required this.depthMeters,
    this.inDeco = false,
    this.ascentWarning = false,
    this.temperatureCelsius,
    this.pressureBar,
    this.tankId,
    this.tank1PressureBar,
    this.tank2PressureBar,
    this.rbtSeconds,
    this.heartRate,
    this.ndlSeconds,
    this.ttsSeconds,
    this.stopDepthMeters,
    this.ppO2Cell1,
    this.ppO2Cell2,
    this.ppO2Cell3,
    this.otu,
    this.cns,
    this.setpoint,
  });
}

/// One cylinder, from the `Tank` table or the `Logbook` cylinder columns.
class DivingLogRawTank {
  final int tankId;
  final double? sizeLiters;

  /// Dive Log's Tanktype: 1 aluminum, 2 steel, 3 carbon fiber.
  final int? materialCode;
  final double? startPressureBar;
  final double? endPressureBar;
  final double? workingPressureBar;
  final double? o2Percent;
  final double? hePercent;

  /// `DblTank` set means a twinset and [sizeLiters] is per cylinder, so the
  /// imported volume doubles.
  final bool isDouble;

  /// `Tank.SupplyType`, the cylinder's System in Dive Log (#5279), as
  /// `DivingLogCylinderSystems` reads it. Null for the first cylinder taken
  /// from `Logbook`, whose code is the dive's own `SupplyType`, and for a
  /// DiveMate row, whose code lives in [diveMate].
  final int? systemCode;

  /// DiveMate's extra columns, null for a Diving Log row.
  final DiveMateTankExtras? diveMate;

  const DivingLogRawTank({
    required this.tankId,
    this.sizeLiters,
    this.materialCode,
    this.startPressureBar,
    this.endPressureBar,
    this.workingPressureBar,
    this.o2Percent,
    this.hePercent,
    this.isDouble = false,
    this.systemCode,
    this.diveMate,
  });
}

/// One `Logbook` row with its cylinders and decoded samples.
///
/// Field units are the source's, not Submersion's: metres, minutes,
/// degrees Celsius, kilograms, litres, bar. The mapper converts.
class DivingLogRawDive {
  final int id;
  final String? uuid;
  final int? number;
  final String? diveDate;
  final String? entryTime;
  final String? country;
  final String? city;
  final String? place;
  final String? buddy;
  final String? divemaster;
  final String? comments;
  final double? depthMeters;

  /// `DepthAvg`, when the source recorded an average depth.
  final double? avgDepthMeters;
  final double? diveTimeMinutes;
  final double? airTempCelsius;
  final double? waterTempCelsius;
  final double? weightKg;
  final String? divesuit;
  final String? computer;

  /// Diving Log's visibility code: 1 good, 2 medium, 3 bad. 0 and null mean
  /// unset.
  final int? visibilityCode;
  final String? supplyType;
  final int? waterCode;
  final int? rating;
  final int? entryCode;
  final String? weather;
  final String? current;
  final String? surface;
  final String? surfaceInterval;
  final String? horizontalVisibility;
  final String? boat;
  final String? gasDescription;
  final String? altitude;

  /// Ids from `Logbook`'s reference columns. Empty when the column is
  /// absent or blank.
  final List<int> buddyIds;
  final List<int> equipmentIds;
  final List<int> diveTypeIds;
  final int? placeId;
  final int? cityId;
  final int? countryId;
  final int? shopId;
  final int? tripId;
  final List<DivingLogRawTank> tanks;
  final List<DivingLogRawSample> samples;

  /// DiveMate's extra columns, null for a Diving Log row.
  final DiveMateDiveExtras? diveMate;

  const DivingLogRawDive({
    required this.id,
    this.uuid,
    this.number,
    this.diveDate,
    this.entryTime,
    this.country,
    this.city,
    this.place,
    this.buddy,
    this.divemaster,
    this.comments,
    this.depthMeters,
    this.avgDepthMeters,
    this.diveTimeMinutes,
    this.airTempCelsius,
    this.waterTempCelsius,
    this.weightKg,
    this.divesuit,
    this.computer,
    this.visibilityCode,
    this.supplyType,
    this.waterCode,
    this.rating,
    this.entryCode,
    this.weather,
    this.current,
    this.surface,
    this.surfaceInterval,
    this.horizontalVisibility,
    this.boat,
    this.gasDescription,
    this.altitude,
    this.buddyIds = const [],
    this.equipmentIds = const [],
    this.diveTypeIds = const [],
    this.placeId,
    this.cityId,
    this.countryId,
    this.shopId,
    this.tripId,
    this.tanks = const [],
    this.samples = const [],
    this.diveMate,
  });
}

/// Everything read from one Diving Log file.
class DivingLogLogbook {
  final List<DivingLogRawDive> dives;
  final DivingLogCapabilities capabilities;

  /// Human-readable notes about tables and columns this file lacked,
  /// recorded once per import as diagnostics rather than shown per dive.
  final List<String> schemaNotes;

  /// Pictures the file stores on records Submersion keeps no picture for
  /// (gear, marine life, site maps, trips, dive centers), by kind.
  final Map<String, int> unsupportedImageCounts;

  final Map<int, DivingLogRawBuddy> buddiesById;
  final Map<int, DivingLogRawPlace> placesById;
  final Map<int, String> cityNamesById;
  final Map<int, String> countryNamesById;
  final Map<int, DivingLogRawEquipment> equipmentById;
  final Map<int, DivingLogRawTrip> tripsById;
  final Map<int, DivingLogRawShop> shopsById;
  final Map<int, DivingLogRawDiveType> diveTypesById;
  final List<DivingLogRawCertification> certifications;
  final Map<int, DivingLogRawSpecies> speciesById;

  /// Dive `Logbook.ID` to the species ids seen on it, from `FishRel`.
  final Map<int, List<int>> speciesIdsByLogId;

  /// Dive `Logbook.ID` to its `Pictures` rows.
  final Map<int, List<DivingLogRawPicture>> picturesByLogId;

  /// Rows DiveMate marks discarded (`Status` 2), left out of [dives].
  final int discardedDiveCount;

  /// Whether DiveMate wrote the file (see `DiveMateSchema`).
  final bool isDiveMate;

  /// DiveMate's `Personal` row, the logbook's own diver (#5944).
  final DiveMatePersonal? diveMatePersonal;

  /// DiveMate pictures attached to a `Place` or an `Equipment` row, by its
  /// id (#5944). Diving Log attaches pictures to dives only.
  final Map<int, List<DiveMateOwnerPicture>> picturesByPlaceId;
  final Map<int, List<DiveMateOwnerPicture>> picturesByEquipmentId;

  const DivingLogLogbook({
    required this.dives,
    required this.capabilities,
    this.schemaNotes = const [],
    this.unsupportedImageCounts = const {},
    this.buddiesById = const {},
    this.placesById = const {},
    this.cityNamesById = const {},
    this.countryNamesById = const {},
    this.equipmentById = const {},
    this.tripsById = const {},
    this.shopsById = const {},
    this.diveTypesById = const {},
    this.certifications = const [],
    this.speciesById = const {},
    this.speciesIdsByLogId = const {},
    this.picturesByLogId = const {},
    this.discardedDiveCount = 0,
    this.isDiveMate = false,
    this.diveMatePersonal,
    this.picturesByPlaceId = const {},
    this.picturesByEquipmentId = const {},
  });
}

/// A row of the `Buddy` table. Units and spellings are the source's.
class DivingLogRawBuddy {
  final int id;
  final String? firstName;
  final String? lastName;
  final String? email;
  final String? phone;
  final String? mobile;
  final String? comments;
  final String? url;
  final Uint8List? photo;

  const DivingLogRawBuddy({
    required this.id,
    this.firstName,
    this.lastName,
    this.email,
    this.phone,
    this.mobile,
    this.comments,
    this.url,
    this.photo,
  });

  /// The display name, or null when the row has neither name part.
  String? get fullName {
    final parts = [
      firstName,
      lastName,
    ].whereType<String>().where((p) => p.trim().isNotEmpty).toList();
    return parts.isEmpty ? null : parts.join(' ');
  }
}

/// A row of the `Place` table, the real dive site record.
class DivingLogRawPlace {
  final int id;
  final int? countryId;

  /// The country and region as text. DiveMate writes these on the row
  /// instead of a `CountryID` (#3110).
  final String? country;
  final String? region;
  final String? place;
  final double? latitude;
  final double? longitude;
  final double? maxDepthMeters;
  final String? waterName;
  final String? difficulty;
  final String? comments;

  /// The star count, 0 when unrated.
  final int? rating;

  /// The water code: 1 salt, 2 fresh, 3 brackish.
  final int? water;

  /// Free text, not a number: the real file writes `Sea Level`.
  final String? altitude;

  const DivingLogRawPlace({
    required this.id,
    this.countryId,
    this.country,
    this.region,
    this.place,
    this.latitude,
    this.longitude,
    this.maxDepthMeters,
    this.waterName,
    this.difficulty,
    this.comments,
    this.rating,
    this.water,
    this.altitude,
  });
}

/// A row of the `Equipment` table. There is no type column: [object] is a
/// free-text name and the type has to be read from it.
///
/// DiveMate writes the same table with a [name] beside it, where [object] is
/// then the model and is often blank, plus [category] and its own sets
/// (#3110).
class DivingLogRawEquipment {
  final int id;
  final String? name;
  final String? object;
  final String? category;

  /// The member ids of a DiveMate equipment set, or null for a real item.
  /// A set is a named group of gear, not gear itself.
  final List<int>? setMemberIds;

  /// DiveMate's fixed kind code (`TypeID`): 11 cylinder, 12 weight, 17
  /// computer, 0 for the category to say.
  final int? typeId;

  /// A DiveMate cylinder's volume in litres (`Val1`).
  final double? volumeLiters;

  /// A DiveMate cylinder's material code (`Val3`): 1 aluminium, 2 steel.
  final int? materialCode;
  final String? manufacturer;
  final String? serial;
  final DateTime? purchaseDate;
  final String? purchaseShop;
  final DateTime? lastServiceDate;
  final DateTime? nextServiceDate;
  final double? price;
  final double? weightKg;
  final bool inactive;
  final DateTime? o2ServiceDate;
  final String? comments;

  const DivingLogRawEquipment({
    required this.id,
    this.name,
    this.object,
    this.category,
    this.setMemberIds,
    this.typeId,
    this.volumeLiters,
    this.materialCode,
    this.manufacturer,
    this.serial,
    this.purchaseDate,
    this.purchaseShop,
    this.lastServiceDate,
    this.nextServiceDate,
    this.price,
    this.weightKg,
    this.inactive = false,
    this.o2ServiceDate,
    this.comments,
  });
}

/// A row of the `Trip` table.
class DivingLogRawTrip {
  final int id;
  final String? name;
  final DateTime? startDate;
  final DateTime? endDate;
  final int? shopId;
  final String? comments;

  const DivingLogRawTrip({
    required this.id,
    this.name,
    this.startDate,
    this.endDate,
    this.shopId,
    this.comments,
  });
}

/// A row of the `Shop` table: a dive center, operator or hotel.
class DivingLogRawShop {
  final int id;
  final String? name;
  final String? shopType;
  final String? street;
  final String? city;
  final String? state;
  final String? zip;
  final String? country;
  final String? phone;
  final String? email;
  final String? url;
  final String? comments;

  const DivingLogRawShop({
    required this.id,
    this.name,
    this.shopType,
    this.street,
    this.city,
    this.state,
    this.zip,
    this.country,
    this.phone,
    this.email,
    this.url,
    this.comments,
  });
}

/// A row of the `Divetype` table.
class DivingLogRawDiveType {
  final int id;
  final String? name;
  final int? sortOrder;

  const DivingLogRawDiveType({required this.id, this.name, this.sortOrder});
}

/// A row of the `Brevets` table, the diver's certifications.
class DivingLogRawCertification {
  final int id;
  final String? name;
  final String? organisation;
  final DateTime? certDate;
  final String? number;
  final String? instructor;
  final String? instructorNumber;
  final Uint8List? photoFront;
  final Uint8List? photoBack;

  const DivingLogRawCertification({
    required this.id,
    this.name,
    this.organisation,
    this.certDate,
    this.number,
    this.instructor,
    this.instructorNumber,
    this.photoFront,
    this.photoBack,
  });
}

/// A row of the `Fish` table, one species in the catalogue.
class DivingLogRawSpecies {
  final int id;
  final String? commonName;
  final String? scientificName;

  const DivingLogRawSpecies({
    required this.id,
    this.commonName,
    this.scientificName,
  });
}

/// A row of the `Pictures` table.
class DivingLogRawPicture {
  final int id;
  final int logId;
  final String? path;
  final String? description;

  const DivingLogRawPicture({
    required this.id,
    required this.logId,
    this.path,
    this.description,
  });
}
