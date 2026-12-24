import 'package:clock/clock.dart';
import 'package:equatable/equatable.dart';

/// Conservatism preset for the flying-after-diving countdown.
enum NoFlyPreset {
  standard,
  strict;

  String get dbValue => name;

  static NoFlyPreset fromDbValue(String? value) {
    for (final preset in NoFlyPreset.values) {
      if (preset.name == value) return preset;
    }
    return NoFlyPreset.standard;
  }
}

/// DAN/UHMS guideline category for the trailing dive window.
enum NoFlyCategory { single, repetitive, deco }

/// Minimal dive facts the classifier needs.
class NoFlyDiveInput {
  final DateTime endTime;
  final bool hadDecoObligation;

  /// Where the dive took place, which says what zone its stored times are in.
  /// Both null when unknown.
  final double? latitude;
  final double? longitude;

  /// The entry time, as stored, of a draft whose diver has not surfaced yet
  /// (issue #637). Null for a dive that is over.
  final DateTime? inWaterSince;

  /// [endTime] by the clock of the dive site alone, once the stored times
  /// have been read as instants. Null before.
  final DateTime? siteEndTime;

  const NoFlyDiveInput({
    required this.endTime,
    required this.hadDecoObligation,
    this.latitude,
    this.longitude,
    this.inWaterSince,
    this.siteEndTime,
  });
}

/// An active flying restriction.
class NoFlyStatus extends Equatable {
  /// End of the restriction, in the frame of the dive end times it was
  /// evaluated from: a true UTC instant from `noFlyStatusProvider`, which
  /// converts the stored wall-clock values first.
  final DateTime until;
  final NoFlyCategory category;

  /// The guideline interval that produced [until] (preset-scaled).
  final Duration interval;

  const NoFlyStatus({
    required this.until,
    required this.category,
    required this.interval,
  });

  Duration remaining(DateTime now) =>
      until.isAfter(now) ? until.difference(now) : Duration.zero;

  /// Whether the restriction is still in effect at [now]. A [NoFlyStatus] is a
  /// snapshot: once computed it can be cached past its deadline (e.g. on the
  /// dashboard), so consumers must re-check against the clock rather than
  /// treating a non-null status as active.
  bool isActiveAt(DateTime now) => until.isAfter(now);

  @override
  List<Object?> get props => [until, category, interval];
}

/// State of the forward-looking dive window before a booked flight.
enum FlightWindowState {
  /// Diving may continue; the diver must surface by
  /// [FlightWindowStatus.deadline].
  open,

  /// The deadline has passed: no more diving before this flight.
  closed,

  /// The diver's existing no-fly restriction already extends past the
  /// flight departure. Takes precedence over open/closed.
  conflict,
}

/// Forward-looking dive window for a trip's return flight: the latest safe
/// surfacing time is the departure minus the guideline interval for the
/// (preset, category) pair. Same fixed-interval doctrine as [NoFlyStatus].
///
/// Its times are true UTC instants: `tripFlightWindowProvider` converts the
/// stored wall-clock value first.
class FlightWindowStatus {
  final FlightWindowState state;

  /// Flight departure.
  final DateTime flightAt;

  /// Latest safe surfacing time before [flightAt].
  final DateTime deadline;

  final NoFlyCategory category;
  final Duration interval;

  const FlightWindowStatus({
    required this.state,
    required this.flightAt,
    required this.deadline,
    required this.category,
    required this.interval,
  });

  /// Time left before [deadline]. [now] must be a true UTC instant too.
  Duration remaining(DateTime now) =>
      deadline.isAfter(now) ? deadline.difference(now) : Duration.zero;
}

/// Classifies the trailing dive window per DAN/UHMS flying-after-diving
/// guidance and computes the countdown anchor. The fixed guideline intervals
/// are authoritative here by design -- no agency endorses computed
/// (tissue-model) no-fly times, so the Buhlmann engine is never consulted.
class NoFlyService {
  /// How far back to look for dives that still influence the restriction.
  /// 48 h covers the longest (strict deco) interval.
  static const Duration lookback = Duration(hours: 48);

