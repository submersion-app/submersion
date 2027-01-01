part of 'insights_repository.dart';

/// The severities above info, as stored. A severity text this build does
/// not know is read as info, so "above info" is these two and no others.
const List<String> _aboveInfoSeverities = ['caution', 'significant'];

/// The Insights map's reads for its Near-misses and Safety findings layers
/// (issue #6306).
///
/// A near-miss report is private in a way no other record is: it is left
/// out of every export. These reads take only what a mark and a card row
/// need (when, what kind, how serious, which dive and site). The report's
/// own text columns are never selected.
extension InsightsRepositoryMapSafety on InsightsRepository {
  /// Emits when a table these layers read changes that
  /// [watchInsightsChanges] does not follow. Debounced the same way.
  Stream<void> watchMapSafetyChanges() => _db
      .tableUpdates(
        TableUpdateQuery.allOf([
          TableUpdateQuery.onTable(_db.incidents),
          TableUpdateQuery.onTable(_db.diveSafetyFindings),
          TableUpdateQuery.onTable(_db.diveSafetyReviews),
        ]),
      )
      .debounce(DiveRepository.changeTickDebounce);

  /// The near-miss reports of [diverId] (an unowned report counts as
  /// theirs, as the near-miss log lists it), newest first, each with the
  /// site of its dive when the map can draw it.
  ///
  /// With a view filter on, only reports whose dive is in scope; a report
  /// with no dive is then left out. With none, every report is returned,
  /// including one on a dive that statistics leave out: the report is about
  /// what happened, not about what is counted.
  // stats-scope-exempt: a report is placed by its dive whether or not that
  // dive counts in statistics; a view filter is applied by _hasDiveInScope
  Future<List<MapIncident>> getMapIncidents({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final inScope = _hasDiveInScope('d.id = i.dive_id', diverId, filter);
      final owner = diverId != null
          ? 'AND (i.diver_id = ? OR i.diver_id IS NULL)'
          : '';
      final onMap = _siteOnMapSql('s');
      final rows = await _db
          .customSelect(
            '''
        SELECT i.id AS id, i.occurred_at AS t, i.category AS category,
          i.severity AS severity, i.dive_id AS dive_id,
          s.id AS site_id, s.name AS site_name,
          CASE WHEN $onMap THEN s.latitude END AS lat,
          CASE WHEN $onMap THEN s.longitude END AS lon
        FROM incidents i
        LEFT JOIN dives dv ON dv.id = i.dive_id
        LEFT JOIN dive_sites s ON s.id = dv.site_id
        WHERE 1 = 1 $owner ${inScope == null ? '' : 'AND ${inScope.sql}'}
        ORDER BY i.occurred_at DESC, i.id
        ''',
            variables: [
              for (final p in [?diverId, ...?inScope?.params]) Variable(p),
            ],
          )
          .get();
      return [
        for (final r in rows)
          MapIncident(
            id: r.read<String>('id'),
            occurredAt: _utc(r.read<int>('t')),
            category: IncidentCategory.fromDbValue(r.read<String?>('category')),
            severity: IncidentSeverity.fromDbValue(r.read<String?>('severity')),
            diveId: r.read<String?>('dive_id'),
            siteId: r.read<String?>('site_id'),
            siteName: r.read<String?>('site_name'),
            position: switch ((
              r.read<double?>('lat'),
              r.read<double?>('lon'),
            )) {
              (final lat?, final lon?) => LatLng(lat, lon),
              _ => null,
            },
          ),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get map near-misses',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The findings the dive list's badge counts, on the dives in scope: not
  /// dismissed, on a dive the review has looked at, and of a rule the diver
  /// has not switched off. A rule this build does not know is counted, as
  /// the badge counts it. `from` joins `f` to its dive `d`; `where` and
  /// `params` follow in the SQL's own order.
  ({String from, String where, List<Object?> params}) _countedFindings(
    String? diverId,
    DiveFilterState filter,
    Set<String> disabledRules,
  ) {
    final df = _diveFilter(filter, alias: 'd');
    final rules = disabledRules.toList()..sort();
    final notDisabled = rules.isEmpty
        ? ''
        : 'AND f.rule_id NOT IN '
              '(${List.filled(rules.length, '?').join(', ')}) ';
    return (
      from: 'FROM dive_safety_findings f JOIN dives d ON d.id = f.dive_id',
      where:
          'f.dismissed_at IS NULL '
          'AND EXISTS (SELECT 1 FROM dive_safety_reviews r '
          'WHERE r.dive_id = d.id) '
          '$notDisabled'
          '${diverId != null ? 'AND d.diver_id = ? ' : ''}${df.clause}',
      params: [...rules, ?diverId, ...df.params],
    );
  }

  /// The open safety findings on the dives under [filter], by site, with
  /// every severity (the layer's own switch decides whether info counts),
  /// and what the map cannot show: the dives with findings and no site on
  /// the map, and the dives in scope that have a profile and no review.
  ///
  /// A dive the review can never mark is not "unreviewed"
  /// ([_unreviewedDives]).
  Future<MapSafetyFindings> getMapSafetyFindings({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
    Set<String> disabledRules = const {},
  }) async {
    try {
      final scope = _countedFindings(diverId, filter, disabledRules);
      final variables = [for (final p in scope.params) Variable(p)];
      final onMap = _siteOnMapSql('s');
      final above = _aboveInfoSeverities.map((s) => "'$s'").join(', ');
      final distinctDives =
          'COUNT(DISTINCT d.id) AS dives, '
          'COUNT(DISTINCT CASE WHEN f.severity IN ($above) THEN d.id END) '
          'AS above';

      final countRows = await _db.customSelect('''
        SELECT s.id AS site_id, s.name AS name, s.latitude AS lat,
          s.longitude AS lon, f.rule_id AS rule, f.severity AS severity,
          COUNT(*) AS n
        ${scope.from} JOIN dive_sites s ON s.id = d.site_id
        WHERE ${scope.where} AND $onMap
        GROUP BY s.id, f.rule_id, f.severity
        ORDER BY s.id, f.rule_id, f.severity
        ''', variables: variables).get();
      final diveRows = await _db.customSelect('''
        SELECT s.id AS site_id, $distinctDives
        ${scope.from} JOIN dive_sites s ON s.id = d.site_id
        WHERE ${scope.where} AND $onMap
        GROUP BY s.id
        ''', variables: variables).get();
      final unplaced = await _db.customSelect('''
        SELECT $distinctDives
        ${scope.from} LEFT JOIN dive_sites s ON s.id = d.site_id
        WHERE ${scope.where} AND (s.id IS NULL OR NOT ($onMap))
        ''', variables: variables).getSingle();

      final unreviewed = await _unreviewedDives(diverId, filter);

      final dives = {
        for (final r in diveRows)
          r.read<String>('site_id'): (
            r.read<int>('dives'),
            r.read<int>('above'),
          ),
      };
      final counts = <String, List<MapFindingCount>>{};
      final places = <String, (String, LatLng)>{};
      for (final r in countRows) {
        final siteId = r.read<String>('site_id');
        places[siteId] = (
          r.read<String>('name'),
          LatLng(r.read<double>('lat'), r.read<double>('lon')),
        );
        (counts[siteId] ??= []).add(
          MapFindingCount(
            r.read<String>('rule'),
            SafetySeverity.fromDbValue(r.read<String>('severity')),
            r.read<int>('n'),
          ),
        );
      }
      return MapSafetyFindings(
        sites: [
          for (final MapEntry(:key, :value) in counts.entries)
            MapFindingSite(
              siteId: key,
              name: places[key]!.$1,
              position: places[key]!.$2,
              counts: List.unmodifiable(value),
              dives: dives[key]?.$1 ?? 0,
              divesAboveInfo: dives[key]?.$2 ?? 0,
            ),
        ],
        unplacedDives: unplaced.read<int>('dives'),
        unplacedDivesAboveInfo: unplaced.read<int>('above'),
        unreviewedDives: unreviewed,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get map safety findings',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// How many dives in scope have a profile the review can analyse and no
  /// review yet.
  ///
  /// A dive the review can never mark is not "unreviewed", or the note
  /// would stay for ever, through every sweep:
  /// - one with no profile, or with a profile of a single sample, which has
  ///   no ascent to look at (a hand-logged logbook). Any series counts as a
  ///   profile, primary or not: a dive imported from a file can have no
  ///   primary series, and the review reads its samples as the chart does.
  /// - one with no recording of its own to analyse: a primary source with
  ///   no samples beside two or more recordings made at once. That rule
  ///   reads how a dive's series are shared between its sources, so it is
  ///   the dive repository's, asked only about the dives with more than one
  ///   source row; every other dive is counted here.
  Future<int> _unreviewedDives(String? diverId, DiveFilterState filter) async {
    final df = _diveFilter(filter, alias: 'd');
    final waiting =
        'FROM dives d WHERE 1 = 1 '
        '${diverId != null ? 'AND d.diver_id = ? ' : ''}${df.clause} '
        'AND EXISTS (SELECT 1 FROM dive_profile_series ps '
        'WHERE ps.dive_id = d.id AND ps.sample_count > 1) '
        'AND NOT EXISTS (SELECT 1 FROM dive_safety_reviews r '
        'WHERE r.dive_id = d.id)';
    const sources =
        '(SELECT COUNT(*) FROM dive_data_sources x WHERE x.dive_id = d.id)';
    final variables = [
      for (final p in [?diverId, ...df.params]) Variable<Object>(p),
    ];
    final oneSource = await _db
        .customSelect(
          'SELECT COUNT(*) AS n $waiting AND $sources < 2',
          variables: variables,
        )
        .getSingle();
    final several = await _db
        .customSelect(
          'SELECT d.id AS id $waiting AND $sources >= 2',
          variables: variables,
        )
        .get();
    final ids = [for (final r in several) r.read<String>('id')];
    final none = await _diveRepository.getDivesWithNoRecordingToAnalyse(ids);
    return oneSource.read<int>('n') + ids.length - none.length;
  }

  /// The dives behind one site's count on the Safety findings layer:
  /// exactly the dives [getMapSafetyFindings] counted there under the same
  /// switch, newest first.
  Future<List<String>> getMapFindingDiveIds({
    required String siteId,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
    Set<String> disabledRules = const {},
    bool includeInfo = false,
  }) {
    final scope = _countedFindings(diverId, filter, disabledRules);
    final floor = includeInfo
        ? ''
        : 'AND f.severity IN '
              '(${List.filled(_aboveInfoSeverities.length, '?').join(', ')}) ';
    return _diveIds(
      'SELECT d.id AS id ${scope.from} '
      'WHERE ${scope.where} AND d.site_id = ? $floor'
      'GROUP BY d.id ORDER BY d.dive_date_time DESC, d.id',
      [...scope.params, siteId, if (!includeInfo) ..._aboveInfoSeverities],
    );
  }
}
