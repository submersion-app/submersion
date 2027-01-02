import 'dart:math' as math;

import 'package:equatable/equatable.dart';

export 'package:submersion/features/dive_log/domain/entities/dive_tank.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/domain/visibility/visibility_range.dart';
import 'package:submersion/core/utils/gas_compressibility.dart';
import 'package:submersion/core/utils/time_weighted_mean.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_types/domain/dive_type_name_key.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/equipment/domain/entities/gear_provenance.dart';
import 'package:submersion/features/equipment/domain/services/equipment_lead.dart';
import 'package:submersion/features/marine_life/domain/entities/sighting_abundance.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/dive_log/domain/entities/computer_tissue_snapshot.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_custom_field.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_weight.dart';
import 'package:submersion/features/dive_log/domain/services/bottom_time_calculator.dart';
import 'package:submersion/features/dive_log/domain/services/gas_use_window.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart'
    as multi
    show breathingTanks;

/// Core dive log entry entity
class Dive extends Equatable {
  final String id;
  final String? diverId;
  final int? diveNumber;
  // User-defined dive name (#400). Null = never named.
  final String? name;
  final DateTime dateTime; // Legacy field, kept for compatibility
  final DateTime? entryTime; // When diver entered water
  final DateTime? exitTime; // When diver exited water
  final Duration? bottomTime; // Surface departure to start of final ascent
  final Duration? runtime; // Total runtime, entry to exit
  final double? maxDepth; // meters
  final double? avgDepth; // meters
  // GPS entry/exit fixes from the dive computer (Shearwater Swift)
  final GeoPoint? entryLocation;
  final GeoPoint? exitLocation;
  final DiveSite? site;
  final DiveCenter? diveCenter;
  final Trip? trip;
  final String? tripId;
  final List<DiveTank> tanks;
  final List<DiveProfilePoint> profile;

  /// How long the recorded profile lasts, for a dive read without its samples:
  /// a list read leaves [profile] empty and fills this for a dive only its
  /// samples can measure. Read, never stored.
  final Duration? profileSpan;

  /// The gas-use window of a dive read without its samples, from the derived
  /// metrics cache: a list read leaves [profile] empty and fills this when
  /// the recording has surface time to leave out (issue #2930). Read, never
  /// stored. See [gasUse].
  final GasUse? storedGasUse;

  /// Where surface time a cylinder was breathed in stretched the gas-use
  /// window, from the derived metrics cache: the sweep reads the gas switches
  /// and pressure series a dive entity does not carry (issue #2930). [gasUse]
  /// stretches its own window from [profile] alike. Read, never stored.
  final SurfaceBreathing? surfaceBreathing;

  /// The gear on this dive, one link per junction row with the item and
  /// where it came from (issue #1487). [equipment] is the flat view.
  final List<GearLink> gear;

  /// The gear as a flat item list, for readers that do not care about
  /// assemblies or sets.
  List<EquipmentItem> get equipment => [for (final g in gear) g.item];

  /// Provenance only, the shape the expander and the tree helpers take.
  List<GearProvenance> get gearProvenance => [
    for (final g in gear) g.provenance,
  ];

  final String notes;
  final List<String> photoIds;
  final List<MarineSighting> sightings;
  final double? waterTemp; // celsius
  final double? airTemp; // celsius
  /// Legacy visibility bucket, for dives logged before v144. Superseded by
  /// [visibilityMeters] whenever that is non-null.
  final Visibility? visibility;

  /// Measured horizontal visibility in meters. Canonical from v144.
  ///
  /// The good/poor adjective is derived at display time from the diver's
  /// calibration, so this stores only what was actually observed.
  final double? visibilityMeters;

  /// Low end of a visibility range in meters, inclusive (v278, issue #3226).
  /// Set when the diver picked a band rather than measuring. Never set
  /// together with [visibilityMeters].
  final double? visibilityMinMeters;

  /// High end of a visibility range in meters, exclusive.
  final double? visibilityMaxMeters;

  /// References dive_types table (>= 1; first is the representative).
  final List<String> diveTypeIds;
  final DiveTypeEntity? diveType; // Loaded dive type entity (for display)
  final String? buddy;
  final String? diveMaster;

  /// Who ran the dive, the boat it left from and that boat's captain, as
  /// the diver wrote them (#3229). MacDive and UDDF imports fill these too.
  final String? diveOperator;
  final String? boatName;
  final String? boatCaptain;

  /// Buddies and dive guides recorded on this dive via the many-to-many
  /// `dive_buddies` junction (#553), each paired with their [DiveRole].
  ///
  /// Display-only: hydrated for list/table views (see
  /// `DiveRepository.getAllDives`) and never persisted from this entity — the
  /// dive editor writes the junction directly. Empty on the legacy scalar-only
  /// path, in which case the [buddy] / [diveMaster] text fields are the source.
  final List<BuddyWithRole> buddies;

  /// The active diver's own roles on this dive, in DiveRoleSet order (issue
  /// #1221); empty when none. The first is the primary role
  /// `dives.diver_role` holds for older app versions (#547).
  final List<String> diverRoleIds;
  final int? rating; // 1-5 stars
  // Conditions fields
  final CurrentDirection? currentDirection;
  final CurrentStrength? currentStrength;
  final double? swellHeight; // meters

  /// Low end of a swell range in meters, inclusive (v425, issue #5197).
  /// Set when the diver picked a band instead of a height; never together
  /// with [swellHeight].
  final double? swellMinMeters;

  /// High end of a swell range in meters, exclusive.
  final double? swellMaxMeters;

  /// The sea state at the surface in the diver's words, such as "Calm" or
  /// "Choppy" (#3229).
  final String? surfaceConditions;
  final EntryMethod? entryMethod;
  final EntryMethod? exitMethod;
  final WaterType? waterType;

  /// The exposure protection worn, recorded on the dive (issue #5144). Null
  /// when not recorded. A suit in [gear] still says what the suit was; this
  /// covers a dive whose suit is not a gear item, such as a rental.
  final ExposureProtection? exposureProtection;
  // Altitude for altitude diving
  final double? altitude; // meters above sea level
  // Surface pressure for altitude/weather corrections
  final double? surfacePressure; // bar (standard ~1.013)
  // Surface interval before this dive
  final Duration? surfaceInterval;
  // Decompression gradient factors
  final int? gradientFactorLow; // GF Lo (0-100)
  final int? gradientFactorHigh; // GF Hi (0-100)
  // Decompression algorithm and conservatism
  final String? decoAlgorithm; // "buhlmann", "vpm", "rgbm", "dciem"
  final int? decoConservatism; // Personal adjustment (0=neutral)
  // Tissue state the dive computer itself reported, as imported. Never
  // computed by the app; null when the source carried none.
  final ComputerTissueSnapshot? computerTissue;
  // Dive computer that logged this dive
  final String? diveComputerModel;
  final String? diveComputerSerial;
  final String? diveComputerFirmware;

  /// Id of the registered [DiveComputer] this dive was downloaded from, i.e.
  /// the `dives.computer_id` foreign key.
  ///
  /// This is the attribution key: unlike [diveComputerSerial], which is a
  /// display/export snapshot that firmware may never report (issue #1064), it
  /// is always set for a dive that came off a registered computer.
  ///
  /// Read-only projection. The insert/update companions deliberately omit the
  /// column, so saving a dive never rewrites it: attribution is owned by the
  /// download, consolidation, split, and reparse paths, which set it with
  /// explicit intent.
  final String? computerId;
  // Weight system fields (legacy single weight - kept for backward compatibility)
  final double? weightAmount; // kg
  final WeightType? weightType;
  // Multiple weight entries per dive (v1.0)
  final List<DiveWeight> weights;
  // Post-dive weighting feedback (v104); magnitude in kg, direction implied.
  final WeightingFeedback? weightingFeedback;
  final double? weightingFeedbackKg;
  // What the diver paid for this dive on its own (v414, issue #5286), in
  // [costCurrency] (null: the diver's default currency).
  final double? cost;
  final String? costCurrency;
  // Favorites and tags (v1.1/v1.5)
  final bool isFavorite;

