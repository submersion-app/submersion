import 'package:equatable/equatable.dart';

/// A run of diving days judged against DMAC 35 Rev. 1, Table 2.
///
/// A counted diving day is a calendar day with a dive that is not
/// open-circuit air. Two consecutive uncounted days end the run; a single
/// rest day neither ends it nor counts. The run's highest daily ESOT sets how
/// many diving days it allows (7, 5 or 1), and each day's place in the run
/// sets that day's cap (660, then 500, then 450).
///
/// Days are `DateTime.utc` calendar days, as `divingDayRun` marks them.
class EsotRun extends Equatable {
  /// Counted diving days in the run, oldest first.
  final List<DateTime> countedDays;

  /// The highest dose reached at the end of a dive on any counted day.
  final double highestDose;

  /// Whether a rebreather dive is in the run.
  final bool includesRebreather;

  /// The day the run is read for, when it is not its last counted day.
  final DateTime? asOfDay;

  const EsotRun({
    required this.countedDays,
    required this.highestDose,
    this.includesRebreather = false,
    this.asOfDay,
  });

  /// No counted days.
  static const EsotRun empty = EsotRun(countedDays: [], highestDose: 0);

  /// The longest run Table 2 covers.
  static const int tableDays = 7;

  /// Counted diving days in the run.
  int get days => countedDays.length;

  /// Diving days the run's highest daily dose allows.
  int get allowedDays => allowedDaysFor(highestDose);

  /// The place in the run of [asOfDay]: its own place when it is already
  /// counted, the next place when it is not, and the last counted day's place
  /// when the run is not read for a day.
  int get dayNumber {
    if (countedDays.isEmpty) return 1;
    final asOf = asOfDay;
    if (asOf == null || asOf == countedDays.last) return days;
    return days + 1;
  }

  /// The most ESOT for the day at [dayNumber].
  double get dayCap => capForDay(dayNumber);

  /// Whether [dayNumber] is past the longest run Table 2 covers.
  bool get beyondTable => dayNumber > tableDays;

  /// Whether the run has more counted days than its highest dose allows.
  bool get overAllowed => days > allowedDays;

  /// The run after a dive on [day] that ended with [endDose] carried.
  /// [counted] is false for an open-circuit air dive, which leaves the day a
  /// rest day unless another dive already counts it.
  EsotRun withDive({
    required DateTime day,
    required bool counted,
    required double endDose,
    bool rebreather = false,
  }) {
    final date = _dateOf(day);
    final open = asOf(date);
    final last = open.countedDays.isEmpty ? null : open.countedDays.last;
    // A day already in the run (or, from dives logged out of order, one
    // before its last) takes the dive's dose, air or not: the daily dose is
    // the highest any dive marking a counted day reaches.
    if (last != null && !date.isAfter(last)) {
      return EsotRun(
        countedDays: open.countedDays,
        highestDose: endDose > open.highestDose ? endDose : open.highestDose,
        includesRebreather: open.includesRebreather || rebreather,
        asOfDay: last,
      );
    }
    if (!counted) return open;
    return EsotRun(
      countedDays: List.unmodifiable([...open.countedDays, date]),
      highestDose: endDose > open.highestDose ? endDose : open.highestDose,
      includesRebreather: open.includesRebreather || rebreather,
      asOfDay: date,
    );
  }

  /// The run read for [day]: empty when two whole rest days lie between its
  /// last counted day and [day], otherwise this run with [day] as its
  /// reading day.
  EsotRun asOf(DateTime day) {
    final date = _dateOf(day);
    if (countedDays.isEmpty) {
      return EsotRun(countedDays: const [], highestDose: 0, asOfDay: date);
    }
    if (date.difference(countedDays.last).inDays > 2) {
      return EsotRun(countedDays: const [], highestDose: 0, asOfDay: date);
    }
    return EsotRun(
      countedDays: countedDays,
      highestDose: highestDose,
      includesRebreather: includesRebreather,
      asOfDay: date,
    );
  }

  /// The cap for the day at [dayNumber] in a run: 660 on day 1, 500 on days
  /// 2 to 5, 450 from day 6 on (the lowest Table 2 goes).
  static double capForDay(int dayNumber) {
    if (dayNumber <= 1) return 660;
    if (dayNumber <= 5) return 500;
    return 450;
  }

  /// Diving days allowed by a highest daily dose: 7 up to 450, 5 up to 500,
  /// 1 up to 660, and none over 660.
  static int allowedDaysFor(double highestDose) {
    if (highestDose <= 450) return 7;
    if (highestDose <= 500) return 5;
    if (highestDose <= 660) return 1;
    return 0;
  }

  /// This run with the given fields replaced. [clearAsOfDay] sets the
  /// reading day to null, which a null argument cannot.
  EsotRun copyWith({
    List<DateTime>? countedDays,
    double? highestDose,
    bool? includesRebreather,
    DateTime? asOfDay,
    bool clearAsOfDay = false,
  }) {
    return EsotRun(
      countedDays: countedDays ?? this.countedDays,
      highestDose: highestDose ?? this.highestDose,
      includesRebreather: includesRebreather ?? this.includesRebreather,
      asOfDay: clearAsOfDay ? null : (asOfDay ?? this.asOfDay),
    );
  }

  static DateTime _dateOf(DateTime day) =>
      DateTime.utc(day.year, day.month, day.day);

  @override
  List<Object?> get props => [
    countedDays,
    highestDose,
    includesRebreather,
    asOfDay,
  ];
}
