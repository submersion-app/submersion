import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart' as domain;

/// Most recent start first, and trips with no dates (issue #5287) after
/// every dated one, as the trip list reads them.
final List<OrderClauseGenerator<$TripsTable>> tripsLatestFirst = [
  (t) => OrderingTerm.asc(t.startDate.isNull()),
  (t) => OrderingTerm.desc(t.startDate),
];

/// Refuses [trip] with only one of its dates (issue #5287): the entity's
/// assert is gone in a release build, and a stored half pair reads as
/// undated, so a write never makes one.
void checkTripDates(domain.Trip trip) {
  if ((trip.startDate == null) != (trip.endDate == null)) {
    throw ArgumentError.value(trip.id, 'trip', 'has both dates or neither');
  }
}

/// The domain trip for a Drift [row].
domain.Trip tripFromRow(Trip row) {
  return domain.Trip(
    id: row.id,
    diverId: row.diverId,
    name: row.name,
    startDate: storedTripDay(row.startDate, row.endDate),
    endDate: storedTripDay(row.endDate, row.startDate),
    location: row.location,
    resortName: row.resortName,
    liveaboardName: row.liveaboardName,
    notes: row.notes,
    tripType: TripType.fromName(row.tripType),
    isShared: row.isShared,
    // Wall-clock-as-UTC: decode with isUtc so the stored components are
    // preserved rather than shifted into the device's timezone.
    returnFlightAt: row.returnFlightAt != null
        ? DateTime.fromMillisecondsSinceEpoch(row.returnFlightAt!, isUtc: true)
        : null,
    expectedDives: row.expectedDives,
    expectedRuntimeMinutes: row.expectedRuntimeMinutes,
    diversSharingCylinders: row.diversSharingCylinders,
    divesPerDayTarget: row.divesPerDayTarget,
    parentTripId: row.parentTripId,
    coverMediaId: row.coverMediaId,
    visibilityScalePreset: tripVisibilityPresetFrom(row.visibilityScale),
    visibilityExcellentM: row.visibilityExcellentM,
    visibilityGoodM: row.visibilityGoodM,
    visibilityModerateM: row.visibilityModerateM,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
  );
}

/// Shared mapper for customSelect rows (searchTrips, readTripForDate in
/// trip_reads.dart, getAllTripsWithStats) so a new trips column cannot silently miss one
/// of the hand-written sites.
domain.Trip tripFromData(Map<String, Object?> data) {
  return domain.Trip(
    id: data['id'] as String,
    diverId: data['diver_id'] as String?,
    name: data['name'] as String,
    startDate: storedTripDay(
      data['start_date'] as int?,
      data['end_date'] as int?,
    ),
    endDate: storedTripDay(
      data['end_date'] as int?,
      data['start_date'] as int?,
    ),
    location: data['location'] as String?,
    resortName: data['resort_name'] as String?,
    liveaboardName: data['liveaboard_name'] as String?,
    notes: (data['notes'] as String?) ?? '',
    tripType: TripType.fromName((data['trip_type'] as String?) ?? 'shore'),
    isShared: (data['is_shared'] as int? ?? 0) != 0,
    // Wall-clock-as-UTC: decode with isUtc so the stored components are
    // preserved rather than shifted into the device's timezone.
    returnFlightAt: data['return_flight_at'] != null
        ? DateTime.fromMillisecondsSinceEpoch(
            data['return_flight_at'] as int,
            isUtc: true,
          )
        : null,
    expectedDives: data['expected_dives'] as int?,
    expectedRuntimeMinutes: data['expected_runtime_minutes'] as int?,
    diversSharingCylinders: (data['divers_sharing_cylinders'] as int?) ?? 1,
    divesPerDayTarget: data['dives_per_day_target'] as int?,
    parentTripId: data['parent_trip_id'] as String?,
    coverMediaId: data['cover_media_id'] as String?,
    visibilityScalePreset: tripVisibilityPresetFrom(
      data['visibility_scale'] as String?,
    ),
    visibilityExcellentM: (data['visibility_excellent_m'] as num?)?.toDouble(),
    visibilityGoodM: (data['visibility_good_m'] as num?)?.toDouble(),
    visibilityModerateM: (data['visibility_moderate_m'] as num?)?.toDouble(),
    createdAt: DateTime.fromMillisecondsSinceEpoch(data['created_at'] as int),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(data['updated_at'] as int),
  );
}

/// One of a trip's two stored days, or null when the trip has no dates
/// (issue #5287). A row carrying only one of them (a corrupt or hand-edited
/// database; no build writes one) reads as undated rather than throwing.
DateTime? storedTripDay(int? ms, int? otherMs) => ms == null || otherMs == null
    ? null
    : DateTime.fromMillisecondsSinceEpoch(ms);

/// A stored trip visibility preset name (issue #5543), or null for none. A
/// name this build does not know (a newer peer's) reads as none, so the
/// dive falls back to the diver's own scale.
VisibilityScalePreset? tripVisibilityPresetFrom(String? name) =>
    name == null ? null : VisibilityScalePreset.values.asNameMap()[name];
