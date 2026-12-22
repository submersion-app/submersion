import 'package:clock/clock.dart';
import 'package:equatable/equatable.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';

/// Dive trip entity - represents a group of dives at a destination
class Trip extends Equatable {
  final String id;
  final String? diverId;
  final String name;

  /// The trip's first and last day, both null for a trip not dated yet
  /// (issue #5287): one planned before it is booked. Never only one of
  /// them; read [hasDates] before either.
  final DateTime? startDate;
  final DateTime? endDate;
  final String? location;
  final String? resortName;
  final String? liveaboardName;
  final TripType tripType;
  final String notes;
  final bool isShared;

  /// Return flight departure, wall-clock-as-UTC (the dive-time frame).
  final DateTime? returnFlightAt;

  /// Scrubber margin overrides (condition phase 4b): the diver's own dive
  /// count and runtime per dive for this trip. Null means estimate from
  /// recent history.
  final int? expectedDives;
  final int? expectedRuntimeMinutes;

  /// Fill forecast inputs (issue #2325, v249): the divers breathing from the
  /// trip's cylinders (at least 1), and a dives-per-day target (null derives
  /// it from the itinerary, the expected dives or recent trips).
  final int diversSharingCylinders;
  final int? divesPerDayTarget;

  /// The larger trip this one is a side trip of (issue #3658), or null for a
  /// trip of its own. Read through `effectiveParentId`: a stored link can
  /// name a trip that is gone or is itself a side trip, and that counts as
  /// no parent.
  final String? parentTripId;

  /// The photo chosen to stand for this trip (issue #2023), or null. A soft
  /// reference: `CoverPhotoRepository` decides whether it still qualifies.
  /// Written only by the cover writer, never by a general save.
  final String? coverMediaId;

  /// The visibility scale every dive on this trip reads on (issue #5543),
  /// or null for "Use my default", the diver's own per-water-type scales.
  /// A side trip with none takes its valid parent's.
  final VisibilityScalePreset? visibilityScalePreset;

  /// The trip's own Custom thresholds in metres. Kept when the preset moves
  /// off Custom, so switching back restores them; read only while
  /// [visibilityScalePreset] is [VisibilityScalePreset.custom].
  final double? visibilityExcellentM;
  final double? visibilityGoodM;
  final double? visibilityModerateM;
  final DateTime createdAt;
  final DateTime updatedAt;

  const Trip({
    required this.id,
    this.diverId,
    required this.name,
    this.startDate,
    this.endDate,
    this.location,
    this.resortName,
    this.liveaboardName,
    this.tripType = TripType.shore,
    this.notes = '',
    this.isShared = false,
    this.returnFlightAt,
    this.expectedDives,
    this.expectedRuntimeMinutes,
    this.diversSharingCylinders = 1,
    this.divesPerDayTarget,
    this.parentTripId,
    this.coverMediaId,
    this.visibilityScalePreset,
    this.visibilityExcellentM,
    this.visibilityGoodM,
    this.visibilityModerateM,
    required this.createdAt,
    required this.updatedAt,
  }) : assert(
         (startDate == null) == (endDate == null),
         'A trip has both dates or neither',
       );

  /// Whether the trip has dates. A trip without them is listed apart, holds
  /// no dives, and every date-driven feature skips it (issue #5287).
  bool get hasDates => startDate != null && endDate != null;

  /// Duration of the trip in days.
  ///
  /// Counted in calendar days (UTC date-only) so a trip spanning a local DST
  /// spring-forward isn't undercounted: `Duration.inDays` floors elapsed hours,
  /// and a 23-hour calendar day would otherwise drop a day (e.g. Mar 7-10 is
  /// 71 local hours -> 3 instead of 4).
  ///
  /// Null for a trip with no dates.
  int? get durationDays =>
      hasDates ? calendarDaysBetween(startDate!, endDate!) + 1 : null;

  /// Check if this is a liveaboard trip
  bool get isLiveaboard => tripType == TripType.liveaboard;

  /// Check if this is a resort-based trip
  bool get isResort => tripType == TripType.resort;

  /// Get display subtitle (resort, liveaboard, or location)
  String? get subtitle {
    if (isLiveaboard) return liveaboardName;
    if (isResort) return resortName;
    return location;
  }

  /// Check if a date falls within this trip. Never for a trip with no
  /// dates.
  bool containsDate(DateTime date) {
    final startDate = this.startDate, endDate = this.endDate;
    if (startDate == null || endDate == null) return false;
    final dateOnly = DateTime(date.year, date.month, date.day);
    final start = DateTime(startDate.year, startDate.month, startDate.day);
    final end = DateTime(endDate.year, endDate.month, endDate.day);
    return !dateOnly.isBefore(start) && !dateOnly.isAfter(end);
  }

