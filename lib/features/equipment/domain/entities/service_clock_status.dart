import 'package:equatable/equatable.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/exposure_unit.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';

enum ServiceClockSeverity { ok, dueSoon, overdue }

/// One dive's contribution to usage-based clocks: what the item was exposed
/// to, in storage units. Everything beyond date and duration is optional so
/// a dive logged without a profile or water type still counts a dive and
/// its hours.
class EquipmentExposureSample extends Equatable {
  /// The dive this sample came from (condition phase 3b). Empty only for
  /// hand-built samples in older tests; the query always fills it.
  final String diveId;
  final DateTime date;
  final int durationSeconds;
  final DiveMode diveMode;

  /// Metres, from the profile when available, else the dive header.
  final double? maxDepth;

  /// Celsius, the profile minimum when available, else the dive header.
  final double? minTemperature;
  final WaterType? waterType;

  /// The highest O2 fraction (0 to 1) this item was in contact with on the
  /// dive, or null when the link path carries no gas (a mask, a fin).
  final double? contactO2Fraction;

  /// The dive's source stamp (`diveSourceStampSql`): its `updated_at` plus
  /// those of its profile and tank-pressure series, which sync without
  /// re-stamping the dive. A version token, not a time. The condition input
  /// fingerprint changes whenever any sample's dive or series changed, and
  /// a sensor summary is current only when it was built from this stamp.
  final int updatedAt;

  const EquipmentExposureSample({
    this.diveId = '',
    required this.date,
    required this.durationSeconds,
    this.diveMode = DiveMode.oc,
    this.maxDepth,
    this.minTemperature,
    this.waterType,
    this.contactO2Fraction,
    this.updatedAt = 0,
  });

  double get durationHours => durationSeconds / 3600.0;

  @override
  List<Object?> get props => [
    diveId,
    date,
    durationSeconds,
    diveMode,
    maxDepth,
    minTemperature,
    waterType,
    contactO2Fraction,
    updatedAt,
  ];
}

/// The v122 name. Every field beyond date and duration is optional, so
/// existing call sites and tests keep compiling.
typedef DiveUsageSample = EquipmentExposureSample;

/// One unit's progress on a clock: the configured interval and the amount
/// accrued since the anchor, both in that unit.
class ClockUsage extends Equatable {
  final double interval;
  final double since;

  const ClockUsage({required this.interval, required this.since});

  double get remaining => interval - since;

  @override
  List<Object?> get props => [interval, since];
}

/// The evaluated state of one service clock at a point in time.
class ServiceClockStatus extends Equatable {
  final ServiceSchedule schedule;
  final ServiceKind kind;
  final DateTime anchor;
  final DateTime? dueDate;

  /// Where the clock's usage counts from, in dive wall-clock time (issue
  /// #5851): the newest service's stated time of day, else the start of its
  /// day. Null only for a hand-built status, which reads as [anchor].
  final DateTime? usageFrom;

  /// Progress per configured usage unit. Units with no interval are absent.
  final Map<ExposureUnit, ClockUsage> usageByUnit;
  final ServiceClockSeverity severity;
  final DateTime now;

  /// [divesSinceAnchor], [divesRemaining], [hoursSinceAnchor] and
  /// [hoursRemaining] are the v122 spelling; they fold into [usageByUnit].
  /// Pass either form, not both for the same unit.
  ServiceClockStatus({
    required this.schedule,
    required this.kind,
    required this.anchor,
    this.dueDate,
    this.usageFrom,
    int? divesSinceAnchor,
    int? divesRemaining,
    double? hoursSinceAnchor,
    double? hoursRemaining,
    Map<ExposureUnit, ClockUsage> usageByUnit = const {},
    required this.severity,
    required this.now,
  }) : usageByUnit = _fold(
         usageByUnit,
         divesSinceAnchor: divesSinceAnchor,
         divesRemaining: divesRemaining,
         hoursSinceAnchor: hoursSinceAnchor,
         hoursRemaining: hoursRemaining,
       );

  static Map<ExposureUnit, ClockUsage> _fold(
    Map<ExposureUnit, ClockUsage> given, {
    int? divesSinceAnchor,
    int? divesRemaining,
    double? hoursSinceAnchor,
    double? hoursRemaining,
  }) {
    final out = Map<ExposureUnit, ClockUsage>.from(given);
    if (divesSinceAnchor != null && divesRemaining != null) {
      out.putIfAbsent(
        ExposureUnit.dives,
        () => ClockUsage(
          interval: (divesSinceAnchor + divesRemaining).toDouble(),
          since: divesSinceAnchor.toDouble(),
        ),
      );
    }
    if (hoursSinceAnchor != null && hoursRemaining != null) {
      out.putIfAbsent(
        ExposureUnit.hours,
        () => ClockUsage(
          interval: hoursSinceAnchor + hoursRemaining,
          since: hoursSinceAnchor,
        ),
      );
    }
    return Map.unmodifiable(out);
  }

  int? get divesSinceAnchor => usageByUnit[ExposureUnit.dives]?.since.round();
  int? get divesRemaining => usageByUnit[ExposureUnit.dives]?.remaining.round();
  double? get hoursSinceAnchor => usageByUnit[ExposureUnit.hours]?.since;
  double? get hoursRemaining => usageByUnit[ExposureUnit.hours]?.remaining;

  /// Days until the date trigger fires; negative when past, null when the
  /// clock has no date trigger.
  int? get daysUntilDue => dueDate?.difference(now).inDays;

  /// What a usage reminder is armed against: [usageFrom], else [anchor].
  /// Two services on one day share the calendar-day [anchor], but a later
  /// stated time starts a new count, which needs a reminder of its own.
  DateTime get usagePeriodStart => usageFrom ?? anchor;

  @override
  List<Object?> get props => [
    schedule,
    kind,
    anchor,
    dueDate,
    usageFrom,
    usageByUnit,
    severity,
    now,
  ];
}

/// The earliest date trigger across [statuses], epoch ms, or null when no
/// clock has one (issue #1713). The engine sorts by severity first, so the
/// worst clock can be a dive or hour clock with no date while a dated one
/// falls due sooner; "due within N days" must see that one.
int? soonestDueDateMs(Iterable<ServiceClockStatus> statuses) {
  int? soonest;
  for (final s in statuses) {
    final ms = s.dueDate?.millisecondsSinceEpoch;
    if (ms != null && (soonest == null || ms < soonest)) soonest = ms;
  }
  return soonest;
}