  /// Excluded from every descriptive statistic, its count included (#526).
  /// The dive stays fully visible and editable in the logbook.
  final bool excludedFromStats;

  /// Excluded from SAC/RMV and gas-mix aggregates only (#1272), for a dive
  /// whose gas number is unrepresentative. Implied by [excludedFromStats];
  /// the implication is applied in SQL by DiveStatsScope, not stored here.
  final bool excludedFromGasStats;

  /// The diver has saved a change to this dive's gas switches (issue #32),
  /// so a re-parse and a file resync leave the switch list alone. Set only
  /// by the gas switch writer; saving a dive never rewrites it. Carried by
  /// the UDDF backup so a restored dive keeps its list.
  final bool gasSwitchesEdited;

  /// The computer-written values the diver set by hand (issue #4909), as
  /// stored in `dives.hand_set_fields`: a re-parse and a resync keep them.
  /// Opaque here; read through `HandSetMarks`. Marked by the dive page's
  /// Save and by bulk edit, never by saving this entity, so `updateDive`
  /// leaves the column alone. Carried by the UDDF backup so a restored dive
  /// keeps its marks.
  final String? handSetFields;

  /// Seconds added to each photo's capture time before it is placed on this
  /// dive (issue #4539): negative for a camera running ahead of the dive
  /// computer, positive for one behind. Written on its own, by the Set-time
  /// dialog or an agent; saving a dive never rewrites it. Carried by the UDDF
  /// backup so a restored dive keeps its media where the diver put it.
  final int mediaTimeOffsetSeconds;

  /// The photo chosen to stand for this dive (issue #2023), or null. A soft
  /// reference: `CoverPhotoRepository` decides whether it still qualifies.
  /// Written only by the cover writer, never by a general save.
  final String? coverMediaId;
  final List<Tag> tags;

  // Dive mode (v1.5) - OC, CCR, or SCR
  final DiveMode diveMode;

  // CCR Setpoints (v1.5) - in bar
  final double? setpointLow; // ~0.7 bar for descent/ascent
  final double? setpointHigh; // ~1.2-1.3 bar for bottom
  final double? setpointDeco; // ~1.3-1.6 bar for deco

  // SCR Configuration (v1.5)
  final ScrType? scrType;
  final double? scrInjectionRate; // L/min at surface (CMF)
  final double? scrAdditionRatio; // e.g., 0.33 for 1:3 (PASCR)
  final String? scrOrificeSize; // '40', '50', '60' (Dolphin)
  final double? assumedVo2; // Assumed O2 consumption L/min

  // Diluent/Supply Gas (v1.5)
  final GasMix? diluentGas;

  // Loop FO2 measurements (v1.5) - for SCR dives
  final double? loopO2Min; // Min loop O2%
  final double? loopO2Max; // Max loop O2%
  final double? loopO2Avg; // Avg loop O2%

  // Shared rebreather fields (v1.5)
  final double? loopVolume; // Loop volume in liters
  final ScrubberInfo? scrubber;

  // Dive planner flag (v1.5)
  final bool isPlanned; // True for planned dives (not yet executed)

  /// A dive marked at the site that waits for its dive computer readings
  /// (issue #637): it has times and positions but no profile. It counts
  /// for no-fly and surface interval, and stays out of totals and
  /// numbering until it is filled.
  final bool isDraft;

  /// Shared id across sibling dives mirrored from one save (issue #2002).
  /// Null for a dive that was never mirrored.
  final String? outingId;

  // Training courses (issue #2515). The representative (the
  // `dives.course_id` column) comes first; see [courseId].
  final List<String> courseIds;

  // Import source tracking
  final String? importSource; // 'appleWatch', 'garmin', 'suunto'
  final String? importId; // Source-specific ID (e.g., HealthKit UUID)

  // User-defined custom fields
  final List<DiveCustomField> customFields;

  // Weather fields
  final double? windSpeed; // m/s
  final CurrentDirection? windDirection;
  final CloudCover? cloudCover;
  final Precipitation? precipitation;

  /// Fog, haze, storm or thunderstorm, any combination (issue #5578). Empty
  /// when none was recorded.
  final Set<WeatherCondition> weatherConditions;
  final double? humidity; // 0-100
  final String? weatherDescription;

  /// Raw WMO weather code from the forecast provider, when available.
  /// Drives the localized weather description at display time.
  final int? weatherCode;

  final WeatherSource? weatherSource;
  final DateTime? weatherFetchedAt;

  const Dive({
    required this.id,
    this.diverId,
    this.diveNumber,
    this.name,
    required this.dateTime,
    this.entryTime,
    this.exitTime,
    this.bottomTime,
    this.runtime,
    this.maxDepth,
    this.avgDepth,
    this.entryLocation,
    this.exitLocation,
    this.site,
    this.diveCenter,
    this.trip,
    this.tripId,
    this.tanks = const [],
    this.profile = const [],
    this.profileSpan,
    this.storedGasUse,
    this.surfaceBreathing,
    this.gear = const [],
    this.notes = '',
    this.photoIds = const [],
    this.sightings = const [],
    this.waterTemp,
    this.airTemp,
    this.visibility,
    this.visibilityMeters,
    this.visibilityMinMeters,
    this.visibilityMaxMeters,
    this.diveTypeIds = const ['recreational'],
    this.diveType,
    this.buddy,
    this.diveMaster,
    this.diveOperator,
    this.boatName,
    this.boatCaptain,
    this.buddies = const [],
    this.diverRoleIds = const [],
    this.rating,
    this.currentDirection,
    this.currentStrength,
    this.swellHeight,
    this.swellMinMeters,
    this.swellMaxMeters,
    this.surfaceConditions,
    this.entryMethod,
    this.exitMethod,
    this.waterType,
    this.exposureProtection,
    this.altitude,
    this.surfacePressure,
    this.surfaceInterval,
    this.gradientFactorLow,
    this.gradientFactorHigh,
    this.decoAlgorithm,
    this.decoConservatism,
    this.computerTissue,
    this.diveComputerModel,
    this.diveComputerSerial,
    this.diveComputerFirmware,
    this.computerId,
    this.weightAmount,
    this.weightType,
    this.weights = const [],
    this.weightingFeedback,
    this.weightingFeedbackKg,
    this.cost,
    this.costCurrency,
    this.isFavorite = false,
    this.excludedFromStats = false,
    this.excludedFromGasStats = false,
    this.gasSwitchesEdited = false,
    this.handSetFields,
    this.mediaTimeOffsetSeconds = 0,
    this.coverMediaId,
    this.tags = const [],
    // CCR/SCR fields (v1.5)
    this.diveMode = DiveMode.oc,
    this.setpointLow,
    this.setpointHigh,
    this.setpointDeco,
    this.scrType,
    this.scrInjectionRate,
    this.scrAdditionRatio,
    this.scrOrificeSize,
    this.assumedVo2,
    this.diluentGas,
    this.loopO2Min,
    this.loopO2Max,
    this.loopO2Avg,
    this.loopVolume,
    this.scrubber,
    // Dive planner (v1.5)
    this.isPlanned = false,
    this.isDraft = false,
    this.outingId,
    // Training courses (issue #2515)
    this.courseIds = const [],
    // Import source tracking
    this.importSource,
    this.importId,
    // User-defined custom fields
    this.customFields = const [],
    // Weather fields
    this.windSpeed,
    this.windDirection,
    this.cloudCover,
    this.precipitation,
    this.weatherConditions = const {},
    this.humidity,
    this.weatherDescription,
    this.weatherCode,
    this.weatherSource,
    this.weatherFetchedAt,
  });

  /// Effective start time of the dive (entryTime if set, otherwise dateTime)
  DateTime get effectiveEntryTime => entryTime ?? dateTime;

  /// Water type of the dive, falling back to the assigned site's (issue
  /// #1427).
  ///
  /// [waterType] is snapped from the site when a site is assigned (see
  /// `waterTypeAfterSiteAssign`), but dives logged or imported before that,
  /// and dives whose site gained its water type later, still carry null. The
  /// site's answer is the best one available for those, so displays and
  /// statistics read this rather than [waterType]. A value the diver set on
  /// the dive always wins: a site's water type is a default, not a fact about
  /// every dive made there.
  ///
  /// Requires [site] to be hydrated; a dive loaded without its site reports
  /// only its own value.
  WaterType? get effectiveWaterType => waterType ?? site?.waterType;