  /// Whether the trip's first day is still ahead of [date] (date-only, same
  /// normalization as [containsDate]).
  ///
  /// Takes its reference date rather than reading the clock, so a caller
  /// classifying several trips in one pass can measure every one of them
  /// against a single captured instant. [isInProgress] and [isUpcoming] each
  /// call `DateTime.now()` themselves, so combining them with a locally
  /// captured "now" mixes clock reads that can straddle midnight.
  ///
  /// False for a trip with no dates.
  bool startsAfter(DateTime date) {
    final startDate = this.startDate;
    if (startDate == null) return false;
    final dateOnly = DateTime(date.year, date.month, date.day);
    final start = DateTime(startDate.year, startDate.month, startDate.day);
    return start.isAfter(dateOnly);
  }

  /// Whether the trip's last day is behind [date] (date-only, same
  /// normalization as [startsAfter]): the trip is over. Takes its
  /// reference date for the same reason, so "past" is one clock read
  /// rather than [isUpcoming] and [isInProgress] reading it twice.
  ///
  /// False for a trip with no dates: it is not over, and the trip list
  /// sections it apart before asking.
  bool endsBefore(DateTime date) {
    final endDate = this.endDate;
    if (endDate == null) return false;
    final dateOnly = DateTime(date.year, date.month, date.day);
    final end = DateTime(endDate.year, endDate.month, endDate.day);
    return end.isBefore(dateOnly);
  }

  /// Whether this trip is upcoming or currently underway (date-only
  /// comparison, same normalization as [containsDate]).
  ///
  /// False for a trip with no dates.
  bool get isUpcoming {
    final endDate = this.endDate;
    if (endDate == null) return false;
    final now = clock.now();
    final today = DateTime(now.year, now.month, now.day);
    final end = DateTime(endDate.year, endDate.month, endDate.day);
    return !end.isBefore(today);
  }

  /// Whether the trip has started but not yet ended (date-only). False for
  /// a trip with no dates.
  bool get isInProgress {
    final startDate = this.startDate, endDate = this.endDate;
    if (startDate == null || endDate == null) return false;
    final now = clock.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = DateTime(startDate.year, startDate.month, startDate.day);
    final end = DateTime(endDate.year, endDate.month, endDate.day);
    return !start.isAfter(today) && !end.isBefore(today);
  }

  /// Calendar days until the trip starts (0 when started or starting today).
  ///
  /// Counted in UTC date-only so a DST spring-forward between today and the
  /// start date can't shave a day off the countdown (a local 23-hour day would
  /// make `Duration.inDays` truncate 47 hours to 1 day instead of 2).
  ///
  /// 0 for a trip with no dates; callers show no countdown for one.
  int get daysUntilStart {
    final startDate = this.startDate;
    if (startDate == null) return 0;
    final diff = calendarDaysBetween(clock.now(), startDate);
    return diff < 0 ? 0 : diff;
  }

  /// The trip's own usable visibility scale (issue #5543), or null: none
  /// set, or a Custom scale with a missing threshold or thresholds that do
  /// not descend. Null lets the dive fall back (to the parent trip, then to
  /// the diver), as a broken diver override falls back to salt.
  VisibilityScale? get visibilityScale {
    final preset = visibilityScalePreset;
    if (preset == null) return null;
    if (preset != VisibilityScalePreset.custom) {
      return VisibilityScale.forPreset(preset);
    }
    final excellent = visibilityExcellentM;
    final good = visibilityGoodM;
    final moderate = visibilityModerateM;
    if (excellent == null || good == null || moderate == null) return null;
    final scale = VisibilityScale(
      excellentAtOrAboveM: excellent,
      goodAtOrAboveM: good,
      moderateAtOrAboveM: moderate,
    );
    return scale.isValid ? scale : null;
  }