  /// How far ahead of now a dive end may be and still count: the most two
  /// zones' clocks differ (UTC-12 and UTC+14). A dive computer that runs fast
  /// or is still on home time dates a finished dive later than now, and
  /// leaving it out would show no restriction at all. It counts from the end
  /// it recorded, so the deadline errs on the late side and stays put.
  static const Duration clockTolerance = Duration(hours: 26);

  const NoFlyService();

  /// Whether a dive that ended at [endTime] still counts at [now].
  static bool isRecent(DateTime endTime, {required DateTime now}) =>
      endTime.isAfter(now.subtract(lookback)) &&
      !endTime.isAfter(now.add(clockTolerance));

  /// Returns the active restriction, or null when there is none (no recent
  /// dives, or the interval has already elapsed).
  NoFlyStatus? evaluate({
    required List<NoFlyDiveInput> dives,
    required NoFlyPreset preset,
    required DateTime now,
  }) {
    final recent = dives.where((d) => isRecent(d.endTime, now: now)).toList();
    if (recent.isEmpty) return null;

    final category = recent.any((d) => d.hadDecoObligation)
        ? NoFlyCategory.deco
        : recent.length > 1
        ? NoFlyCategory.repetitive
        : NoFlyCategory.single;

    final lastEnd = recent
        .map((d) => d.endTime)
        .reduce((a, b) => a.isAfter(b) ? a : b);

    final interval = intervalFor(preset, category);

    final until = lastEnd.add(interval);
    if (!until.isAfter(now)) return null;
    return NoFlyStatus(until: until, category: category, interval: interval);
  }

  /// Guideline pre-flight surface interval for a (preset, category) pair.
  /// Single source of truth shared by [evaluate] and [flightWindow].
  static Duration intervalFor(NoFlyPreset preset, NoFlyCategory category) {
    return switch ((preset, category)) {
      (NoFlyPreset.standard, NoFlyCategory.single) => const Duration(hours: 12),
      (NoFlyPreset.standard, NoFlyCategory.repetitive) => const Duration(
        hours: 18,
      ),
      (NoFlyPreset.standard, NoFlyCategory.deco) => const Duration(hours: 24),
      (NoFlyPreset.strict, NoFlyCategory.single) => const Duration(hours: 18),
      (NoFlyPreset.strict, NoFlyCategory.repetitive) => const Duration(
        hours: 24,
      ),
      (NoFlyPreset.strict, NoFlyCategory.deco) => const Duration(hours: 48),
    };
  }

  /// The current moment in the app's wall-clock-as-UTC dive-time frame.
  /// Dive entry/exit times are stored as `DateTime.utc(local components)`,
  /// so comparisons against them must use the same construction -- NOT
  /// `DateTime.now().toUtc()`, which is the true instant and differs by the
  /// device's UTC offset. Read through [clock] so a test can fix it.
  static DateTime wallClockNowUtc() {
    final now = clock.now();
    return DateTime.utc(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute,
      now.second,
    );
  }

  /// Computes the dive window before [flightAt], or null when the flight
  /// has already departed. [prospectiveCategory] is the caller's
  /// forward-looking classification (at least repetitive on a trip);
  /// [currentNoFlyUntil] is the backward-looking restriction end used to
  /// detect a conflict. Every time passed in must be a true instant: the
  /// interval is elapsed time, which clock digits misstate across a DST
  /// change.
  FlightWindowStatus? flightWindow({
    required DateTime flightAt,
    required NoFlyPreset preset,
    required NoFlyCategory prospectiveCategory,
    DateTime? currentNoFlyUntil,
    required DateTime now,
  }) {
    if (!flightAt.isAfter(now)) return null;
    final interval = intervalFor(preset, prospectiveCategory);
    final deadline = flightAt.subtract(interval);
    final FlightWindowState state;
    if (currentNoFlyUntil != null && currentNoFlyUntil.isAfter(flightAt)) {
      state = FlightWindowState.conflict;
    } else if (now.isBefore(deadline)) {
      state = FlightWindowState.open;
    } else {
      state = FlightWindowState.closed;
    }
    return FlightWindowStatus(
      state: state,
      flightAt: flightAt,
      deadline: deadline,
      category: prospectiveCategory,
      interval: interval,
    );
  }
}
