part of 'insights_repository.dart';

/// Per-dive series for Dive focus metrics. Most have no trend chart of their
/// own; runtime is also the Progression page's Runtime Trend query. Each reads
/// one expression over `dives`, scoped like every other descriptive
/// aggregate, and skips dives without the value.
extension InsightsRepositoryFocusSeries on InsightsRepository {
  /// Runtime in minutes (issue #3059): the duration the dive measured, from
  /// [measuredRuntimeSecondsSql]. A dive with only a bottom time, or a zero
  /// runtime, has no runtime and is absent. Shared by Dive focus and the
  /// Progression page's Runtime Trend chart.
  Future<List<TrendDataPoint>> getRuntimePerDive({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) => _columnSeries(
    "NULLIF(${measuredRuntimeSecondsSql('d')}, 0) / 60.0",
    'runtime',
    diverId,
    filter,
  );

  Future<List<TrendDataPoint>> getAvgDepthPerDive({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) => _columnSeries('d.avg_depth', 'average depth', diverId, filter);

  /// Minutes: the stored interval, else the gap from the previous dive's
  /// exit (issue #5999). Reading only the stored column left out every dive
  /// whose computer or diver gave none, which in a manually logged history
  /// is most of them.
  ///
  /// The previous dive is looked for within the same statistics scope as
  /// [getSurfaceIntervalStats], so both measure a gap from the same dive; the
  /// user filter never reaches it. That is the one place this differs from
  /// the dive page, which skips only plans nobody has dived: the scope also
  /// skips dives excluded from statistics, drafts, and every planned row
  /// (a mirrored buddy dive awaiting its download included). After such a
  /// dive the gap here runs from the dive before it, and a dive whose only
  /// earlier dive is skipped has no gap here.
  /// This is deliberate, so Dive focus agrees with the statistics. Unlike
  /// that card, a zero gap (overlapping dives) is kept, as the dive page
  /// shows it.
  Future<List<TrendDataPoint>> getSurfaceIntervalPerDive({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) => _columnSeries(
    '${diveSurfaceIntervalSecondsSql('d', previousScope: DiveStatsScope.and(alias: kSurfaceIntervalPreviousAlias))} / 60.0',
    'surface interval',
    diverId,
    filter,
  );

  Future<List<TrendDataPoint>> getAirTempPerDive({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) => _columnSeries('d.air_temp', 'air temperature', diverId, filter);

  /// Metres typed by the diver; a dive logged only with a band has none.
  Future<List<TrendDataPoint>> getVisibilityPerDive({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) => _columnSeries('d.visibility_meters', 'visibility', diverId, filter);

  /// The dive's own altitude, else its site's (issue #5040).
  Future<List<TrendDataPoint>> getAltitudePerDive({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) =>
      _columnSeries(diveEffectiveAltitudeSql('d'), 'altitude', diverId, filter);

  Future<List<TrendDataPoint>> getCnsPerDive({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) => _columnSeries('d.cns_end', 'CNS', diverId, filter);

  Future<List<TrendDataPoint>> getOtuPerDive({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) => _columnSeries('d.otu', 'OTU', diverId, filter);

  /// Litres breathed over the dive, summed across its tanks with the same
  /// per-tank volume rule and gas model the RMV series uses, before any
  /// division by time or depth. Scoped like RMV, so a dive excluded from gas
  /// statistics or logged in gauge mode is absent here too.
  Future<List<TrendDataPoint>> getGasUsedPerDive({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd', gas: true);
      final params = [?diverId, ...df.params];
      final results = await _db.customSelect('''
        SELECT d.id AS dive_id,
               d.dive_date_time AS dive_date_time,
               t.start_pressure,
               t.end_pressure,
               ${consumptionVolumeSql('t')} AS volume,
               t.o2_percent,
               t.he_percent
        FROM dives d
        JOIN dive_tanks t ON t.dive_id = d.id AND ${gasUseTankSql('t')}
        WHERE t.start_pressure > t.end_pressure
          $diverFilter ${df.clause}
        ORDER BY d.dive_date_time
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      // Sum gas across each dive's tanks, so a twinset is one value.
      final litres = <String, double>{};
      final dates = <String, DateTime>{};
      for (final row in results) {
        final vol = row.read<double?>('volume');
        if (vol == null) continue;
        final diveId = row.read<String>('dive_id');
        final o2 = row.read<double>('o2_percent');
        final he = row.read<double>('he_percent');
        double at(double bar) => gasVolume(
          tankSizeLiters: vol,
          pressureBar: bar,
          o2Percent: o2,
          hePercent: he,
          model: gasModel,
        );
        final used =
            at(row.read<double>('start_pressure')) -
            at(row.read<double>('end_pressure'));
        if (used <= 0) continue;
        litres[diveId] = (litres[diveId] ?? 0) + used;
        dates[diveId] ??= DateTime.fromMillisecondsSinceEpoch(
          row.read<int>('dive_date_time'),
          isUtc: true,
        );
      }
      return [
        for (final e in litres.entries)
          TrendDataPoint(date: dates[e.key]!, value: e.value, diveId: e.key),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get per-dive gas used',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// One value per dive from [expression] over alias `d`, dives without it
  /// skipped, oldest first. [what] names the series in the error log.
  Future<List<TrendDataPoint>> _columnSeries(
    String expression,
    String what,
    String? diverId,
    DiveFilterState filter,
  ) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final params = [?diverId, ...df.params];
      final results = await _db.customSelect('''
        SELECT d.id AS dive_id, d.dive_date_time AS dive_date_time,
               ($expression) AS value
        FROM dives d
        WHERE ($expression) IS NOT NULL $diverFilter ${df.clause}
        ORDER BY d.dive_date_time
        ''', variables: params.map((p) => Variable(p)).toList()).get();
      return [
        for (final row in results)
          TrendDataPoint(
            date: DateTime.fromMillisecondsSinceEpoch(
              row.read<int>('dive_date_time'),
              isUtc: true,
            ),
            value: row.read<double>('value'),
            diveId: row.read<String>('dive_id'),
          ),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get per-dive $what',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }
}