  Trip copyWith({
    String? id,
    String? diverId,
    String? name,
    Object? startDate = _undefined,
    Object? endDate = _undefined,
    Object? location = _undefined,
    Object? resortName = _undefined,
    Object? liveaboardName = _undefined,
    TripType? tripType,
    String? notes,
    bool? isShared,
    Object? returnFlightAt = _undefined,
    Object? expectedDives = _undefined,
    Object? expectedRuntimeMinutes = _undefined,
    int? diversSharingCylinders,
    Object? divesPerDayTarget = _undefined,
    Object? parentTripId = _undefined,
    Object? coverMediaId = _undefined,
    Object? visibilityScalePreset = _undefined,
    Object? visibilityExcellentM = _undefined,
    Object? visibilityGoodM = _undefined,
    Object? visibilityModerateM = _undefined,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Trip(
      id: id ?? this.id,
      diverId: diverId ?? this.diverId,
      name: name ?? this.name,
      startDate: startDate == _undefined
          ? this.startDate
          : startDate as DateTime?,
      endDate: endDate == _undefined ? this.endDate : endDate as DateTime?,
      location: location == _undefined ? this.location : location as String?,
      resortName: resortName == _undefined
          ? this.resortName
          : resortName as String?,
      liveaboardName: liveaboardName == _undefined
          ? this.liveaboardName
          : liveaboardName as String?,
      tripType: tripType ?? this.tripType,
      notes: notes ?? this.notes,
      isShared: isShared ?? this.isShared,
      returnFlightAt: returnFlightAt == _undefined
          ? this.returnFlightAt
          : returnFlightAt as DateTime?,
      expectedDives: expectedDives == _undefined
          ? this.expectedDives
          : expectedDives as int?,
      expectedRuntimeMinutes: expectedRuntimeMinutes == _undefined
          ? this.expectedRuntimeMinutes
          : expectedRuntimeMinutes as int?,
      diversSharingCylinders:
          diversSharingCylinders ?? this.diversSharingCylinders,
      divesPerDayTarget: divesPerDayTarget == _undefined
          ? this.divesPerDayTarget
          : divesPerDayTarget as int?,
      parentTripId: parentTripId == _undefined
          ? this.parentTripId
          : parentTripId as String?,
      coverMediaId: coverMediaId == _undefined
          ? this.coverMediaId
          : coverMediaId as String?,
      visibilityScalePreset: visibilityScalePreset == _undefined
          ? this.visibilityScalePreset
          : visibilityScalePreset as VisibilityScalePreset?,
      visibilityExcellentM: visibilityExcellentM == _undefined
          ? this.visibilityExcellentM
          : (visibilityExcellentM as num?)?.toDouble(),
      visibilityGoodM: visibilityGoodM == _undefined
          ? this.visibilityGoodM
          : (visibilityGoodM as num?)?.toDouble(),
      visibilityModerateM: visibilityModerateM == _undefined
          ? this.visibilityModerateM
          : (visibilityModerateM as num?)?.toDouble(),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    diverId,
    name,
    startDate,
    endDate,
    location,
    resortName,
    liveaboardName,
    tripType,
    notes,
    isShared,
    returnFlightAt,
    expectedDives,
    expectedRuntimeMinutes,
    diversSharingCylinders,
    divesPerDayTarget,
    parentTripId,
    coverMediaId,
    visibilityScalePreset,
    visibilityExcellentM,
    visibilityGoodM,
    visibilityModerateM,
    createdAt,
    updatedAt,
  ];
}

// Sentinel value for distinguishing null from undefined in copyWith
const _undefined = Object();

/// Whole calendar days from [from] to [to], computed in UTC date-only so the
/// result is DST-immune (UTC has no daylight-saving transitions, so every day
/// is exactly 24 hours). Negative when [to] is before [from].
///
/// Public so screens that count days over a trip range (the header
/// editor's duration label) share one implementation with [Trip.durationDays] rather
/// than reaching for `Duration.inDays`, which floors elapsed hours and so
/// loses a day whenever the range spans a local spring-forward.
int calendarDaysBetween(DateTime from, DateTime to) {
  final a = DateTime.utc(from.year, from.month, from.day);
  final b = DateTime.utc(to.year, to.month, to.day);
  return b.difference(a).inDays;
}

/// Trip with computed statistics
class TripWithStats extends Equatable {
  final Trip trip;
  final int diveCount;

  /// Total time in the water across the trip's dives, in seconds.
  ///
  /// Runtime (surface to surface). This is the same
  /// `measuredRuntimeSecondsSql` total the statistics page reports, so a
  /// trip's hours agree with the overall dive-time figure instead of
  /// undercounting every ascent (issue #889). A dive with only a bottom time
  /// adds nothing (issue #3304).
  final int totalRuntime; // seconds
  final double? maxDepth;
  final double? avgDepth;

  const TripWithStats({
    required this.trip,
    this.diveCount = 0,
    this.totalRuntime = 0,
    this.maxDepth,
    this.avgDepth,
  });

  /// Total runtime formatted as hours:minutes
  String get formattedRuntime {
    final hours = totalRuntime ~/ 3600;
    final minutes = (totalRuntime % 3600) ~/ 60;
    if (hours > 0) {
      return '${hours}h ${minutes}m';
    }
    return '${minutes}m';
  }

  @override
  List<Object?> get props => [
    trip,
    diveCount,
    totalRuntime,
    maxDepth,
    avgDepth,
  ];
}