  /// Altitude of the dive in metres, falling back to the assigned site's
  /// (issue #5040).
  ///
  /// A site's altitude is a property of the place, so it is read from the
  /// site rather than copied onto the dive: an altitude the site gains or
  /// corrects later reaches every dive made there. [altitude] holds only a
  /// value of the dive's own (one from its GPS fixes, a computer, an import,
  /// or typed by the diver), and it always wins.
  ///
  /// Requires [site] to be hydrated, as [effectiveWaterType] does.
  double? get effectiveAltitude => altitude ?? site?.altitude;

  /// The water and surface pressure this dive happened in: what its deco
  /// replay runs in and what every pressure read from its depth uses
  /// (issue #3958).
  DiveEnvironment get environment => DiveEnvironment.forConditions(
    altitudeMeters: effectiveAltitude,
    waterType: effectiveWaterType,
    surfacePressureBar: surfacePressure,
  );

  /// Entry method of the dive, falling back to the assigned site's (issue
  /// #1427). The entry-method twin of [effectiveWaterType], with the same
  /// reasoning: the site's value is snapped onto a dive when the site is
  /// assigned (issue #1104), so only dives predating that, or whose site was
  /// filled in later, are left without one. A site listing several entry
  /// methods gives no fallback (issue #2054): which one the dive used is
  /// unknown.
  ///
  /// [exitMethod] has no such getter on purpose. Its snap-on-assign rule turns
  /// on whether the diver has unlinked exit from entry, and that flag is dive
  /// form state which is never persisted, so a read-time fallback cannot
  /// reproduce it. See `entryExitAfterSiteAssign`.
  ///
  /// Requires [site] to be hydrated; a dive loaded without its site reports
  /// only its own value.
  EntryMethod? get effectiveEntryMethod => entryMethod ?? site?.soleEntryMethod;

  /// The stored swell range, or null when the dive has none.
  MetreRange? get swellRange =>
      MetreRange.fromColumns(swellMinMeters, swellMaxMeters);

  /// The stored visibility range, or null when the dive has none.
  VisibilityRange? get visibilityRange =>
      VisibilityRange.fromColumns(visibilityMinMeters, visibilityMaxMeters);

