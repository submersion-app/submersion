import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';

/// The universe of gated scalar fields in the bulk-edit form. Collections
/// (tags/equipment/buddies/tanks/weights/sightings) are handled separately via
/// [BulkCollectionType] + the engine's collection ops.
enum BulkField {
  /// The dive site. Applied by SiteOp rather than as a scalar column, since
  /// the site's water type, entry/exit methods and dive types snap onto each
  /// dive from that dive's own values (#3657).
  site,
  diveCenter,
  diveOperator,
  boatName,
  boatCaptain,

  /// A dive's own cost and its currency (issue #5286), set apart so a rule
  /// can set either.
  cost,
  costCurrency,
  trip,
  rating,
  isFavorite,
  excludedFromStats,
  excludedFromGasStats,
  waterType,

  /// Water temperature, in Celsius, set or cleared on every dive (#5888).
  waterTemp,
  visibility,
  currentDirection,
  currentStrength,
  swellHeight,
  surfaceConditions,
  entryMethod,
  exitMethod,
  altitude,
  surfacePressure,
  surfaceInterval,
  gradientFactorLow,
  gradientFactorHigh,
  decoAlgorithm,
  decoConservatism,
  diveComputerModel,

  /// Air temperature, in Celsius (#5888). Cleared in bulk so Fetch
  /// Conditions can fill the empty values.
  airTemp,
  windSpeed,
  windDirection,
  cloudCover,
  precipitation,

  /// Fog, haze, storm, thunderstorm (#5578): the whole set is replaced.
  weatherConditions,
  humidity,
  weatherDescription,
  diveMode,
  setpointLow,
  setpointHigh,
  setpointDeco,
  diluentGas,
  scrubberType,
  scrubberDuration,

  /// What the diver wore, for a suit that is not in their gear (#5144).
  /// Lives with the equipment in the form, as on a single dive.
  exposureProtection,

  /// The active diver's own roles on the dive. Lives in the Buddies group of
  /// the form, because that is where the single-dive editor puts it (#1220).
  /// Applied by DiverRolesOp rather than as a scalar column (#1221).
  diverRole,
  notes,
}

/// The collections the bulk-edit form can mutate (Add/Remove/Replace).
enum BulkCollectionType {
  tags,
  diveTypes,
  equipment,
  buddies,
  tanks,
  weights,
  sightings,
}

/// Already-converted scalar values (metric, enum `.name`/`.code` strings, FK
/// ids) collected from the form controllers, ready to drop into a companion.
class BulkScalarInputs {
  BulkScalarInputs({
    this.diveCenterId,
    this.diveOperator,
    this.boatName,
    this.boatCaptain,
    this.cost,
    this.costCurrency,
    this.tripId,
    this.rating,
    this.isFavorite,
    this.excludedFromStats,
    this.excludedFromGasStats,
    this.waterType,
    this.waterTemp,
    this.visibilityMeters,
    this.visibilityMinMeters,
    this.visibilityMaxMeters,
    this.currentDirection,
    this.currentStrength,
    this.swellHeight,
    this.swellMinMeters,
    this.swellMaxMeters,
    this.surfaceConditions,
    this.entryMethod,
    this.exitMethod,
    this.altitude,
    this.surfacePressure,
    this.surfaceIntervalSeconds,
    this.gradientFactorLow,
    this.gradientFactorHigh,
    this.decoAlgorithm,
    this.decoConservatism,
    this.diveComputerModel,
    this.airTemp,
    this.windSpeed,
    this.windDirection,
    this.cloudCover,
    this.precipitation,
    this.weatherConditions,
    this.humidity,
    this.weatherDescription,
    this.diveMode,
    this.setpointLow,
    this.setpointHigh,
    this.setpointDeco,
    this.diluentO2,
    this.diluentHe,
    this.scrubberType,
    this.scrubberDuration,
    this.exposureProtection,
    this.notes,
  });

  final String? diveCenterId;
  final String? diveOperator;
  final String? boatName;
  final String? boatCaptain;
  final double? cost;
  final String? costCurrency;
  final String? tripId;
  final int? rating;
  final bool? isFavorite;

  /// Statistics exclusion (#526 / #1272). Null means the diver never
  /// touched the gate, so the field is left alone on every selected dive.
  final bool? excludedFromStats;
  final bool? excludedFromGasStats;
  final String? waterType;
  final double? waterTemp; // celsius

