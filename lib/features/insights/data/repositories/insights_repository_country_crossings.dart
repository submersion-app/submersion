part of 'insights_repository.dart';

/// The Geographic page's country borders card (issue #4850), kept beside the
/// repository so the main file does not grow further; a part shares its
/// scope helpers.
extension InsightsRepositoryCountryCrossings on InsightsRepository {
  /// Each year's countries in the order they were dived, oldest year first.
  ///
  /// Dives go by when they started, the order the dive list shows; those
  /// that started at the same time (imports that carry only a date) go by
  /// dive number, then by id so the order never wobbles. The year is the one
  /// `dive_date_time` gives, as the dives per year chart counts. A dive whose
  /// date is no date at all has no year and is left out.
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
        ORDER BY COALESCE(d.entry_time, d.dive_date_time), COALESCE(d.dive_number, 0), d.id
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      return countryCrossingsByYear([
        for (final row in results)
          if (row.read<int?>('year') case final year?)
            (
              year: year,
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