  /// User-defined name, normalized for display: trimmed, with empty or
  /// whitespace-only values treated as unset (null). In-app writes never
  /// store such values, but synced rows from other writers can; display
  /// fallbacks and exports should use this instead of [name].
  String? get effectiveName {
    final trimmed = name?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  /// The representative training course, or null when the dive is in none.
  String? get courseId => courseIds.isEmpty ? null : courseIds.first;

  /// Display name for the representative (first) dive type.
  String get diveTypeName => diveType?.name ?? diveTypeDisplayName(diveTypeId);

  /// Representative (first) dive type slug. Always present (>= 1 invariant).
  String get diveTypeId =>
      diveTypeIds.isEmpty ? 'recreational' : diveTypeIds.first;

  /// Display names for all of this dive's types.
  List<String> get diveTypeNames =>
      diveTypeIds.map(diveTypeDisplayName).toList();

  /// The names the diver gave this dive's types, looked up in [typesById]
  /// (the loaded `dive_types` rows), then in [diveType] for the first id.
  ///
  /// [diveTypeNames] can only rebuild a name from its id, which loses a
  /// custom type's own spelling: `Search & Recovery` is stored as
  /// `search_recovery` and a colliding second type gains a suffix (#1834).
  /// An id with no loaded row, or a blank name, falls back to that form.
  List<String> diveTypeNamesFrom(Map<String, DiveTypeEntity> typesById) => [
    for (final id in diveTypeIds)
      _nonBlankName(typesById[id]) ??
          (diveType?.id == id ? _nonBlankName(diveType) : null) ??
          diveTypeDisplayName(id),
  ];

  static String? _nonBlankName(DiveTypeEntity? type) {
    final name = type?.name.trim();
    return (name == null || name.isEmpty) ? null : name;
  }

  /// Capitalize a slug for display, e.g. 'deep_wreck' -> 'Deep wreck'. A key
  /// that spells a name in another script gives that name (issue #6232).
  static String diveTypeDisplayName(String id) {
    if (id.isEmpty) return 'Recreational';
    return diveTypeNameOfKey(id) ?? capitalizedDiveTypeSlug(id);
  }

  /// The [id] itself, capitalized and with spaces: the form in which exports
  /// before #1834 wrote every type's name.
  static String capitalizedDiveTypeSlug(String id) => id.isEmpty
      ? id
      : id[0].toUpperCase() + id.substring(1).replaceAll('_', ' ');

  /// The runtime this dive measured, or null when it measured none.
  ///
  /// This is what to report: totals, records, charts, SAC and anything
  /// labelled Runtime. Bottom time is left out because it is derived from a
  /// depth threshold, so a dive that only carries one has no runtime (issue
  /// #3304). `measuredRuntimeSecondsSql` is the SQL form.
  ///
  /// Fallback chain:
  /// 1. runtime (explicit, from dive computer/import)
  /// 2. exitTime - entryTime (computed from timestamps)
  /// 3. calculateRuntimeFromProfile() (from profile data), else [profileSpan]
  ///    for a dive read without its samples
  Duration? get measuredRuntime {
    // A draft's times are taps at the site, and a runtime it carries came
    // from the plan it adopted: neither is a reading (issue #637).
    if (isDraft) return null;
    if (runtime != null) return runtime;

    if (entryTime != null && exitTime != null) {
      final computed = exitTime!.difference(entryTime!);
      if (!computed.isNegative && computed > Duration.zero) return computed;
    }

    return calculateRuntimeFromProfile() ?? profileSpan;
  }

  /// [measuredRuntime], else [bottomTime]: an estimate of how long the dive
  /// took, for working out when it ended.
  ///
  /// Use this for a time window (photo matching, overlap checks, surface
  /// intervals, tissue loading), where a table-era log has nothing better.
  /// Never report it as a runtime. `effectiveRuntimeSecondsSql` is the SQL
  /// form.
  Duration? get effectiveRuntime {
    // A draft's window is its taps, or nothing yet while it is open.
    if (isDraft) return _tapSpan;
    return measuredRuntime ?? bottomTime;
  }

  Duration? get _tapSpan {
    if (entryTime == null || exitTime == null) return null;
    final span = exitTime!.difference(entryTime!);
    return span > Duration.zero ? span : null;
  }

  /// The weights gear on this dive that carries lead, with no part of its
  /// own attached (an assembly counts through its parts), in link order.
  List<EquipmentItem> get leadGear => EquipmentLead.carriers(gear);

  /// Every kilogram of lead the diver carried, or null when none is
  /// recorded: the lead typed in the Weights section (the weight entries
  /// when there are any, else a positive legacy [weightAmount]) plus the lead
  /// carried as [leadGear]. The two are different lead (a belt beside a
  /// weighted backplate), so they add rather than one standing in for the
  /// other (issue #4442). This is what the detail page, the buoyancy model,
  /// Insights and the query language all read; the Dart spelling of
  /// `recordedWeightKgSql` (issue #3914).
  double? get recordedWeightKg {
    final legacy = weightAmount;
    final typed = weights.isNotEmpty
        ? weights.fold(0.0, (sum, w) => sum + w.amountKg)
        : (legacy != null && legacy > 0 ? legacy : null);
    final gearKg = EquipmentLead.totalKg(leadGear);
    if (typed == null && gearKg <= 0) return null;
    return (typed ?? 0) + gearKg;
  }

  // CCR/SCR computed properties

  /// Whether this is a CCR dive
  bool get isCCR => diveMode == DiveMode.ccr;

  /// Whether this is an SCR dive
  bool get isSCR => diveMode == DiveMode.scr;

  /// Whether this is a gauge (bottom-timer) dive: depth+time only, no gas
  /// or decompression modeling.
  bool get isGauge => diveMode == DiveMode.gauge;

  /// Whether this is any type of rebreather dive
  bool get isRebreather => isCCR || isSCR;

  /// Get the diluent tank (for CCR dives)
  DiveTank? get diluentTank {
    try {
      return tanks.firstWhere((t) => t.role == TankRole.diluent);
    } catch (_) {
      return null;
    }
  }

  /// Get all bailout tanks
  List<DiveTank> get bailoutTanks =>
      tanks.where((t) => t.role == TankRole.bailout).toList();

  /// RMV: respiratory minute volume in L/min at the surface under [model],
  /// summing gas consumed across every tank that has pressures and a volume.
  /// A cylinder with no volume borrows its matched partner's, a sidemount
  /// pair or back-gas doubles on one gas (#3109).
  ///
  /// This is the diver's property (how much gas their lungs move), so every
  /// cylinder counts. Its pressure-lane sibling [sac] is expressed in bar of
  /// one reference cylinder instead, because a pressure drop is a property
  /// of that cylinder's size (discussions #354, #803). Null on a rebreather
  /// dive, where the lungs draw from the loop, not the cylinders (#3673).
  ///
  /// Takes the model as a parameter rather than reading a provider so the
  /// entity stays free of container dependencies. Callers source it from
  /// `gasModelProvider`. Nothing is added for a safety stop (issue #828), and
  /// surface time at the ends of the recording is left out (see [gasUse]).
  double? rmvFor(GasModel model) {
    final breathing = breathingTanks;
    if (breathing.isEmpty) return null;
    // A breathed cylinder whose pressure is not the gas used (an Avelo
    // Hydrotank, issue #4657) leaves the dive's total gas unknown: summing
    // only the others would understate the rate, as [sac] does not either.
    if (breathesUnmeasuredTank(breathing)) return null;
    // Entered surface minutes of the cylinders whose gas this rate sums.
    final basis = _consumptionBasis(
      _surfaceSecondsWhere((t) => consumptionVolume(t, breathing) != null),
    );
    if (basis == null) return null;
    final (:minutes, :avgPressureBar) = basis;

    // Sum gas consumed across the breathing cylinders (in liters at 1 bar);
    // a suit inflation bottle is not breathed (issue #4243).
    double totalGasLiters = 0;
    int tanksWithData = 0;

    for (final tank in breathing) {
      final volume = consumptionVolume(tank, breathing);
      if (tank.startPressure == null ||
          tank.endPressure == null ||
          volume == null) {
        continue;
      }

      final pressureUsed = tank.startPressure! - tank.endPressure!;
      if (pressureUsed <= 0) continue;

      final startVolume = gasVolume(
        tankSizeLiters: volume,
        pressureBar: tank.startPressure!,
        o2Percent: tank.gasMix.o2,
        hePercent: tank.gasMix.he,
        model: model,
      );
      final endVolume = gasVolume(
        tankSizeLiters: volume,
        pressureBar: tank.endPressure!,
        o2Percent: tank.gasMix.o2,
        hePercent: tank.gasMix.he,
        model: model,
      );
      final gasLiters = startVolume - endVolume;
      if (gasLiters <= 0) continue;

      totalGasLiters += gasLiters;
      tanksWithData++;
    }

    if (tanksWithData == 0 || totalGasLiters <= 0) return null;

    // SAC in liters/min at surface
    return totalGasLiters / minutes / avgPressureBar;
  }

  /// The underwater part of the recording, which [sac] and [rmvFor] divide by
  /// (issue #2930), stretched over the [surfaceBreathing] the cache found:
  /// from the profile when this dive carries one, else [storedGasUse].
  /// Surface intervals in the middle of the dive are left out too (issue
  /// #5308). Null without a profile or a stored window, and then the rates
  /// use [measuredRuntime] and [avgDepth] as they are.
  /// `gasUseSecondsSql` and `gasUseAvgDepthSql` are the SQL forms.
  GasUse? get gasUse {
    if (profile.length < 2) return storedGasUse;
    // Worked out once per profile list and stretch: the detail page asks on
    // every build, and copies of this dive share the list.
    final cached = _gasUseByProfile[profile];
    if (cached != null && cached.breathing == surfaceBreathing) {
      return cached.use;
    }
    final use = gasUseWindowOf(
      profile,
      time: (p) => p.timestamp,
      depth: (p) => p.depth,
      surfaceBreathing: surfaceBreathing,
    )?.use;
    _gasUseByProfile[profile] = (breathing: surfaceBreathing, use: use);
    return use;
  }

  /// [gasUse] by profile list identity, with the stretch it was worked out
  /// for. An entity never mutates its profile, so a list's window cannot
  /// change once worked out.
  static final Expando<({SurfaceBreathing? breathing, GasUse? use})>
  _gasUseByProfile = Expando('gasUseByProfile');

  /// The minutes and ambient pressure a whole-dive rate divides by: the
  /// [measuredRuntime], cut to [gasUse] when that is shorter (a runtime
  /// already shortened by hand is not cut twice), at the depth of [gasUse],
  /// else the recorded [avgDepth]. Null when no rate can be given: a
  /// rebreather, no runtime or no average depth. Without a [gasUse] to give
  /// the depth, a recorded average depth of 0 is none recorded, as the SQL
  /// rates read it (`avg_depth > 0`, issue #5308). Each rate checks its own
  /// cylinders.
  ({double minutes, double avgPressureBar})? _consumptionBasis(
    int surfaceSeconds,
  ) {
    final runtime = measuredRuntime;
    final recordedDepth = avgDepth;
    final use = gasUse;
    if (isRebreather ||
        runtime == null ||
        recordedDepth == null ||
        (use == null && recordedDepth <= 0)) {
      return null;
    }
    final seconds = use == null
        ? runtime.inSeconds
        : math.min(use.seconds, runtime.inSeconds);
    // Minutes the diver entered for breathing a cylinder at the surface after
    // the computer stopped (issue #2930): the logged end pressures include
    // that gas, and those minutes count at 0 m.
    // A dive with no recorded time has no rate, as the statistics say: the
    // entered minutes alone do not make one.
    if (seconds <= 0) return null;
    final total = seconds + surfaceSeconds;
    final depth = use?.avgDepth ?? recordedDepth;
    // Ambient pressure in bar, matching the 1 bar reference that gasVolume
    // returns volumes against.
    return (
      minutes: total / 60,
      avgPressureBar: environment.pressureAtDepth(depth * seconds / total),
    );
  }

  /// Seconds the diver entered for breathing at the surface after the
  /// computer stopped logging (issue #2930) that a rate counts: those of the
  /// breathing cylinders with a logged drop that [contributes] says add gas
  /// to it, a matched pair's shared time once (see [enteredSurfaceSeconds]).
  /// A suit inflation bottle is not breathed, and a cylinder a transmitter
  /// logged ends at its last reading, which holds none of that gas.
  int _surfaceSecondsWhere(bool Function(DiveTank tank) contributes) =>
      enteredSurfaceSeconds([
        for (final t in breathingTanks)
          if (!t.hasPressureSeries &&
              t.startPressure != null &&
              t.endPressure != null &&
              t.startPressure! > t.endPressure!)
            t,
      ], contributes: contributes);

  /// The cylinders that hold breathing gas, in order: every one but a suit
  /// inflation bottle (issue #4243). Gas calculations start from these;
  /// [tanks] is what the dive lists.
  List<DiveTank> get breathingTanks => multi.breathingTanks(tanks);

  /// The cylinders a plan may hold, in order: breathed, and a cylinder the
  /// planner can size gas from, so neither a suit inflation bottle nor a
  /// surface supply hose (issue #5753). See [TankRole.isPlannable].
  List<DiveTank> get plannableTanks => [
    for (final tank in tanks)
      if (tank.role.isPlannable) tank,
  ];

  /// The cylinder whose bar the pressure lane ([sac]) is expressed in, and
  /// the one whose volume converts an unattributed SAC segment to L/min:
  /// on a multi-tank dive the back gas, else the first cylinder; the only
  /// cylinder on a single-tank dive whatever its role. Never a suit inflation
  /// bottle (issue #4243). Null when the dive has no breathing cylinder.
  DiveTank? get sacReferenceTank => sacReferenceTankOf(tanks);

  /// The volume of [sacReferenceTank], its own or its matched partner's
  /// (issue #3109): what turns a SAC in bar of that cylinder into L/min.
  /// Never another cylinder's: a stage's size says nothing about the back
  /// gas. Null when neither is known.
  double? get sacReferenceVolume {
    final reference = sacReferenceTank;
    return reference == null ? null : consumptionVolume(reference, tanks);
  }

  /// SAC: surface air consumption as a tank-pressure drop rate, in bar/min
  /// at the surface, in bar of [sacReferenceTank]. Every other breathed
  /// cylinder adds its drop converted to that cylinder's size (issue #3109,
  /// see [referencePressureDrop]), so a [sacReferenceTank] left idle adds
  /// zero to what the others used (#3974). Null on a rebreather dive, whose
  /// cylinders do not drain with the diver's breathing (issue #3673).
  ///
  /// Needs no cylinder volume, so it exists for every dive-computer download
  /// that carries pressure. Not a unit conversion of [rmvFor] on multi-tank
  /// dives: bar/min from a 12 L back gas and a 7 L stage cannot be averaged,
  /// only converted by volume. A cylinder of unknown size is left out
  /// unless it pairs with the reference (see [isMatchedPair]). Surface time
  /// at the ends of the recording is left out (see [gasUse]).
  double? get sac {
    final reference = sacReferenceTank;
    if (reference == null) return null;
    // A breathed Avelo Hydrotank leaves the dive's total gas unknown (issue
    // #4657), whichever cylinder is the reference: back gas listed before it
    // would otherwise give a SAC without the Hydrotank's gas, as [rmvFor].
    if (breathesUnmeasuredTank(tanks)) return null;
    // Entered surface minutes of the cylinders [referencePressureDrop] sums.
    final basis = _consumptionBasis(
      _surfaceSecondsWhere(
        (t) => referenceBarsPerBar(t, reference, tanks) != null,
      ),
    );
    if (basis == null) return null;
    final (:minutes, :avgPressureBar) = basis;

    final pressureUsed = referencePressureDrop(
      reference: reference,
      tanks: tanks,
    );
    if (pressureUsed == null) return null;

    // SAC in bar/min at surface
    return pressureUsed / minutes / avgPressureBar;
  }

  /// Calculate bottom time from dive profile data.
  ///
  /// Bottom time runs from surface departure to the start of the final
  /// ascent (US Navy convention): the descent counts; stops shallower
  /// than the depth threshold (safety stops, shallow deco) do not, while
  /// deeper stops still count. See [BottomTimeCalculator] for the
  /// threshold rule. The result is bounded by [runtime] when one is set,
  /// so a profile that outlasts the dive cannot report a bottom time longer
  /// than the dive itself.
  ///
  /// Returns null if profile data is insufficient for calculation.
  Duration? calculateBottomTimeFromProfile() {
    final seconds = BottomTimeCalculator.secondsFromSamples([
      for (final point in profile)
        (timestamp: point.timestamp, depth: point.depth),
    ], totalDurationSeconds: runtime?.inSeconds);
    return seconds == null ? null : Duration(seconds: seconds);
  }

  /// Calculate max depth from dive profile data.
  ///
  /// Returns the deepest point recorded in the profile, or null if profile
  /// data is insufficient.
  double? calculateMaxDepthFromProfile() {
    if (profile.isEmpty) return null;

    double maxProfileDepth = 0;
    for (final point in profile) {
      if (point.depth > maxProfileDepth) {
        maxProfileDepth = point.depth;
      }
    }

    return maxProfileDepth > 0 ? maxProfileDepth : null;
  }

  /// Calculate average depth from dive profile data.
  ///
  /// Weights the profile by elapsed time, so uneven sample intervals do not
  /// skew it. Returns null if profile data is insufficient.
  double? calculateAvgDepthFromProfile() {
    final avg = timeWeightedMean(
      profile,
      time: (p) => p.timestamp,
      value: (p) => p.depth,
    );
    return avg != null && avg > 0 ? avg : null;
  }

  /// Calculate runtime (total dive time) from dive profile data.
  ///
  /// Runtime is the total elapsed time from first to last profile point.
  /// Returns null if profile data is insufficient.
  Duration? calculateRuntimeFromProfile() {
    if (profile.isEmpty || profile.length < 2) return null;

    final sortedProfile = List<DiveProfilePoint>.from(profile)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final totalSeconds =
        sortedProfile.last.timestamp - sortedProfile.first.timestamp;

    return totalSeconds > 0 ? Duration(seconds: totalSeconds) : null;
  }

  Dive copyWith({
    String? id,
    String? diverId,
    int? diveNumber,
    String? name,
    bool clearName = false,
    DateTime? dateTime,
    DateTime? entryTime,
    DateTime? exitTime,
    Duration? bottomTime,
    Duration? runtime,
    double? maxDepth,
    double? avgDepth,
    GeoPoint? entryLocation,
    GeoPoint? exitLocation,
    DiveSite? site,
    bool clearSite = false,
    DiveCenter? diveCenter,
    bool clearDiveCenter = false,
    Trip? trip,
    bool clearTrip = false,
    String? tripId,
    bool clearTripId = false,
    List<DiveTank>? tanks,
    List<DiveProfilePoint>? profile,
    Duration? profileSpan,
    GasUse? storedGasUse,
    SurfaceBreathing? surfaceBreathing,
    List<GearLink>? gear,
    String? notes,
    List<String>? photoIds,
    List<MarineSighting>? sightings,
    double? waterTemp,
    double? airTemp,
    bool clearAirTemp = false,
    Visibility? visibility,
    bool clearVisibility = false,
    double? visibilityMeters,
    bool clearVisibilityMeters = false,
    double? visibilityMinMeters,
    bool clearVisibilityMinMeters = false,
    double? visibilityMaxMeters,
    bool clearVisibilityMaxMeters = false,
    List<String>? diveTypeIds,
    DiveTypeEntity? diveType,
    String? buddy,
    String? diveMaster,
    String? diveOperator,
    bool clearDiveOperator = false,
    String? boatName,
    bool clearBoatName = false,
    String? boatCaptain,
    bool clearBoatCaptain = false,
    List<BuddyWithRole>? buddies,
    List<String>? diverRoleIds,
    int? rating,
    CurrentDirection? currentDirection,
    bool clearCurrentDirection = false,
    CurrentStrength? currentStrength,
    bool clearCurrentStrength = false,
    double? swellHeight,
    bool clearSwellHeight = false,
    double? swellMinMeters,
    bool clearSwellMinMeters = false,
    double? swellMaxMeters,
    bool clearSwellMaxMeters = false,
    String? surfaceConditions,
    bool clearSurfaceConditions = false,
    EntryMethod? entryMethod,
    bool clearEntryMethod = false,
    EntryMethod? exitMethod,
    bool clearExitMethod = false,
    WaterType? waterType,
    bool clearWaterType = false,
    ExposureProtection? exposureProtection,
    bool clearExposureProtection = false,
    double? altitude,
    bool clearAltitude = false,
    double? surfacePressure,
    bool clearSurfacePressure = false,
    bool clearDiveNumber = false,
    bool clearBottomTime = false,
    bool clearMaxDepth = false,
    bool clearAvgDepth = false,
    bool clearWaterTemp = false,
    bool clearRating = false,
    Duration? surfaceInterval,
    int? gradientFactorLow,
    int? gradientFactorHigh,
    String? decoAlgorithm,
    int? decoConservatism,
    ComputerTissueSnapshot? computerTissue,
    String? diveComputerModel,
    String? diveComputerSerial,
    String? diveComputerFirmware,
    String? computerId,
    double? weightAmount,
    WeightType? weightType,
    List<DiveWeight>? weights,
    WeightingFeedback? weightingFeedback,
    double? weightingFeedbackKg,
    double? cost,
    String? costCurrency,
    bool? isFavorite,
    bool? excludedFromStats,
    bool? excludedFromGasStats,
    bool? gasSwitchesEdited,
    String? handSetFields,
    int? mediaTimeOffsetSeconds,
    String? coverMediaId,
    bool clearCoverMediaId = false,
    List<Tag>? tags,
    // CCR/SCR fields
    DiveMode? diveMode,
    double? setpointLow,
    double? setpointHigh,
    double? setpointDeco,
    ScrType? scrType,
    double? scrInjectionRate,
    double? scrAdditionRatio,
    String? scrOrificeSize,
    double? assumedVo2,
    GasMix? diluentGas,
    double? loopO2Min,
    double? loopO2Max,
    double? loopO2Avg,
    double? loopVolume,
    ScrubberInfo? scrubber,
    // Dive planner
    bool? isPlanned,
    bool? isDraft,
    String? outingId,
    bool clearOutingId = false,
    bool clearExitTime = false,
    bool clearRuntime = false,
    bool clearSetpoints = false,
    bool clearDiluentGas = false,
    bool clearSetpointLow = false,
    bool clearSetpointHigh = false,
    bool clearSetpointDeco = false,
    bool clearScrType = false,
    bool clearScrInjectionRate = false,
    bool clearScrAdditionRatio = false,
    bool clearScrOrificeSize = false,
    bool clearAssumedVo2 = false,
    bool clearLoopO2Min = false,
    bool clearLoopO2Max = false,
    bool clearLoopO2Avg = false,
    bool clearLoopVolume = false,
    bool clearScrubber = false,
    bool clearWeightingFeedback = false,
    bool clearWeightingFeedbackKg = false,
    bool clearCost = false,
    bool clearCostCurrency = false,
    bool clearWeightAmount = false,
    bool clearWeightType = false,
    // Training courses
    List<String>? courseIds,
    // Import source tracking
    String? importSource,
    String? importId,
    // User-defined custom fields
    List<DiveCustomField>? customFields,
    // Weather fields
    double? windSpeed,
    bool clearWindSpeed = false,
    CurrentDirection? windDirection,
    bool clearWindDirection = false,
    CloudCover? cloudCover,
    bool clearCloudCover = false,
    Precipitation? precipitation,
    bool clearPrecipitation = false,
    Set<WeatherCondition>? weatherConditions,
    double? humidity,
    bool clearHumidity = false,
    String? weatherDescription,
    bool clearWeatherDescription = false,
    int? weatherCode,
    bool clearWeatherCode = false,
    WeatherSource? weatherSource,
    bool clearWeatherSource = false,
    DateTime? weatherFetchedAt,
    bool clearWeatherFetchedAt = false,
  }) {
    return Dive(
      id: id ?? this.id,
      diverId: diverId ?? this.diverId,
      diveNumber: clearDiveNumber ? null : (diveNumber ?? this.diveNumber),
      name: clearName ? null : (name ?? this.name),
      dateTime: dateTime ?? this.dateTime,
      entryTime: entryTime ?? this.entryTime,
      exitTime: clearExitTime ? null : (exitTime ?? this.exitTime),
      bottomTime: clearBottomTime ? null : (bottomTime ?? this.bottomTime),
      runtime: clearRuntime ? null : (runtime ?? this.runtime),
      maxDepth: clearMaxDepth ? null : (maxDepth ?? this.maxDepth),
      avgDepth: clearAvgDepth ? null : (avgDepth ?? this.avgDepth),
      entryLocation: entryLocation ?? this.entryLocation,
      exitLocation: exitLocation ?? this.exitLocation,
      site: clearSite ? null : (site ?? this.site),
      diveCenter: clearDiveCenter ? null : (diveCenter ?? this.diveCenter),
      trip: clearTrip ? null : (trip ?? this.trip),
      tripId: clearTripId ? null : (tripId ?? this.tripId),
      tanks: tanks ?? this.tanks,
      profile: profile ?? this.profile,
      profileSpan: profileSpan ?? this.profileSpan,
      storedGasUse: storedGasUse ?? this.storedGasUse,
      surfaceBreathing: surfaceBreathing ?? this.surfaceBreathing,
      gear: gear ?? this.gear,
      notes: notes ?? this.notes,
      photoIds: photoIds ?? this.photoIds,
      sightings: sightings ?? this.sightings,
      waterTemp: clearWaterTemp ? null : (waterTemp ?? this.waterTemp),
      airTemp: clearAirTemp ? null : (airTemp ?? this.airTemp),
      visibility: clearVisibility ? null : (visibility ?? this.visibility),
      visibilityMeters: clearVisibilityMeters
          ? null
          : (visibilityMeters ?? this.visibilityMeters),
      visibilityMinMeters: clearVisibilityMinMeters
          ? null
          : (visibilityMinMeters ?? this.visibilityMinMeters),
      visibilityMaxMeters: clearVisibilityMaxMeters
          ? null
          : (visibilityMaxMeters ?? this.visibilityMaxMeters),
      diveTypeIds: diveTypeIds ?? this.diveTypeIds,
      diveType: diveType ?? this.diveType,
      buddy: buddy ?? this.buddy,
      diveMaster: diveMaster ?? this.diveMaster,
      diveOperator: clearDiveOperator
          ? null
          : (diveOperator ?? this.diveOperator),
      boatName: clearBoatName ? null : (boatName ?? this.boatName),
      boatCaptain: clearBoatCaptain ? null : (boatCaptain ?? this.boatCaptain),
      buddies: buddies ?? this.buddies,
      diverRoleIds: diverRoleIds ?? this.diverRoleIds,
      rating: clearRating ? null : (rating ?? this.rating),
      currentDirection: clearCurrentDirection
          ? null
          : (currentDirection ?? this.currentDirection),
      currentStrength: clearCurrentStrength
          ? null
          : (currentStrength ?? this.currentStrength),
      swellHeight: clearSwellHeight ? null : (swellHeight ?? this.swellHeight),
      swellMinMeters: clearSwellMinMeters
          ? null
          : (swellMinMeters ?? this.swellMinMeters),
      swellMaxMeters: clearSwellMaxMeters
          ? null
          : (swellMaxMeters ?? this.swellMaxMeters),
      surfaceConditions: clearSurfaceConditions
          ? null
          : (surfaceConditions ?? this.surfaceConditions),
      entryMethod: clearEntryMethod ? null : (entryMethod ?? this.entryMethod),
      exitMethod: clearExitMethod ? null : (exitMethod ?? this.exitMethod),
      waterType: clearWaterType ? null : (waterType ?? this.waterType),
      exposureProtection: clearExposureProtection
          ? null
          : (exposureProtection ?? this.exposureProtection),
      altitude: clearAltitude ? null : (altitude ?? this.altitude),
      surfacePressure: clearSurfacePressure
          ? null
          : (surfacePressure ?? this.surfacePressure),
      surfaceInterval: surfaceInterval ?? this.surfaceInterval,
      gradientFactorLow: gradientFactorLow ?? this.gradientFactorLow,
      gradientFactorHigh: gradientFactorHigh ?? this.gradientFactorHigh,
      decoAlgorithm: decoAlgorithm ?? this.decoAlgorithm,
      decoConservatism: decoConservatism ?? this.decoConservatism,
      computerTissue: computerTissue ?? this.computerTissue,
      diveComputerModel: diveComputerModel ?? this.diveComputerModel,
      diveComputerSerial: diveComputerSerial ?? this.diveComputerSerial,
      diveComputerFirmware: diveComputerFirmware ?? this.diveComputerFirmware,
      computerId: computerId ?? this.computerId,
      weightAmount: clearWeightAmount
          ? null
          : (weightAmount ?? this.weightAmount),
      weightType: clearWeightType ? null : (weightType ?? this.weightType),
      weights: weights ?? this.weights,
      weightingFeedback: clearWeightingFeedback
          ? null
          : (weightingFeedback ?? this.weightingFeedback),
      weightingFeedbackKg: clearWeightingFeedbackKg
          ? null
          : (weightingFeedbackKg ?? this.weightingFeedbackKg),
      cost: clearCost ? null : (cost ?? this.cost),
      costCurrency: clearCostCurrency
          ? null
          : (costCurrency ?? this.costCurrency),
      isFavorite: isFavorite ?? this.isFavorite,
      excludedFromStats: excludedFromStats ?? this.excludedFromStats,
      excludedFromGasStats: excludedFromGasStats ?? this.excludedFromGasStats,
      gasSwitchesEdited: gasSwitchesEdited ?? this.gasSwitchesEdited,
      handSetFields: handSetFields ?? this.handSetFields,
      mediaTimeOffsetSeconds:
          mediaTimeOffsetSeconds ?? this.mediaTimeOffsetSeconds,
      coverMediaId: clearCoverMediaId
          ? null
          : (coverMediaId ?? this.coverMediaId),
      tags: tags ?? this.tags,
      // CCR/SCR fields
      diveMode: diveMode ?? this.diveMode,
      setpointLow: clearSetpoints || clearSetpointLow
          ? null
          : (setpointLow ?? this.setpointLow),
      setpointHigh: clearSetpoints || clearSetpointHigh
          ? null
          : (setpointHigh ?? this.setpointHigh),
      setpointDeco: clearSetpointDeco
          ? null
          : (setpointDeco ?? this.setpointDeco),
      scrType: clearScrType ? null : (scrType ?? this.scrType),
      scrInjectionRate: clearScrInjectionRate
          ? null
          : (scrInjectionRate ?? this.scrInjectionRate),
      scrAdditionRatio: clearScrAdditionRatio
          ? null
          : (scrAdditionRatio ?? this.scrAdditionRatio),
      scrOrificeSize: clearScrOrificeSize
          ? null
          : (scrOrificeSize ?? this.scrOrificeSize),
      assumedVo2: clearAssumedVo2 ? null : (assumedVo2 ?? this.assumedVo2),
      diluentGas: clearDiluentGas ? null : (diluentGas ?? this.diluentGas),
      loopO2Min: clearLoopO2Min ? null : (loopO2Min ?? this.loopO2Min),
      loopO2Max: clearLoopO2Max ? null : (loopO2Max ?? this.loopO2Max),
      loopO2Avg: clearLoopO2Avg ? null : (loopO2Avg ?? this.loopO2Avg),
      loopVolume: clearLoopVolume ? null : (loopVolume ?? this.loopVolume),
      scrubber: clearScrubber ? null : (scrubber ?? this.scrubber),
      // Dive planner
      isPlanned: isPlanned ?? this.isPlanned,
      isDraft: isDraft ?? this.isDraft,
      outingId: clearOutingId ? null : (outingId ?? this.outingId),
      // Training courses
      courseIds: courseIds ?? this.courseIds,
      // Import source tracking
      importSource: importSource ?? this.importSource,
      importId: importId ?? this.importId,
      // User-defined custom fields
      customFields: customFields ?? this.customFields,
      // Weather fields
      windSpeed: clearWindSpeed ? null : (windSpeed ?? this.windSpeed),
      windDirection: clearWindDirection
          ? null
          : (windDirection ?? this.windDirection),
      cloudCover: clearCloudCover ? null : (cloudCover ?? this.cloudCover),
      precipitation: clearPrecipitation
          ? null
          : (precipitation ?? this.precipitation),
      weatherConditions: weatherConditions ?? this.weatherConditions,
      humidity: clearHumidity ? null : (humidity ?? this.humidity),
      weatherDescription: clearWeatherDescription
          ? null
          : (weatherDescription ?? this.weatherDescription),
      weatherCode: clearWeatherCode ? null : (weatherCode ?? this.weatherCode),
      weatherSource: clearWeatherSource
          ? null
          : (weatherSource ?? this.weatherSource),
      weatherFetchedAt: clearWeatherFetchedAt
          ? null
          : (weatherFetchedAt ?? this.weatherFetchedAt),
    );
  }

  @override
  List<Object?> get props => [
    id,
    diverId,
    diveNumber,
    name,
    dateTime,
    entryTime,
    exitTime,
    bottomTime,
    runtime,
    maxDepth,
    avgDepth,
    entryLocation,
    exitLocation,
    site,
    diveCenter,
    trip,
    tripId,
    tanks,
    profile,
    profileSpan,
    storedGasUse,
    surfaceBreathing,
    gear,
    notes,
    photoIds,
    sightings,
    waterTemp,
    airTemp,
    visibility,
    visibilityMeters,
    visibilityMinMeters,
    visibilityMaxMeters,
    diveTypeIds,
    diveType,
    buddy,
    diveMaster,
    diveOperator,
    boatName,
    boatCaptain,
    buddies,
    diverRoleIds,
    rating,
    currentDirection,
    currentStrength,
    swellHeight,
    swellMinMeters,
    swellMaxMeters,
    surfaceConditions,
    entryMethod,
    exitMethod,
    waterType,
    exposureProtection,
    altitude,
    surfacePressure,
    surfaceInterval,
    gradientFactorLow,
    gradientFactorHigh,
    decoAlgorithm,
    decoConservatism,
    computerTissue,
    diveComputerModel,
    diveComputerSerial,
    diveComputerFirmware,
    computerId,
    weightAmount,
    weightType,
    weights,
    weightingFeedback,
    weightingFeedbackKg,
    cost,
    costCurrency,
    isFavorite,
    excludedFromStats,
    excludedFromGasStats,
    gasSwitchesEdited,
    handSetFields,
    mediaTimeOffsetSeconds,
    coverMediaId,
    tags,
    // CCR/SCR fields
    diveMode,
    setpointLow,
    setpointHigh,
    setpointDeco,
    scrType,
    scrInjectionRate,
    scrAdditionRatio,
    scrOrificeSize,
    assumedVo2,
    diluentGas,
    loopO2Min,
    loopO2Max,
    loopO2Avg,
    loopVolume,
    scrubber,
    // Dive planner
    isPlanned,
    isDraft,
    outingId,
    // Training courses
    courseIds,
    // Import source tracking
    importSource,
    importId,
    // User-defined custom fields
    customFields,
    // Weather fields
    windSpeed,
    windDirection,
    cloudCover,
    precipitation,
    weatherConditions,
    humidity,
    weatherDescription,
    weatherCode,
    weatherSource,
    weatherFetchedAt,
  ];
}

/// Single point in the dive profile time series
class DiveProfilePoint extends Equatable {
  final int timestamp; // seconds from dive start
  final double depth; // meters
  final double? temperature; // celsius
  final int? heartRate; // bpm
  final double? heading; // compass heading in degrees (0-359); null if absent
  // CCR/SCR rebreather data (v1.5)
  final double? setpoint; // Current setpoint at this sample (bar)
  final double? ppO2; // Measured/calculated ppO2 (bar)
  // Individual O2 cell readings (bar), stored raw; null when absent
  final double? o2Sensor1;
  final double? o2Sensor2;
  final double? o2Sensor3;
  final double? o2Sensor4;
  final double? o2Sensor5;
  final double? o2Sensor6;
  // Raw O2 cell output (mV); null when absent. Present even when the matching
  // o2SensorN is null because the logged calibration was untrusted (#810)
  final int? o2SensorMv1;
  final int? o2SensorMv2;
  final int? o2SensorMv3;
  final int? o2SensorMv4;
  final int? o2SensorMv5;
  final int? o2SensorMv6;
  // Wearable integration (v2.0)
  final String? heartRateSource; // 'diveComputer', 'appleWatch', 'garmin'
  // Decompression data
  final double? cns; // CNS percentage 0-100
  final int? ndl; // No Decompression Limit in seconds
  final double? ceiling; // Deco ceiling in meters
  final double? ascentRate; // Ascent rate in m/min
  final int? rbt; // Remaining Bottom Time in seconds
  final int? decoType; // 0=NDL, 1=safety stop, 2=deco stop, 3=deep stop
  final int? tts; // Time To Surface in seconds
  // Computer-reported tissue loading, both whole percents; null when the
  // source carried none. Never computed by the app.
  final int? gf99; // Computer-reported GF99, percent
  final int? n2Load; // Computer-reported aggregate N2 tissue loading, percent
  // Shearwater Avelo mode (issue #4664), as the computer logged them; null
  // outside Avelo mode and where the computer logged no value.
  final double? aveloBuoyancy; // kg, negative is heavy
  final int? aveloGasRemaining; // Hydrotank gas remaining, percent
  final double? computerRmv; // The computer's own RMV, L/min
  // The computer's own pitch in degrees, positive head up (Halcyon Symbios,
  // issue #5098); null when the computer logs none.
  final double? trim;

