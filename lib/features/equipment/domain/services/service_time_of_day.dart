/// A service record's optional time of day (issue #5851).
///
/// A service date is stored as a local instant. It carries a time of day
/// the diver stated only when that time is a whole minute after midnight:
/// the service dialog sets the time to the minute, while builds before
/// #5851 saved a new record with `DateTime.now()`, whose seconds and
/// milliseconds mark the moment the record was entered, which may be hours
/// after the service. Such a time, and local midnight, read as a date only.
///
/// A stated time of 00:00 cannot be told from a date only, and needs not
/// be: both count usage from the start of the day.
library;

import 'package:submersion/features/equipment/domain/entities/exposure_unit.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';

/// Whether [serviceDate] carries a time of day the diver stated.
bool hasStatedServiceTime(DateTime serviceDate) {
  final local = serviceDate.toLocal();
  final midnight = local.hour == 0 && local.minute == 0;
  final wholeMinute =
      local.second == 0 && local.millisecond == 0 && local.microsecond == 0;
  return wholeMinute && !midnight;
}

/// [serviceDate]'s stated time of day, or null for a date only.
({int hour, int minute})? statedServiceTime(DateTime serviceDate) {
  if (!hasStatedServiceTime(serviceDate)) return null;
  final local = serviceDate.toLocal();
  return (hour: local.hour, minute: local.minute);
}

/// The service date to store for [date]'s calendar day: at [hour]:[minute]
/// when both are given, else as a date only (local midnight).
DateTime serviceDateWithTime(DateTime date, {int? hour, int? minute}) {
  final local = date.toLocal();
  if (hour == null || minute == null) {
    return DateTime(local.year, local.month, local.day);
  }
  return DateTime(local.year, local.month, local.day, hour, minute);
}

/// A service date read from an import (issue #5851). Imports carry no
/// stated time of day: DivingLog builds its dates as UTC midnight, and
/// MacDive and other apps' UDDF give UTC instants, so a UTC-flagged value
/// is a date only. UTC midnight keeps its UTC calendar day, any other
/// instant its local one. A local value, as a Submersion backup writes it,
/// is kept with its time.
DateTime importedServiceDate(DateTime raw) {
  if (!raw.isUtc) return raw;
  final utcMidnight =
      raw.hour == 0 &&
      raw.minute == 0 &&
      raw.second == 0 &&
      raw.millisecond == 0 &&
      raw.microsecond == 0;
  return utcMidnight
      ? DateTime(raw.year, raw.month, raw.day)
      : serviceDateWithTime(raw);
}

/// Where a clock anchored at [anchor] starts counting dives, in the frame
/// dive times are stored in (wall clock flagged UTC), so the boundary does
/// not move with the device's time zone.
///
/// A stated time counts the dives that start at or after it. A date only
/// (or any anchor when [dateOnly]) counts every dive on its day: without a
/// time nobody knows which of that day's dives came after the service, and
/// for a scrubber or a regulator counting too much is the safe side.
DateTime usageCountsFrom(DateTime anchor, {bool dateOnly = false}) {
  final local = anchor.toLocal();
  if (!dateOnly && hasStatedServiceTime(local)) {
    return DateTime.utc(
      local.year,
      local.month,
      local.day,
      local.hour,
      local.minute,
    );
  }
  return DateTime.utc(local.year, local.month, local.day);
}

/// Whether a [kind] clock counts usage (dives, hours or another exposure
/// unit), through the item's own [schedule] when it has one, else the
/// kind's defaults. Only such a clock splits the service day's dives, so
/// only it asks for a time of day; a clock that counts days alone does not.
bool clockCountsUsage(ServiceKind kind, {ServiceSchedule? schedule}) {
  for (final unit in ExposureUnit.values) {
    if (unit == ExposureUnit.days) continue;
    final interval = schedule != null
        ? schedule.intervalFor(unit, kind)
        : _kindDefault(kind, unit);
    if (interval != null && interval > 0) return true;
  }
  return false;
}

double? _kindDefault(ServiceKind kind, ExposureUnit unit) => switch (unit) {
  ExposureUnit.days => kind.defaultIntervalDays?.toDouble(),
  ExposureUnit.dives => kind.defaultIntervalDives?.toDouble(),
  ExposureUnit.hours => kind.defaultIntervalHours,
  _ => kind.exposureIntervals[unit],
};
