import 'dart:math' as math;

import 'package:equatable/equatable.dart';

/// OTU accrued over a run of consecutive diving days, and the REPEX limits
/// it is measured against.
///
/// REPEX (Hamilton, SPUMS J 1997;27(1):43-47, Table 1) allows 850 OTU for a
/// diver not recently exposed and a smaller average for every further day,
/// levelling out at 300 OTU a day. The run's total is held to the table total
/// for its length, and its last day to what that leaves, at most 850 (#5215).
class OtuRun extends Equatable {
  /// OTU accrued over the run, [dayOtu] included.
  final double otu;

  /// Calendar days in the run, 1 to [maxDays].
  final int days;

  /// OTU accrued on the run's last day.
  final double dayOtu;

  /// Whether the run began before its [maxDays] counted days.
  final bool startedEarlier;

  /// OTU of each day of the run, oldest first, when known (empty if not).
  /// Lets the run move on past [maxDays] without its oldest day. Not part of
  /// equality: two runs with the same totals read the same.
  final List<double> perDay;

  const OtuRun({
    required this.otu,
    required this.days,
    required this.dayOtu,
    this.startedEarlier = false,
    this.perDay = const [],
  });

  /// A run of one day, all of it [otu].
  const OtuRun.singleDay(double otu) : this(otu: otu, days: 1, dayOtu: otu);

  /// The longest run REPEX tabulates. A longer run is counted over its last
  /// [maxDays] days, where the limit has levelled out at 300 OTU a day.
  static const int maxDays = 15;

  /// The most OTU for any one day.
  static const double singleDayLimit = 850;

  static const List<double> _totals = [
    850,
    1400,
    1860,
    2100,
    2300,
    2520,
    2660,
    2800,
    2970,
    3100,
    3300,
    3600,
    3900,
    4200,
    4500,
  ];

  /// REPEX total OTU limit for a run of [days] consecutive days.
  static double limitForDays(int days) {
    if (days < 1 || days > maxDays) {
      throw ArgumentError.value(days, 'days', 'must be 1 to $maxDays');
    }
    return _totals[days - 1];
  }

  double get runLimit => limitForDays(days);

  double get runPercent => otu / runLimit * 100;

  /// What the last day allows: the run total less the earlier days, at most
  /// [singleDayLimit].
  double get dayLimit =>
      math.max(0, math.min(singleDayLimit, runLimit - (otu - dayOtu)));

  double get dayPercent => dayLimit > 0 ? dayOtu / dayLimit * 100 : 100;

  /// The run on the day after its last, before any dive that day. A run
  /// already [maxDays] long drops its oldest day, when [perDay] says what it
  /// was.
  OtuRun get nextDay {
    final full = days == maxDays;
    final known = perDay.length == days;
    return OtuRun(
      otu: full && known ? otu - perDay.first : otu,
      days: math.min(days + 1, maxDays),
      dayOtu: 0,
      startedEarlier: startedEarlier || full,
      perDay: known ? [...(full ? perDay.skip(1) : perDay), 0] : const [],
    );
  }

  OtuRun copyWith({
    double? otu,
    int? days,
    double? dayOtu,
    bool? startedEarlier,
    List<double>? perDay,
  }) => OtuRun(
    otu: otu ?? this.otu,
    days: days ?? this.days,
    dayOtu: dayOtu ?? this.dayOtu,
    startedEarlier: startedEarlier ?? this.startedEarlier,
    perDay: perDay ?? this.perDay,
  );

  @override
  List<Object?> get props => [otu, days, dayOtu, startedEarlier];
}
