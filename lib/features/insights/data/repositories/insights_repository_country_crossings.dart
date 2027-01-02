part of 'insights_repository.dart';

/// The Geographic page's country borders card (issue #4850), kept beside the
/// repository so the main file does not grow further; a part shares its
/// scope helpers.
extension InsightsRepositoryCountryCrossings on InsightsRepository {
  /// Each year's countries in the order they were dived, oldest year first.
  ///
  /// The year is the diver's own: `dive_date_time` is the wall clock flagged
  /// as UTC. Dives logged at the same time (imports that carry only a date)
  /// go by dive number, then by id so the order never wobbles.
  Future<List<CountryCrossingYear>> getCountryCrossings({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      final params = [?diverId, ...df.params];

      final results = await _db.customSelect('''
        SELECT
          CAST(strftime('%Y', d.dive_date_time / 1000, 'unixepoch') AS INTEGER) AS year,
          ds.country AS country,
          ds.country_code AS code
        FROM dives d
        JOIN dive_sites ds ON ds.id = d.site_id
        WHERE (ds.country IS NOT NULL OR ds.country_code IS NOT NULL)
          $diverFilter ${df.clause}
        ORDER BY d.dive_date_time, d.dive_number, d.id
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      return countryCrossingsByYear([
        for (final row in results)
          (
            year: row.read<int>('year'),
            country: row.read<String?>('country'),
            code: row.read<String?>('code'),
          ),
      ]);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get country crossings',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }
}