  /// Measured visibility in meters. Replaces the pre-v144 bucket string:
  /// applying it also clears the legacy bucket on every touched dive, matching
  /// the precedence rule in the dive repository.
  final double? visibilityMeters;

  /// Low and high end of a visibility range (issue #3226), set only when the
  /// diver picked a band. Exclusive of [visibilityMeters].
  final double? visibilityMinMeters;
  final double? visibilityMaxMeters;
  final String? currentDirection;
  final String? currentStrength;
  final double? swellHeight;

  /// Low and high end of a swell range (issue #5197), set only when the
  /// diver picked a band. Exclusive of [swellHeight].
  final double? swellMinMeters;
  final double? swellMaxMeters;
  final String? surfaceConditions;
  final String? entryMethod;
  final String? exitMethod;
  final double? altitude;
  final double? surfacePressure;
  final int? surfaceIntervalSeconds;
  final int? gradientFactorLow;
  final int? gradientFactorHigh;
  final String? decoAlgorithm;
  final int? decoConservatism;
  final String? diveComputerModel;
  final double? airTemp; // celsius
  final double? windSpeed;
  final String? windDirection;
  final String? cloudCover;
  final String? precipitation;
  final String? weatherConditions; // the column's JSON, null for none
  final double? humidity;
  final String? weatherDescription;
  final String? diveMode; // .code
  final double? setpointLow;
  final double? setpointHigh;
  final double? setpointDeco;
  final double? diluentO2;
  final double? diluentHe;
  final String? scrubberType;
  final int? scrubberDuration;
  final String? exposureProtection; // .name

  final String? notes;
}