  const DiveProfilePoint({
    required this.timestamp,
    required this.depth,
    this.temperature,
    this.heartRate,
    this.heading,
    this.setpoint,
    this.ppO2,
    this.o2Sensor1,
    this.o2Sensor2,
    this.o2Sensor3,
    this.o2Sensor4,
    this.o2Sensor5,
    this.o2Sensor6,
    this.o2SensorMv1,
    this.o2SensorMv2,
    this.o2SensorMv3,
    this.o2SensorMv4,
    this.o2SensorMv5,
    this.o2SensorMv6,
    this.heartRateSource,
    this.cns,
    this.ndl,
    this.ceiling,
    this.ascentRate,
    this.rbt,
    this.decoType,
    this.tts,
    this.gf99,
    this.n2Load,
    this.aveloBuoyancy,
    this.aveloGasRemaining,
    this.computerRmv,
    this.trim,
  });

  DiveProfilePoint copyWith({
    int? timestamp,
    double? depth,
    double? temperature,
    int? heartRate,
    double? heading,
    double? setpoint,
    double? ppO2,
    double? o2Sensor1,
    double? o2Sensor2,
    double? o2Sensor3,
    double? o2Sensor4,
    double? o2Sensor5,
    double? o2Sensor6,
    int? o2SensorMv1,
    int? o2SensorMv2,
    int? o2SensorMv3,
    int? o2SensorMv4,
    int? o2SensorMv5,
    int? o2SensorMv6,
    String? heartRateSource,
    double? cns,
    int? ndl,
    double? ceiling,
    double? ascentRate,
    int? rbt,
    int? decoType,
    int? tts,
    int? gf99,
    int? n2Load,
    double? aveloBuoyancy,
    int? aveloGasRemaining,
    double? computerRmv,
    double? trim,
  }) {
    return DiveProfilePoint(
      timestamp: timestamp ?? this.timestamp,
      depth: depth ?? this.depth,
      temperature: temperature ?? this.temperature,
      heartRate: heartRate ?? this.heartRate,
      heading: heading ?? this.heading,
      setpoint: setpoint ?? this.setpoint,
      ppO2: ppO2 ?? this.ppO2,
      o2Sensor1: o2Sensor1 ?? this.o2Sensor1,
      o2Sensor2: o2Sensor2 ?? this.o2Sensor2,
      o2Sensor3: o2Sensor3 ?? this.o2Sensor3,
      o2Sensor4: o2Sensor4 ?? this.o2Sensor4,
      o2Sensor5: o2Sensor5 ?? this.o2Sensor5,
      o2Sensor6: o2Sensor6 ?? this.o2Sensor6,
      o2SensorMv1: o2SensorMv1 ?? this.o2SensorMv1,
      o2SensorMv2: o2SensorMv2 ?? this.o2SensorMv2,
      o2SensorMv3: o2SensorMv3 ?? this.o2SensorMv3,
      o2SensorMv4: o2SensorMv4 ?? this.o2SensorMv4,
      o2SensorMv5: o2SensorMv5 ?? this.o2SensorMv5,
      o2SensorMv6: o2SensorMv6 ?? this.o2SensorMv6,
      heartRateSource: heartRateSource ?? this.heartRateSource,
      cns: cns ?? this.cns,
      ndl: ndl ?? this.ndl,
      ceiling: ceiling ?? this.ceiling,
      ascentRate: ascentRate ?? this.ascentRate,
      rbt: rbt ?? this.rbt,
      decoType: decoType ?? this.decoType,
      tts: tts ?? this.tts,
      gf99: gf99 ?? this.gf99,
      n2Load: n2Load ?? this.n2Load,
      aveloBuoyancy: aveloBuoyancy ?? this.aveloBuoyancy,
      aveloGasRemaining: aveloGasRemaining ?? this.aveloGasRemaining,
      computerRmv: computerRmv ?? this.computerRmv,
      trim: trim ?? this.trim,
    );
  }

