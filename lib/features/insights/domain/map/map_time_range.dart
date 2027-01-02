import 'package:equatable/equatable.dart';

import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';

/// A stretch of time on the Insights map's time slider (issue #6431), as
/// calendar days, both inclusive. Only the year, month and day are read.
class MapTimeRange extends Equatable {
  const MapTimeRange(this.start, this.end);

  final DateTime start;
  final DateTime end;

  @override
  List<Object?> get props => [start, end];
}

/// [filter] with its own dates cut to [range]: the later start and the
/// earlier end, so a range never widens a filter. With no range it is
/// [filter] itself, so a layer's "with no filter" rule still sees none.
///
/// A range wholly outside the filter's dates gives a start after the end,
/// which no dive passes.
DiveFilterState narrowFilter(DiveFilterState filter, MapTimeRange? range) {
  if (range == null) return filter;
  final start = filter.startDate;
  final end = filter.endDate;
  bool after(DateTime a, DateTime b) =>
      wallClockUtcDayStart(a).isAfter(wallClockUtcDayStart(b));
  return filter.copyWith(
    startDate: start != null && after(start, range.start) ? start : range.start,
    endDate: end != null && after(range.end, end) ? end : range.end,
  );
}

/// How many dives one calendar day has.
class MapDiveDay extends Equatable {
  const MapDiveDay(this.day, this.dives);

  /// UTC midnight of the dives' own wall clock day.
  final DateTime day;
  final int dives;

  @override
  List<Object?> get props => [day, dives];
}

/// What one step of the time slider spans.
enum MapTimeStepSize { day, month, quarter, year }

/// The most steps a track is cut into while a coarser step would do: past
/// this a step is too narrow to aim a handle at.
const int kMapTimeMaxSteps = 150;

/// The time slider's track: from the first dive in view to the last, cut
/// into steps of one size, each with its dives.
///
/// Steps run without a gap, so a year with no dives takes a year's room.
class MapTimeTrack extends Equatable {
  const MapTimeTrack._(this.stepSize, this.stepStarts, this.stepDives);

  /// The track for [days], earliest first.
  factory MapTimeTrack.of(List<MapDiveDay> days) {
    if (days.isEmpty) {
      return const MapTimeTrack._(MapTimeStepSize.day, [], []);
    }
    final first = days.first.day;
    final last = days.last.day;
    final size = MapTimeStepSize.values.firstWhere(
      (s) => _indexOf(last, first, s) < kMapTimeMaxSteps,
      orElse: () => MapTimeStepSize.year,
    );
    final count = _indexOf(last, first, size) + 1;
    final dives = List.filled(count, 0);
    for (final d in days) {
      dives[_indexOf(d.day, first, size)] += d.dives;
    }
    return MapTimeTrack._(
      size,
      List.unmodifiable([
        for (var i = 0; i < count; i++) _start(first, size, i),
      ]),
      List.unmodifiable(dives),
    );
  }

  final MapTimeStepSize stepSize;

  /// The first day of each step, ascending.
  final List<DateTime> stepStarts;

  /// The dives in each step.
  final List<int> stepDives;

  bool get isEmpty => stepStarts.isEmpty;
  int get stepCount => stepStarts.length;
  int get totalDives => stepDives.fold(0, (sum, n) => sum + n);

  DateTime get firstDay => stepStarts.first;
  DateTime get lastDay => stepEnd(stepCount - 1);

  /// The last day of step [index].
  DateTime stepEnd(int index) => _start(
    stepStarts.first,
    stepSize,
    index + 1,
  ).subtract(const Duration(days: 1));

  /// The dives in steps [first] to [last], both included.
  int divesIn(int first, int last) =>
      stepDives.sublist(first, last + 1).fold(0, (sum, n) => sum + n);

  /// The steps [range] touches, or null for all time: no range, one that
  /// covers every step, or one that misses the track altogether.
  ({int first, int last})? stepsOf(MapTimeRange? range) {
    if (range == null || isEmpty) return null;
    final start = wallClockUtcDayStart(range.start);
    final end = wallClockUtcDayStart(range.end);
    if (end.isBefore(start) ||
        end.isBefore(firstDay) ||
        start.isAfter(lastDay)) {
      return null;
    }
    final top = stepCount - 1;
    final first = _indexOf(start, firstDay, stepSize).clamp(0, top);
    final last = _indexOf(end, firstDay, stepSize).clamp(0, top);
    return first == 0 && last == top ? null : (first: first, last: last);
  }

  /// The days of steps [first] to [last], or null when they are the whole
  /// track.
  MapTimeRange? rangeOf(int first, int last) =>
      first <= 0 && last >= stepCount - 1
      ? null
      : MapTimeRange(stepStarts[first], stepEnd(last));

  /// How many steps of [size] after the step holding [origin] the step
  /// holding [day] is.
  static int _indexOf(DateTime day, DateTime origin, MapTimeStepSize size) {
    final months = (day.year - origin.year) * 12 + day.month - origin.month;
    return switch (size) {
      MapTimeStepSize.day => day.difference(origin).inDays,
      MapTimeStepSize.month => months,
      MapTimeStepSize.quarter =>
        (day.year - origin.year) * 4 +
            (day.month - 1) ~/ 3 -
            (origin.month - 1) ~/ 3,
      MapTimeStepSize.year => day.year - origin.year,
    };
  }

  /// The first day of the step [index] steps after the one holding [origin].
  static DateTime _start(DateTime origin, MapTimeStepSize size, int index) =>
      switch (size) {
        MapTimeStepSize.day => DateTime.utc(
          origin.year,
          origin.month,
          origin.day + index,
        ),
        MapTimeStepSize.month => DateTime.utc(
          origin.year,
          origin.month + index,
        ),
        MapTimeStepSize.quarter => DateTime.utc(
          origin.year,
          (origin.month - 1) ~/ 3 * 3 + 1 + index * 3,
        ),
        MapTimeStepSize.year => DateTime.utc(origin.year + index),
      };

  @override
  List<Object?> get props => [stepSize, stepStarts, stepDives];
}
