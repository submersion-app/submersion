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
