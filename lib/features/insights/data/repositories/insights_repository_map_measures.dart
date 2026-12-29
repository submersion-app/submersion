part of 'insights_repository.dart';

/// The Insights map's step 2 reads (issue #5896): what a site's bubble can
/// be sized or colored by beyond the site aggregate. Each is read only while
/// a choice needs it, and stays one row per site (or per site and key).
extension InsightsRepositoryMapMeasures on InsightsRepository {
  /// Emits when a table step 2 reads changes that [watchInsightsChanges]
  /// does not follow: tags, tide records, custom fields and courses.
  /// Debounced the same way, so a sync's burst of writes ticks once.
  Stream<void> watchSiteMapMeasureChanges() => _db
      .tableUpdates(
        TableUpdateQuery.allOf([
          TableUpdateQuery.onTable(_db.diveTags),
          TableUpdateQuery.onTable(_db.tags),
          TableUpdateQuery.onTable(_db.tideRecords),
          TableUpdateQuery.onTable(_db.diveCustomFields),
          TableUpdateQuery.onTable(_db.courses),
        ]),
      )
      .debounce(DiveRepository.changeTickDebounce);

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
            'WHERE ${_siteOnMapSql('s')} AND ${notGroupSql('x.species_id')} '
            '$diverFilter ${df.clause}',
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

  /// For each on-map site, its dives under [filter] that used [equipmentId].
  Future<Map<String, int>> getSiteMapGearDives({
    required String equipmentId,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final df = _diveFilter(filter, alias: 'd');
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final rows = await _db
          .customSelect(
            'SELECT s.id AS site_id, COUNT(DISTINCT d.id) AS n '
            'FROM dive_equipment e JOIN dives d ON d.id = e.dive_id '
            'JOIN dive_sites s ON s.id = d.site_id '
            'WHERE e.equipment_id = ? AND ${_siteOnMapSql('s')} '
            '$diverFilter ${df.clause} '
            'GROUP BY s.id',
            variables: [
              for (final p in [equipmentId, ?diverId, ...df.params])
                Variable(p),
            ],
          )
          .get();
      return {
        for (final r in rows) r.read<String>('site_id'): r.read<int>('n'),
      };
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get site map gear dives',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The gear used on any on-map dive under [filter], most dives first,
  /// ties by name. Assembly parts are their own rows in `dive_equipment`, so
  /// a part is listed with the dives it went on.
  Future<List<({String id, String name, int dives})>> getSiteMapGearItems({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final df = _diveFilter(filter, alias: 'd');
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final rows = await _db
          .customSelect(
            'SELECT q.id AS id, q.name AS name, COUNT(DISTINCT d.id) AS n '
            'FROM dive_equipment e JOIN equipment q ON q.id = e.equipment_id '
            'JOIN dives d ON d.id = e.dive_id '
            'JOIN dive_sites s ON s.id = d.site_id '
            'WHERE ${_siteOnMapSql('s')} $diverFilter ${df.clause} '
            'GROUP BY q.id ORDER BY n DESC, q.name, q.id',
            variables: [
              for (final p in [?diverId, ...df.params]) Variable(p),
            ],
          )
          .get();
      return [
        for (final r in rows)
          (
            id: r.read<String>('id'),
            name: r.read<String>('name'),
            dives: r.read<int>('n'),
          ),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get site map gear items',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The custom field keys set to a non-blank value on any on-map dive under
  /// [filter], most dives first, ties by key.
  Future<List<({String key, int dives})>> getSiteMapCustomFieldKeys({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final df = _diveFilter(filter, alias: 'd');
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final rows = await _db
          .customSelect(
            'SELECT f.field_key AS k, COUNT(DISTINCT d.id) AS n '
            'FROM dive_custom_fields f JOIN dives d ON d.id = f.dive_id '
            'JOIN dive_sites s ON s.id = d.site_id '
            "WHERE TRIM(f.field_value) <> '' AND ${_siteOnMapSql('s')} "
            '$diverFilter ${df.clause} '
            'GROUP BY f.field_key ORDER BY n DESC, f.field_key',
            variables: [
              for (final p in [?diverId, ...df.params]) Variable(p),
            ],
          )
          .get();
      return [
        for (final r in rows)
          (key: r.read<String>('k'), dives: r.read<int>('n')),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get site map custom field keys',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The on-map dives money can land on: the view filter only, as the Dive
  /// spending report counts them (a dive excluded from statistics still cost
  /// what it cost), never a planned dive or an open draft.
  Future<List<SiteMapDive>> getSiteMapMoneyDives({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final view = _viewFilterOnly(filter, alias: 'd');
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final rows = await _db
          .customSelect(
            'SELECT d.id AS id, s.id AS site_id, d.trip_id AS trip_id '
            'FROM dives d JOIN dive_sites s ON s.id = d.site_id '
            'WHERE ${_siteOnMapSql('s')} AND d.is_planned = 0 '
            'AND d.is_draft = 0 $diverFilter ${view.clause}',
            variables: [
              for (final p in [?diverId, ...view.params]) Variable(p),
            ],
          )
          .get();
      return [
        for (final r in rows)
          (
            diveId: r.read<String>('id'),
            siteId: r.read<String>('site_id'),
            tripId: r.read<String?>('trip_id'),
          ),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get site map money dives',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Whether any money could land on the map for [diverId] under
  /// [filter]: an on-map dive the view filter keeps (planned dives and
  /// drafts never) carrying its own cost, or on a trip, or a side trip of
  /// one, with a paid line or a fill with a cost. One existence check, so
  /// the money choices are disabled without reading or splitting money.
  Future<bool> getSiteMapHasMoney({
    required String diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final view = _viewFilterOnly(filter, alias: 'd');
      // The site must have a bubble: a dive there that the statistics scope
      // and the filter keep, as the site aggregate counts.
      final counted = _diveFilter(filter, alias: 'v');
      // The trips whose money a dive shares: its own, and that trip's parent.
      const owners =
          '(d.trip_id, (SELECT p.parent_trip_id FROM trips p '
          'WHERE p.id = d.trip_id))';
      final row = await _db
          .customSelect(
            'SELECT EXISTS (SELECT 1 FROM dives d '
            'JOIN dive_sites s ON s.id = d.site_id '
            'WHERE d.diver_id = ? AND ${_siteOnMapSql('s')} '
            'AND d.is_planned = 0 AND d.is_draft = 0 ${view.clause} '
            'AND EXISTS (SELECT 1 FROM dives v WHERE v.site_id = d.site_id '
            'AND v.diver_id = ? ${counted.clause}) '
            'AND (d.cost IS NOT NULL '
            'OR EXISTS (SELECT 1 FROM trip_costs c WHERE c.diver_id = ? '
            "AND c.status = 'paid' AND c.trip_id IN $owners) "
            'OR EXISTS (SELECT 1 FROM trip_cylinder_events e '
            'JOIN trip_cylinders tc ON tc.id = e.trip_cylinder_id '
            "WHERE e.kind = 'fill' AND e.cost IS NOT NULL "
            'AND e.is_package = 0 AND tc.trip_id IN $owners))) AS has_money',
            variables: [
              for (final p in [
                diverId,
                ...view.params,
                diverId,
                ...counted.params,
                diverId,
              ])
                Variable(p),
            ],
          )
          .getSingle();
      return row.read<bool>('has_money');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to check for site map money',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }
}