  @override
  List<Object?> get props => [
    timestamp,
    depth,
    temperature,
    heartRate,
    heading,
    setpoint,
    ppO2,
    o2Sensor1,
    o2Sensor2,
    o2Sensor3,
    o2Sensor4,
    o2Sensor5,
    o2Sensor6,
    o2SensorMv1,
    o2SensorMv2,
    o2SensorMv3,
    o2SensorMv4,
    o2SensorMv5,
    o2SensorMv6,
    heartRateSource,
    cns,
    ndl,
    ceiling,
    ascentRate,
    rbt,
    decoType,
    tts,
    gf99,
    n2Load,
    aveloBuoyancy,
    aveloGasRemaining,
    computerRmv,
    trim,
  ];
}

/// Per-tank pressure reading at a specific timestamp
/// Used for multi-tank dives with AI transmitters providing
/// continuous pressure data for each tank
class TankPressurePoint extends Equatable {
  final String tankId;
  final int timestamp; // seconds from dive start
  final double pressure; // bar

  const TankPressurePoint({
    required this.tankId,
    required this.timestamp,
    required this.pressure,
  });

  @override
  List<Object?> get props => [tankId, timestamp, pressure];
}

/// Marine life sighting during a dive
class MarineSighting extends Equatable {
  final String id;
  final String speciesId;
  final String speciesName;

