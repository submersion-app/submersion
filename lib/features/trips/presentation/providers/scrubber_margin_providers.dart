import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/exposure_unit.dart';
import 'package:submersion/features/equipment/data/repositories/service_schedule_repository.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/equipment/domain/services/dive_sensor_summary_service.dart';
import 'package:submersion/features/equipment/domain/services/service_due_engine.dart';
import 'package:submersion/features/equipment/domain/services/service_time_of_day.dart';
import 'package:submersion/features/equipment/presentation/providers/dive_sensor_summary_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_exposure_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/trips/data/repositories/trip_history_repository.dart';
import 'package:submersion/features/trips/domain/entities/scrubber_margin.dart';
import 'package:submersion/features/trips/domain/services/scrubber_margin_service.dart';
import 'package:submersion/features/trips/presentation/providers/liveaboard_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/features/trips/domain/services/trip_dive_days.dart';
import 'package:submersion/features/trips/domain/services/trip_gear_scope.dart';
import 'package:submersion/features/trips/presentation/providers/trip_gear_ids_providers.dart';

/// The built-in service kind whose clock marks the last repack: its baseline
/// date, else its newest record.
const scrubberRepackKindId = 'scrubber-repack';

/// The rebreather attribute carrying the rated scrubber duration in hours.
const scrubberDurationHoursKey = 'scrubber_duration_h';

final tripHistoryRepositoryProvider = Provider<TripHistoryRepository>(
  (ref) => TripHistoryRepository(),
);

