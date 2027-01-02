part of 'insights_repository.dart';

/// The Insights map's reads about time and about two groups of dives (issue
/// #6431): the time slider's track and the Sites layer's comparison.
extension InsightsRepositoryMapTime on InsightsRepository {
  /// The days with a dive in scope, earliest first, with each one's dives:
  /// a few thousand rows for a 15,000-dive log. Dives the map cannot place
  /// count too, as the slider is about the log and not about the sites.
  ///
  /// `dive_date_time` is the wall clock flagged as UTC, so its UTC date is
  /// the diver's own, as [InsightsRepositoryCalendarDays] reads it.
  Future<List<MapDiveDay>> getMapDiveDayCounts({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final df = _diveFilter(filter, alias: 'd');
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final rows = await _db
          .customSelect(
            '''
        SELECT date(d.dive_date_time / 1000, 'unixepoch') AS day,
          COUNT(*) AS dives
        FROM dives d
        WHERE 1=1 $diverFilter ${df.clause}
        GROUP BY day
        ORDER BY day
        ''',
            variables: [
              for (final p in [?diverId, ...df.params]) Variable(p),
            ],
          )
          .get();
      return [
        for (final r in rows)
          MapDiveDay(
            DateTime.parse('${r.read<String>('day')}T00:00:00Z'),
            r.read<int>('dives'),
          ),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get map dives by day',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }
}