  /// Whether it names a group of animals, not a species (issue #5692). Read
  /// for documents that list what was seen; false where the species entry
  /// was not read.
  final bool isGroup;

  /// Seen, a REEF group, or [SightingAbundance.exact] with [count].
  final SightingAbundance abundance;

  /// The exact number of animals for [SightingAbundance.exact]; 1 otherwise.
  final int count;
  final String notes;

  /// When in the dive it was seen, in seconds from the dive start, or null
  /// (issue #5092).
  final int? seenAtSeconds;

  const MarineSighting({
    required this.id,
    required this.speciesId,
    required this.speciesName,
    this.isGroup = false,
    this.abundance = SightingAbundance.seen,
    this.count = 1,
    this.notes = '',
    this.seenAtSeconds,
  });

  /// [abundance] and [count] together.
  SightingAmount get amount => (abundance: abundance, count: count);

  MarineSighting copyWith({
    String? id,
    String? speciesId,
    String? speciesName,
    bool? isGroup,
    SightingAbundance? abundance,
    int? count,
    String? notes,
    int? seenAtSeconds,
  }) {
    return MarineSighting(
      id: id ?? this.id,
      speciesId: speciesId ?? this.speciesId,
      speciesName: speciesName ?? this.speciesName,
      isGroup: isGroup ?? this.isGroup,
      abundance: abundance ?? this.abundance,
      count: count ?? this.count,
      notes: notes ?? this.notes,
      seenAtSeconds: seenAtSeconds ?? this.seenAtSeconds,
    );
  }