/// One margin per active rebreather of the trip's diver that is on the
/// trip (packed, or installed in packed gear; issue #2727) and has an
/// active scrubber-repack clock, computed as of the trip start: loop
/// minutes since the last repack (the repack clock's anchor as of the
/// start), the diver's own overrides on the trip, and the medians of recent
/// history (see [computeScrubberMargin]). The margin is that clock
/// projected onto the trip, so a unit whose clock was removed or paused has
/// none, whatever its rated duration (#2606). Nor has one the diver does not
/// own (#3326): its clocks are stored but not theirs to keep. Empty for an unknown trip or
/// one with no such rebreather on it. A provider, never a stored finding.
final tripScrubberMarginsProvider =
    FutureProvider.family<List<ScrubberMargin>, String>((ref, tripId) async {
      final equipment = ref.watch(equipmentRepositoryProvider);
      final records = ref.watch(serviceRecordRepositoryProvider);
      final schedules = ref.watch(serviceScheduleRepositoryProvider);
      final trips = ref.watch(tripRepositoryProvider);
      final itinerary = ref.watch(itineraryDayRepositoryProvider);
      ref.invalidateSelfWhen(equipment.watchEquipmentChanges());
      // The rated duration is an attribute (scrubber_duration_h).
      ref.invalidateSelfWhen(equipment.watchAttributeChanges());
      ref.invalidateSelfWhen(
        ref.watch(diveRepositoryProvider).watchDiveDetailChanges(),
      );
      ref.invalidateSelfWhen(records.watchServiceRecordsChanges());
      ref.invalidateSelfWhen(schedules.watchSchedulesChanges());
      // The rated duration falls back to the repack KIND's interval, and
      // the built-ins are re-seeded on open and can arrive by sync, so a
      // stale kind would keep an old rating alive.
      ref.invalidateSelfWhen(
        ref.watch(serviceKindRepositoryProvider).watchServiceKindsChanges(),
      );
      ref.invalidateSelfWhen(trips.watchTripsChanges());
      ref.invalidateSelfWhen(itinerary.watchItineraryChanges());

      final trip = await ref.watch(tripByIdProvider(tripId).future);
      if (trip == null) return const [];
      // The margin is measured as of the trip's start; a trip with no dates
      // has none yet (issue #5287).
      final start = trip.startDate, end = trip.endDate;
      if (start == null || end == null) return const [];
      final onTrip = await ref.watch(tripGearIdsProvider(tripId).future);
      if (onTrip.isEmpty) return const [];
      final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
      final rebreathers =
          gearOnTrip(
                await equipment.getActiveEquipment(diverId: diverId),
                onTrip,
              )
              .where((e) => e.type == EquipmentType.rebreather && !e.isRental)
              .toList();
      if (rebreathers.isEmpty) return const [];

      final kinds = await ref
          .watch(serviceKindRepositoryProvider)
          .getAllKinds();
      final repackKind = kinds
          .where((k) => k.id == scrubberRepackKindId)
          .firstOrNull;
      final days = await itinerary.getByTripId(trip.id);
      final diveDays = tripDiveDayCount(
        start: start,
        end: end,
        itinerary: days,
      );
      final history = ref.watch(tripHistoryRepositoryProvider);
      final divesPerDay = await history.divesPerDiveDay(
        diverId: diverId,
        before: start,
      );
      final loopFigures = await history.recentRebreatherFigures(
        diverId: diverId,
        before: start,
      );
      final summaries = ref.watch(diveSensorSummaryRepositoryProvider);

      final margins = <ScrubberMargin>[];
      for (final item in rebreathers) {
        final clock = await _repackClock(item, schedules);
        if (clock == null) continue;
        final rated = _ratedMinutes(item, repackKind, clock);
        final itemRecords = await records.getRecordsForEquipment(item.id);
        // Inclusive, by calendar day: a repack logged on the day the trip
        // starts is one as of that start, even when it was saved with the
        // time it was entered.
        final repacks = itemRecords.where(
          (r) =>
              r.serviceKindId == scrubberRepackKindId &&
              _onOrBeforeDay(r.serviceDate, start),
        );
        // Where the repack clock counts from as of the trip start, by the
        // clocks engine's own rule (baseline, else the newest repack): only
        // a baseline and the repacks on or before the start exist then.
        // "As of the start" is by EVENT date, not by when a fact was entered:
        // a repack logged after the trip but dated before it counts, and so
        // does a baseline set after the trip but dated before it (the
        // diver's correction of history wins, as it does on the clock).
        // Deliberate; do not filter by anchorSetAt or created_at here.
        final clockBaseline = clock.anchorDate;
        final baselineAsOfStart =
            clockBaseline != null && _onOrBeforeDay(clockBaseline, start)
            ? clockBaseline
            : null;
        final baseline = clockAnchorFromServices(
          serviceKindId: scrubberRepackKindId,
          baseline: baselineAsOfStart,
          baselineSetAt: clock.anchorSetAt,
          records: repacks,
        );
        final inputs = await ref.watch(
          equipmentExposureInputsProvider(item.id).future,
        );
        // By calendar day: dives are wall clock in UTC, the trip and
        // service dates local midnights.
        final diveStart = asDiveWallClockDate(start);
        // Counting starts where the clocks engine anchors the same clock:
        // the repack baseline, else the purchase date, else when the unit
        // was added, each only when it is on or before the trip start.
        // Only a repack baseline changes the card's wording.
        DateTime? asOfStart(DateTime? d) =>
            d != null && _onOrBeforeDay(d, start) ? d : null;
        final countFrom =
            baseline ??
            asOfStart(item.purchaseDate) ??
            asOfStart(item.createdAt);
        // A repack that states its time of day counts from that time; any
        // other start counts its whole day (issue #5851), as on the clock.
        final repackFrom =
            clockUsageStartFromServices(
              serviceKindId: scrubberRepackKindId,
              baseline: baselineAsOfStart,
              baselineSetAt: clock.anchorSetAt,
              records: repacks,
            ) ??
            (countFrom == null ? null : usageCountsFrom(countFrom));
        final loopDives = [
          for (final s in inputs?.samples ?? const [])
            if ((s.diveMode == DiveMode.ccr || s.diveMode == DiveMode.scr) &&
                s.date.isBefore(diveStart) &&
                (repackFrom == null || !s.date.isBefore(repackFrom)))
              s,
        ];
        final byDive = await summaries.getSummaries([
          for (final s in loopDives) s.diveId,
        ]);
        var consumed = 0.0;
        for (final s in loopDives) {
          // Only a summary current for the dive: one built before an edit
          // describes the dive as it was, so the runtime counts until the
          // rebuild lands.
          final summary = byDive[s.diveId];
          final current =
              summary != null &&
              DiveSensorSummaryService.isCurrent(summary, s.updatedAt);
          consumed +=
              (current ? summary.scrubberConsumedMinutes : null) ??
              s.durationSeconds / 60.0;
        }
        margins.add(
          computeScrubberMargin(
            ScrubberMarginInputs(
              item: item,
              ratedMinutes: rated,
              consumedMinutes: consumed,
              consumedSince: baseline,
              expectedDivesOverride: trip.expectedDives,
              // Day by day: a day the itinerary types otherwise expects no
              // dives, and a day it does not cover is a dive day, so a trip
              // with no itinerary counts the calendar.
              itineraryDiveDays: diveDays,
              divesPerDiveDayHistory: divesPerDay,
              runtimeMinutesOverride: trip.expectedRuntimeMinutes,
              scrubberMinutesHistory: [
                for (final f in loopFigures) ?f.scrubberMinutes,
              ],
              rebreatherRuntimeMinutesHistory: [
                for (final f in loopFigures) ?f.runtimeMinutes,
              ],
            ),
          ),
        );
      }
      return margins;
    });

/// Whether [date] falls on or before the calendar day of [start], a local
/// midnight. Service, purchase and creation dates can carry the time they
/// were entered, which must not push a same-day date past the start.
bool _onOrBeforeDay(DateTime date, DateTime start) => !DateTime(
  date.year,
  date.month,
  date.day,
).isAfter(DateTime(start.year, start.month, start.day));

/// The active scrubber-repack clock on [item], or null when the diver
/// removed or paused it (or the unit predates auto-attached clocks).
Future<ServiceSchedule?> _repackClock(
  EquipmentItem item,
  ServiceScheduleRepository schedules,
) async {
  for (final schedule in await schedules.getSchedulesForEquipment(item.id)) {
    if (schedule.serviceKindId != scrubberRepackKindId) continue;
    // A paused clock is off for the clocks engine; it anchors nothing here.
    if (!schedule.enabled) continue;
    return schedule;
  }
  return null;
}

/// `scrubber_duration_h` times 60, else the active repack [clock]'s hours
/// interval times 60, else null.
double? _ratedMinutes(
  EquipmentItem item,
  ServiceKind? repackKind,
  ServiceSchedule clock,
) {
  final hours = item.attrNum(scrubberDurationHoursKey);
  if (hours != null && hours > 0) return hours * 60;
  if (repackKind == null) return null;
  final interval = clock.intervalFor(ExposureUnit.hours, repackKind);
  return interval != null && interval > 0 ? interval * 60 : null;
}
