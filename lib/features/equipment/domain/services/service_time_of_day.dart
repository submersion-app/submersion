/// A service record's optional time of day (issue #5851).
///
/// A service date is a calendar day, stored as a local instant; whatever
/// time of day that instant carries means nothing (builds before #5851 saved
/// the moment a record was entered). The time the service was done is its
/// own field, `ServiceRecord.serviceTimeMinutes`: wall-clock minutes after
/// midnight, the frame dive times are stored in, so it reads the same in
/// every time zone.
library;

import 'package:submersion/features/equipment/domain/entities/exposure_unit.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';

/// [minutes] after midnight as an hour and a minute.
({int hour, int minute}) serviceTimeOf(int minutes) =>
    (hour: minutes ~/ 60, minute: minutes % 60);

/// [time] as minutes after midnight, the way it is stored.
int serviceTimeMinutesOf(({int hour, int minute}) time) =>
    time.hour * 60 + time.minute;

/// [date]'s calendar day as a service date: local midnight.
DateTime serviceDay(DateTime date) {
  final local = date.toLocal();
  return DateTime(local.year, local.month, local.day);
}

/// A service date read from an import, as a calendar day. DivingLog builds
/// its dates as UTC midnight, which keeps its UTC day in every zone; any
/// other value keeps its local day.
DateTime importedServiceDate(DateTime raw) {
  final utcMidnight =
      raw.isUtc &&
      raw.hour == 0 &&
      raw.minute == 0 &&
      raw.second == 0 &&
      raw.millisecond == 0 &&
      raw.microsecond == 0;
  return utcMidnight ? DateTime(raw.year, raw.month, raw.day) : serviceDay(raw);
}

/// Where a clock that starts on [day] counts dives from, in the frame dive
/// times are stored in (wall clock flagged UTC), so the boundary does not
/// move with the device's time zone.
///
/// With [timeMinutes], the dives that start at or after that time of day
/// count. Without it, every dive on the day counts: nobody knows which of
/// that day's dives came after the service, and for a scrubber or a
/// regulator counting too much is the safe side.
DateTime usageCountsFrom(DateTime day, {int? timeMinutes}) {
  final local = day.toLocal();
  final start = DateTime.utc(local.year, local.month, local.day);
  return timeMinutes == null
      ? start
      : start.add(Duration(minutes: timeMinutes));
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