  @override
  List<Object?> get props => [
    id,
    speciesId,
    speciesName,
    isGroup,
    abundance,
    count,
    notes,
    seenAtSeconds,
  ];
}

/// CO₂ scrubber information for rebreather dives (v1.5)
class ScrubberInfo extends Equatable {
  final String type; // e.g., 'Sofnolime 797', 'ExtendAir'
  final int? ratedMinutes; // Manufacturer rated duration
  final int? remainingMinutes; // Estimated remaining at dive start

  const ScrubberInfo({
    required this.type,
    this.ratedMinutes,
    this.remainingMinutes,
  });

  /// Percentage of scrubber life used (0-100)
  double? get usedPercent {
    if (ratedMinutes == null || remainingMinutes == null) return null;
    if (ratedMinutes == 0) return 100.0;
    return ((ratedMinutes! - remainingMinutes!) / ratedMinutes!) * 100;
  }

  /// Percentage of scrubber life remaining (0-100)
  double? get remainingPercent {
    final used = usedPercent;
    if (used == null) return null;
    return 100.0 - used;
  }

  ScrubberInfo copyWith({
    String? type,
    int? ratedMinutes,
    int? remainingMinutes,
  }) {
    return ScrubberInfo(
      type: type ?? this.type,
      ratedMinutes: ratedMinutes ?? this.ratedMinutes,
      remainingMinutes: remainingMinutes ?? this.remainingMinutes,
    );
  }

  @override
  List<Object?> get props => [type, ratedMinutes, remainingMinutes];
}
