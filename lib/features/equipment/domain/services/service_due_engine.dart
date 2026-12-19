import 'package:submersion/features/equipment/domain/entities/exposure_unit.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/domain/entities/service_record.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/equipment/domain/services/exposure_classifier.dart';
import 'package:submersion/features/equipment/domain/services/service_time_of_day.dart';

/// Whether a [serviceKindId] clock's [baseline] date is what it counts from,
/// given its service records.
///
/// A baseline date the diver set outranks the records: a service already
/// logged when the diver set it must not silently undo it. A record logged
/// after [baselineSetAt] and dated on or after the baseline takes the clock
/// over. A backdated record (older than the baseline) never does, so
/// backfilling history cannot move a clock backwards.
///
/// A null [baselineSetAt] marks a baseline set before v213 or a legacy
/// clock, and keeps the rule those were written under: any record of the
/// kind outranks the baseline. Deriving this from the rows, rather than
/// clearing the baseline when a service is logged, is what keeps it right
/// for a service that arrives by sync from a build that knows nothing of
/// baselines, and on a device that never ran the v213 rung.
bool baselineInEffect({
  required String serviceKindId,
  required DateTime? baseline,
  required DateTime? baselineSetAt,
  required Iterable<ServiceRecord> records,
}) {
  if (baseline == null) return false;
  for (final r in records) {
    if (r.serviceKindId != serviceKindId) continue;
    if (baselineSetAt == null) return false;
    if (r.createdAt.isAfter(baselineSetAt) &&
        !r.serviceDate.isBefore(baseline)) {
      return false;
    }
  }
  return true;
}

/// The date a [serviceKindId] clock counts from, as far as its baseline and
/// its service records say: the baseline while [baselineInEffect], else the
/// newest record of the kind; null when neither applies (the caller falls
/// back to the purchase and creation dates). Always a calendar day (local
/// midnight): any time of day inside a stored date states nothing (issue
/// #5851; older builds saved the moment of entry), so a days clock comes due
/// at the start of its day, not at the hour the record was typed in.
DateTime? clockAnchorFromServices({
  required String serviceKindId,
  required DateTime? baseline,
  required DateTime? baselineSetAt,
  required Iterable<ServiceRecord> records,
}) {
  if (baselineInEffect(
    serviceKindId: serviceKindId,
    baseline: baseline,
    baselineSetAt: baselineSetAt,
    records: records,
  )) {
    return serviceDay(baseline!);
  }
  final newest = newestServiceRecord(serviceKindId, records);
  return newest == null ? null : serviceDay(newest.serviceDate);
}

/// The newest record of [serviceKindId]: the latest service date, and on
/// one day the latest stated time of day (a record with no time counts as
/// the start of its day); a tie keeps the first, as before #5851.
ServiceRecord? newestServiceRecord(
  String serviceKindId,
  Iterable<ServiceRecord> records,
) {
  ServiceRecord? newest;
  for (final r in records) {
    if (r.serviceKindId != serviceKindId) continue;
    if (newest == null || _isLater(r, newest)) newest = r;
  }
  return newest;
}

bool _isLater(ServiceRecord a, ServiceRecord b) {
  final ad = a.serviceDate, bd = b.serviceDate;
  final sameDay =
      ad.year == bd.year && ad.month == bd.month && ad.day == bd.day;
  if (!sameDay) return ad.isAfter(bd);
  final at = a.serviceTimeMinutes ?? -1, bt = b.serviceTimeMinutes ?? -1;
  if (at != bt) return at > bt;
  return ad.isAfter(bd);
}

/// Where a [serviceKindId] clock starts counting usage, in dive wall-clock
/// time, as far as its baseline and service records say (issue #5851); null
/// when neither applies. A baseline is a date, so it counts its whole day;
/// only a service record can state a time of day.
DateTime? clockUsageStartFromServices({
  required String serviceKindId,
  required DateTime? baseline,
  required DateTime? baselineSetAt,
  required Iterable<ServiceRecord> records,
}) {
  if (baselineInEffect(
    serviceKindId: serviceKindId,
    baseline: baseline,
    baselineSetAt: baselineSetAt,
    records: records,
  )) {
    return usageCountsFrom(baseline!);
  }
  final newest = newestServiceRecord(serviceKindId, records);
  return newest == null
      ? null
      : usageCountsFrom(
          newest.serviceDate,
          timeMinutes: newest.serviceTimeMinutes,
        );
}

/// Evaluates an equipment item's service clocks. Pure: no database, no
/// DateTime.now() -- callers supply `now` so results are testable and
/// consistent across a single UI frame.
class ServiceDueEngine {
  const ServiceDueEngine();

