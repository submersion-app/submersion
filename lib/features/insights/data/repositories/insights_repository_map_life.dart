part of 'insights_repository.dart';

/// The Insights map's reads for its sightings and photo layers (issue
/// #6086).
extension InsightsRepositoryMapLife on InsightsRepository {
  /// The sightings under [filter] as distinct (dive, species) pairs with
  /// each dive's site: the table allows a species twice on a dive, and its
  /// `count` is a number of animals, so neither may multiply a sighting.
  /// Narrowed to [speciesId] when given. Parameters in the SQL's order.
  ({String sql, List<Object?> params}) _sightingPairs(
    String? diverId,
    DiveFilterState filter,
    String? speciesId,
  ) {
    final df = _diveFilter(filter, alias: 'd');
    return (
      sql:
          'SELECT DISTINCT x.dive_id AS dive_id, x.species_id AS species_id, '
          'd.site_id AS site_id '
          'FROM sightings x JOIN dives d ON d.id = x.dive_id '
          'WHERE 1 = 1 ${speciesId != null ? 'AND x.species_id = ?' : ''} '
          '${diverId != null ? 'AND d.diver_id = ?' : ''} ${df.clause}',
      params: [?speciesId, ?diverId, ...df.params],
    );
  }

  /// For each site the map can draw, the sightings on its dives under
  /// [filter], with the number of sightings it cannot place. With
  /// [speciesId], only that species' sightings count. A group of animals
  /// (issue #5692) is a sighting and not a species: it is counted apart and
  /// listed after them.
  Future<MapSightings> getMapSightings({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
    String? speciesId,
  }) async {
    try {
      final pairs = _sightingPairs(diverId, filter, speciesId);
      final variables = [for (final p in pairs.params) Variable(p)];
      final siteRows = await _db.customSelect('''
        SELECT s.id AS site_id, s.name AS name, s.latitude AS lat,
          s.longitude AS lon, COUNT(*) AS sightings,
          COUNT(DISTINCT p.dive_id) AS dives,
          COUNT(DISTINCT CASE WHEN ${notGroupSql('p.species_id')}
                              THEN p.species_id END) AS species,
          COUNT(DISTINCT CASE WHEN ${notGroupSql('p.species_id')}
                              THEN NULL ELSE p.species_id END) AS animal_groups
        FROM (${pairs.sql}) p JOIN dive_sites s ON s.id = p.site_id
        WHERE ${_siteOnMapSql('s')}
        GROUP BY s.id
        ORDER BY sightings DESC, s.id
        ''', variables: variables).get();
      final topRows = await _db.customSelect('''
        SELECT p.site_id AS site_id, p.species_id AS species_id,
          sp.common_name AS name, COUNT(*) AS n
        FROM (${pairs.sql}) p
        JOIN dive_sites s ON s.id = p.site_id
        JOIN species sp ON sp.id = p.species_id
        WHERE ${_siteOnMapSql('s')}
        GROUP BY p.site_id, p.species_id
        ORDER BY p.site_id, sp.is_group, n DESC, sp.common_name, p.species_id
        ''', variables: variables).get();
      final unplaced = await _db.customSelect('''
        SELECT COUNT(*) AS n
        FROM (${pairs.sql}) p LEFT JOIN dive_sites s ON s.id = p.site_id
        WHERE s.id IS NULL OR NOT (${_siteOnMapSql('s')})
        ''', variables: variables).getSingle();

      final top = <String, List<MapSpeciesCount>>{};
      for (final r in topRows) {
        final list = top[r.read<String>('site_id')] ??= [];
        if (list.length >= kMapTopSpecies) continue;
        list.add(
          MapSpeciesCount(
            speciesId: r.read<String>('species_id'),
            name: r.read<String>('name'),
            sightings: r.read<int>('n'),
          ),
        );
      }
      return MapSightings([
        for (final r in siteRows)
          MapSightingSite(
            siteId: r.read<String>('site_id'),
            name: r.read<String>('name'),
            position: LatLng(r.read<double>('lat'), r.read<double>('lon')),
            sightings: r.read<int>('sightings'),
            dives: r.read<int>('dives'),
            top: top[r.read<String>('site_id')] ?? const [],
            speciesCount: r.read<int>('species'),
            groupCount: r.read<int>('animal_groups'),
          ),
      ], unplaced.read<int>('n'));
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get map sightings',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The species sighted on the dives under [filter], most sighted first,
  /// then by name, with the groups of animals after them: what the Species
  /// sightings layer's picker offers.
  Future<List<MapSpeciesCount>> getMapSightedSpecies({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final pairs = _sightingPairs(diverId, filter, null);
      final rows = await _db
          .customSelect(
            '''
        SELECT p.species_id AS species_id, sp.common_name AS name,
          COUNT(*) AS n
        FROM (${pairs.sql}) p JOIN species sp ON sp.id = p.species_id
        GROUP BY p.species_id
        ORDER BY sp.is_group, n DESC, sp.common_name, p.species_id
        ''',
            variables: [for (final p in pairs.params) Variable(p)],
          )
          .get();
      return [
        for (final r in rows)
          MapSpeciesCount(
            speciesId: r.read<String>('species_id'),
            name: r.read<String>('name'),
            sightings: r.read<int>('n'),
          ),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get map sighted species',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The dives behind one site's diamond on the Species sightings layer:
  /// that site's dives under [filter] with a sighting (of [speciesId] when
  /// given), newest first.
  Future<List<String>> getMapSightingDiveIds({
    required String siteId,
    String? speciesId,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) {
    final df = _diveFilter(filter, alias: 'd');
    return _diveIds(
      'SELECT d.id AS id FROM dives d '
      'WHERE d.site_id = ? AND EXISTS (SELECT 1 FROM sightings x '
      'WHERE x.dive_id = d.id ${speciesId != null ? 'AND x.species_id = ?' : ''}) '
      '${_diverClause(diverId)} ${df.clause} '
      'ORDER BY d.dive_date_time DESC, d.id',
      [siteId, ?speciesId, ?diverId, ...df.params],
    );
  }

  /// The dives under [filter] (and the statistics scope), and whether the
  /// filter narrowed them. For the layers whose records are read by
  /// another feature's repository (photos) and matched to the Insights
  /// scope afterwards.
  Future<MapDiveScope> getMapDiveScope({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    final df = _diveFilter(filter, alias: 'd');
    final ids = await _diveIds(
      'SELECT d.id AS id FROM dives d '
      'WHERE 1 = 1 ${_diverClause(diverId)} ${df.clause}',
      [?diverId, ...df.params],
    );
    return MapDiveScope(
      ids.toSet(),
      filtered: _viewFilterOnly(filter, alias: 'd').clause.isNotEmpty,
    );
  }

  /// [ids] narrowed to the dives under [filter], newest first: the dives
  /// behind a mark whose record carries its own dive ids (a photo spot).
  Future<List<String>> getInScopeDiveIdsAmong(
    List<String> ids, {
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    if (ids.isEmpty) return const [];
    final df = _diveFilter(filter, alias: 'd');
    final wanted = ids.toSet();
    // Narrowed in Dart: a busy spot can hold more dives than SQLite binds.
    final inScope = await _diveIds(
      'SELECT d.id AS id FROM dives d '
      'WHERE 1 = 1 ${_diverClause(diverId)} ${df.clause} '
      'ORDER BY d.dive_date_time DESC, d.id',
      [?diverId, ...df.params],
    );
    return [
      for (final id in inScope)
        if (wanted.contains(id)) id,
    ];
  }
}