/// Build the partial scalar companion from the enabled gates. Only enabled
/// fields are present; disabled fields stay absent (so they aren't written).
DivesCompanion buildScalarCompanion(
  Set<BulkField> enabled,
  BulkScalarInputs i,
) {
  var c = const DivesCompanion();
  for (final f in enabled) {
    c = switch (f) {
      BulkField.diveCenter => c.copyWith(diveCenterId: Value(i.diveCenterId)),
      BulkField.diveOperator => c.copyWith(diveOperator: Value(i.diveOperator)),
      BulkField.boatName => c.copyWith(boatName: Value(i.boatName)),
      BulkField.boatCaptain => c.copyWith(boatCaptain: Value(i.boatCaptain)),
      // A cost is in a currency: written together, as the diluent gate
      // writes O2 and He, so a dive cannot keep its old currency under a
      // new amount. No currency is the diver's default.
      BulkField.cost => c.copyWith(
        cost: Value(i.cost),
        costCurrency: Value(_currencyCodeOrNull(i.costCurrency)),
      ),
      // Only a three-letter code: anything else would group as a currency
      // of its own in every total, so it leaves the diver's default.
      BulkField.costCurrency => c.copyWith(
        costCurrency: Value(_currencyCodeOrNull(i.costCurrency)),
      ),
      BulkField.trip => c.copyWith(tripId: Value(i.tripId)),
      BulkField.rating => c.copyWith(rating: Value(i.rating)),
      BulkField.excludedFromStats => c.copyWith(
        excludedFromStats: Value(i.excludedFromStats ?? false),
      ),
      BulkField.excludedFromGasStats => c.copyWith(
        excludedFromGasStats: Value(i.excludedFromGasStats ?? false),
      ),
      BulkField.isFavorite => c.copyWith(
        isFavorite: Value(i.isFavorite ?? false),
      ),
      BulkField.waterType => c.copyWith(waterType: Value(i.waterType)),
      BulkField.waterTemp => c.copyWith(waterTemp: Value(i.waterTemp)),
      BulkField.visibility => c.copyWith(
        visibilityMeters: Value(i.visibilityMeters),
        visibilityMinMeters: Value(
          i.visibilityMeters == null ? i.visibilityMinMeters : null,
        ),
        visibilityMaxMeters: Value(
          i.visibilityMeters == null ? i.visibilityMaxMeters : null,
        ),
        // Clear the legacy bucket so a bulk-set value cannot leave a dive
        // carrying a contradicting band.
        visibility: const Value(null),
      ),
      BulkField.currentDirection => c.copyWith(
        currentDirection: Value(i.currentDirection),
      ),
      BulkField.currentStrength => c.copyWith(
        currentStrength: Value(i.currentStrength),
      ),
      // One swell shape (issue #5197): a height clears a range, so a typed
      // number (here, or in the table editor) never leaves both.
      BulkField.swellHeight => c.copyWith(
        swellHeight: Value(i.swellHeight),
        swellMinMeters: Value(i.swellHeight == null ? i.swellMinMeters : null),
        swellMaxMeters: Value(i.swellHeight == null ? i.swellMaxMeters : null),
      ),
      BulkField.surfaceConditions => c.copyWith(
        surfaceConditions: Value(i.surfaceConditions),
      ),
      BulkField.entryMethod => c.copyWith(entryMethod: Value(i.entryMethod)),
      BulkField.exitMethod => c.copyWith(exitMethod: Value(i.exitMethod)),
      BulkField.altitude => c.copyWith(altitude: Value(i.altitude)),
      BulkField.surfacePressure => c.copyWith(
        surfacePressure: Value(i.surfacePressure),
      ),
      BulkField.surfaceInterval => c.copyWith(
        surfaceIntervalSeconds: Value(i.surfaceIntervalSeconds),
      ),
      BulkField.gradientFactorLow => c.copyWith(
        gradientFactorLow: Value(i.gradientFactorLow),
      ),
      BulkField.gradientFactorHigh => c.copyWith(
        gradientFactorHigh: Value(i.gradientFactorHigh),
      ),
      BulkField.decoAlgorithm => c.copyWith(
        decoAlgorithm: Value(i.decoAlgorithm),
      ),
      BulkField.decoConservatism => c.copyWith(
        decoConservatism: Value(i.decoConservatism),
      ),
      BulkField.diveComputerModel => c.copyWith(
        diveComputerModel: Value(i.diveComputerModel),
      ),
      BulkField.airTemp => c.copyWith(airTemp: Value(i.airTemp)),
      BulkField.windSpeed => c.copyWith(windSpeed: Value(i.windSpeed)),
      BulkField.windDirection => c.copyWith(
        windDirection: Value(i.windDirection),
      ),
      BulkField.cloudCover => c.copyWith(cloudCover: Value(i.cloudCover)),
      BulkField.precipitation => c.copyWith(
        precipitation: Value(i.precipitation),
      ),
      BulkField.weatherConditions => c.copyWith(
        weatherConditions: Value(i.weatherConditions),
      ),
      BulkField.humidity => c.copyWith(humidity: Value(i.humidity)),
      BulkField.weatherDescription => c.copyWith(
        weatherDescription: Value(i.weatherDescription),
      ),
      BulkField.diveMode => c.copyWith(diveMode: Value(i.diveMode ?? 'oc')),
      BulkField.setpointLow => c.copyWith(setpointLow: Value(i.setpointLow)),
      BulkField.setpointHigh => c.copyWith(setpointHigh: Value(i.setpointHigh)),
      BulkField.setpointDeco => c.copyWith(setpointDeco: Value(i.setpointDeco)),
      BulkField.diluentGas => c.copyWith(
        diluentO2: Value(i.diluentO2),
        diluentHe: Value(i.diluentHe),
      ),
      BulkField.scrubberType => c.copyWith(scrubberType: Value(i.scrubberType)),
      BulkField.scrubberDuration => c.copyWith(
        scrubberDurationMinutes: Value(i.scrubberDuration),
      ),
      BulkField.exposureProtection => c.copyWith(
        exposureProtection: Value(i.exposureProtection),
      ),
      // Rides DiverRolesOp: a role set lives in dive_diver_roles (#1221).
      BulkField.diverRole => c,
      // Rides SiteOp, which snaps the site onto each dive (#3657).
      BulkField.site => c,
      BulkField.notes => c.copyWith(notes: Value(i.notes ?? '')),
    };
  }
  return c;
}

final RegExp _currencyCode = RegExp(r'^[A-Z]{3}$');

/// [code] trimmed and upper-cased when it is an ISO 4217 shape, else null.
String? _currencyCodeOrNull(String? code) {
  final c = code?.trim().toUpperCase();
  return c != null && _currencyCode.hasMatch(c) ? c : null;
}
