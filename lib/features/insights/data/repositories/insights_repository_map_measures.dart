part of 'insights_repository.dart';

/// The Insights map's step 2 reads (issue #5896): what a site's bubble can
/// be sized or colored by beyond the site aggregate. Each is read only while
/// a choice needs it, and stays one row per site (or per site and key).
extension InsightsRepositoryMapMeasures on InsightsRepository {
  /// The species sighted on each on-map site's dives under [filter].
  Future<Map<String, Set<String>>> getSiteMapSpecies({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final df = _diveFilter(filter, alias: 'd');
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final rows = await _db
          .customSelect(
            'SELECT DISTINCT s.id AS site_id, x.species_id AS species_id '
            'FROM sightings x JOIN dives d ON d.id = x.dive_id '
            'JOIN dive_sites s ON s.id = d.site_id '
            'WHERE ${_siteOnMapSql('s')} $diverFilter ${df.clause}',
            variables: [
              for (final p in [?diverId, ...df.params]) Variable(p),
            ],
          )
          .get();
      final result = <String, Set<String>>{};
      for (final r in rows) {
        (result[r.read<String>('site_id')] ??= {}).add(
          r.read<String>('species_id'),
        );
      }
      return result;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get site map species',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// For each on-map site, its dives in the 12 months up to [now] and in the
  /// 12 before. Reads [filter] without its date range, which would otherwise
  /// empty the earlier period, and keeps its other parts and the statistics
  /// scope. Sites with no dive in either period are left out.
  ///
  /// [now] is in the dives' own time convention (wall clock as UTC).
  Future<Map<String, ({int recent, int prior})>> getSiteMapYearChange({
    required DateTime now,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      DateTime yearsBefore(int years) => DateTime.utc(
        now.year - years,
        now.month,
        now.day,
        now.hour,
        now.minute,
        now.second,
      );
      final end = now.millisecondsSinceEpoch;
      final oneYear = yearsBefore(1).millisecondsSinceEpoch;
      final twoYears = yearsBefore(2).millisecondsSinceEpoch;
      final df = _diveFilter(
        filter.copyWith(clearStartDate: true, clearEndDate: true),
        alias: 'd',
      );
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final rows = await _db
          .customSelect(
            'SELECT s.id AS site_id, '
            'SUM(CASE WHEN d.dive_date_time > ? AND d.dive_date_time <= ? '
            'THEN 1 ELSE 0 END) AS recent, '
            'SUM(CASE WHEN d.dive_date_time > ? AND d.dive_date_time <= ? '
            'THEN 1 ELSE 0 END) AS prior '
            'FROM dives d JOIN dive_sites s ON s.id = d.site_id '
            'WHERE ${_siteOnMapSql('s')} $diverFilter ${df.clause} '
            'AND d.dive_date_time > ? AND d.dive_date_time <= ? '
            'GROUP BY s.id',
            variables: [
              for (final p in [
                oneYear,
                end,
                twoYears,
                oneYear,
                ?diverId,
                ...df.params,
                twoYears,
                end,
              ])
                Variable(p),
            ],
          )
          .get();
      return {
        for (final r in rows)
          r.read<String>('site_id'): (
            recent: r.read<int>('recent'),
            prior: r.read<int>('prior'),
          ),
      };
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get site map year change',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }
}