  List<ServiceClockStatus> evaluate({
    required List<ServiceSchedule> schedules,
    required Map<String, ServiceKind> kindsById,
    required List<ServiceRecord> records,
    required List<EquipmentExposureSample> usage,
    ExposureClassifier classifier = const ExposureClassifier(),
    DateTime? purchaseDate,
    required DateTime equipmentCreatedAt,
    required int dueSoonWindowDays,
    required DateTime now,
  }) {
    final statuses = <ServiceClockStatus>[];

    for (final schedule in schedules) {
      if (!schedule.enabled) continue;
      final kind = kindsById[schedule.serviceKindId];
      if (kind == null) continue;

      final intervals = <ExposureUnit, double>{
        for (final unit in ExposureUnit.values)
          if (schedule.intervalFor(unit, kind) case final v? when v > 0)
            unit: v,
      };
      if (intervals.isEmpty) continue; // no triggers configured

      final (:anchor, :countFrom) = _anchorFor(
        schedule: schedule,
        records: records,
        purchaseDate: purchaseDate,
        equipmentCreatedAt: equipmentCreatedAt,
      );

      final intervalDays = intervals[ExposureUnit.days];
      final dueDate = intervalDays != null
          ? _plusDays(anchor, intervalDays.round())
          : null;

      // Dives are wall clock flagged UTC; countFrom is in that frame
      // (issue #5851).
      final usageSince = usage
          .where((u) => !u.date.isBefore(countFrom))
          .toList();
      final usageByUnit = <ExposureUnit, ClockUsage>{
        for (final entry in intervals.entries)
          if (entry.key != ExposureUnit.days)
            entry.key: ClockUsage(
              interval: entry.value,
              since: usageSince.fold<double>(
                0,
                (sum, u) => sum + classifier.contribution(u, entry.key),
              ),
            ),
      };

      statuses.add(
        ServiceClockStatus(
          schedule: schedule,
          kind: kind,
          anchor: anchor,
          dueDate: dueDate,
          usageFrom: countFrom,
          usageByUnit: usageByUnit,
          severity: _severity(
            dueDate: dueDate,
            usageByUnit: usageByUnit,
            dueSoonWindowDays: dueSoonWindowDays,
            now: now,
          ),
          now: now,
        ),
      );
    }

    statuses.sort((a, b) {
      if (a.severity != b.severity) {
        return b.severity.index.compareTo(a.severity.index);
      }
      final ad = a.dueDate, bd = b.dueDate;
      if (ad == null && bd == null) return 0;
      if (ad == null) return 1;
      if (bd == null) return -1;
      return ad.compareTo(bd);
    });
    return statuses;
  }

  /// Where the clock starts: [clockAnchorFromServices], else the purchase
  /// date, else when the item was added. [countFrom] is where its usage
  /// starts, per [clockUsageStartFromServices]: only a service record can
  /// state a time of day, so the item's own dates count their whole day.
  ({DateTime anchor, DateTime countFrom}) _anchorFor({
    required ServiceSchedule schedule,
    required List<ServiceRecord> records,
    required DateTime? purchaseDate,
    required DateTime equipmentCreatedAt,
  }) {
    final fromServices = clockAnchorFromServices(
      serviceKindId: schedule.serviceKindId,
      baseline: schedule.anchorDate,
      baselineSetAt: schedule.anchorSetAt,
      records: records,
    );
    if (fromServices != null) {
      return (
        anchor: fromServices,
        countFrom: clockUsageStartFromServices(
          serviceKindId: schedule.serviceKindId,
          baseline: schedule.anchorDate,
          baselineSetAt: schedule.anchorSetAt,
          records: records,
        )!,
      );
    }
    final anchor = purchaseDate ?? equipmentCreatedAt;
    return (anchor: anchor, countFrom: usageCountsFrom(anchor));
  }

  /// [from] plus [days] calendar days at the same wall-clock time. A fixed
  /// `Duration(days: n)` is n x 24 hours, which a DST change moves off a
  /// local midnight anchor onto the day before (issue #5851).
  static DateTime _plusDays(DateTime from, int days) => from.isUtc
      ? from.add(Duration(days: days))
      : DateTime(
          from.year,
          from.month,
          from.day + days,
          from.hour,
          from.minute,
          from.second,
          from.millisecond,
          from.microsecond,
        );

  ServiceClockSeverity _severity({
    required DateTime? dueDate,
    required Map<ExposureUnit, ClockUsage> usageByUnit,
    required int dueSoonWindowDays,
    required DateTime now,
  }) {
    // Date trigger becomes overdue strictly after the due date, matching the
    // legacy single-clock EquipmentItem.isServiceDue (now.isAfter(dueDate)).
    // At exactly the due instant the clock reads dueSoon, not overdue.
    if (dueDate != null && now.isAfter(dueDate)) {
      return ServiceClockSeverity.overdue;
    }
    for (final u in usageByUnit.values) {
      if (u.remaining <= 0) return ServiceClockSeverity.overdue;
    }
    if (dueDate != null &&
        dueDate.difference(now).inDays <= dueSoonWindowDays) {
      return ServiceClockSeverity.dueSoon;
    }
    for (final entry in usageByUnit.entries) {
      final u = entry.value;
      // Counts round the 10 percent band up (the v122 dives rule); hours
      // and other fractional units compare directly.
      final band = entry.key.isFractional
          ? u.interval * 0.1
          : (u.interval * 0.1).ceilToDouble();
      if (u.remaining <= band) return ServiceClockSeverity.dueSoon;
    }
    return ServiceClockSeverity.ok;
  }
}
