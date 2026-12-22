part of 'insights_repository.dart';

/// The gas mix chart's category for the dive aliased [dive]: its gas class
/// from its bottom gas (issue #5510), named as the chart labels it.
String _gasTypeSql(String dive) =>
    "CASE ${diveGasClassSql(dive)} WHEN 'air' THEN 'Air' "
    "WHEN 'nitrox' THEN 'Nitrox' WHEN 'trimix' THEN 'Trimix' END";

/// A dive's exposure suit as `su` (`is_none`, `is_drysuit`, `mm`, `style`),
/// for the Suit Type chart (#4490): the warmest suit in its gear (see
/// [_warmestSuitOrderSql]) with the curated thickness and style, else the
/// exposure protection recorded on the dive itself (issue #5144). One row
/// per dive, so a dive with several suits counts once. The gear's attribute
/// joins are LEFT JOINs limited to wetsuits, so a suit missing either still
/// reaches a bucket and a drysuit reads neither. The style is read as
/// `TRIM(es.value_text)`, so a padded value from a sync or an import lands
/// in the same bucket as the catalog key.
final _suitJoinsSql =
    '''
  JOIN (
    SELECT de.dive_id AS dive_id,
      0 AS is_none,
      e.type = 'drysuit' AS is_drysuit,
      ea.value_num AS mm,
      TRIM(es.value_text) AS style
    FROM dive_equipment de
    JOIN equipment e ON e.id = de.equipment_id
      AND e.type IN ('wetsuit', 'drysuit')
    $_suitAttributeJoinsSql
    WHERE e.id = (SELECT we.id FROM dive_equipment wde
      JOIN equipment we ON we.id = wde.equipment_id
        AND we.type IN ('wetsuit', 'drysuit')
      ${_suitAttributeJoins('we', 'wea', 'wes')}
      WHERE wde.dive_id = de.dive_id
      ${_warmestSuitOrderSql('we', 'wea', 'wes')}
      LIMIT 1)
    UNION ALL
    SELECT ld.id,
      ld.exposure_protection = 'none',
      ld.exposure_protection = 'drysuit',
      NULL,
      $_loggedSuitStyleSql
    FROM dives ld
    WHERE ld.exposure_protection IN $_loggedProtectionsSql
      AND NOT EXISTS (
        SELECT 1 FROM dive_equipment lde
        JOIN equipment le ON le.id = lde.equipment_id
          AND le.type IN ('wetsuit', 'drysuit')
        WHERE lde.dive_id = ld.id)
  ) su ON su.dive_id = d.id
''';

/// The [ExposureProtection] names a dive's recorded protection is read from.
const _loggedProtectionsSql =
    "('none', 'shorty', 'wetsuit', 'semiDry', 'drysuit')";

/// The `suit_style` key a recorded protection of `ld` stands for: a shorty
/// and a semi-dry are wetsuit styles; a plain wetsuit records none.
const _loggedSuitStyleSql = '''
  CASE ld.exposure_protection
    WHEN 'shorty' THEN 'shorty'
    WHEN 'semiDry' THEN 'semi_dry'
  END
''';

/// The [SuitType.key] of the exposure protection recorded on dive `d`, or
/// null when none is: what the Focus "Suit" factor falls back to for a dive
/// with no suit in its gear (issue #5144).
const _loggedSuitKeySql = '''
  CASE d.exposure_protection
    WHEN 'none' THEN 'none'
    WHEN 'drysuit' THEN 'drysuit'
    WHEN 'wetsuit' THEN 'wetsuit::'
    WHEN 'shorty' THEN 'wetsuit::shorty'
    WHEN 'semiDry' THEN 'wetsuit::semi_dry'
  END
''';

/// The curated thickness (as [ea]) and style (as [es]) of the suit aliased
/// [e], joined for wetsuits only.
String _suitAttributeJoins(String e, String ea, String es) =>
    '''
  LEFT JOIN equipment_attributes $ea ON $ea.equipment_id = $e.id
    AND $e.type = 'wetsuit'
    AND $ea.attr_key = 'thickness_mm'
    AND $ea.is_custom = 0
    AND $ea.value_num IS NOT NULL
  LEFT JOIN equipment_attributes $es ON $es.equipment_id = $e.id
    AND $e.type = 'wetsuit'
    AND $es.attr_key = 'suit_style'
    AND $es.is_custom = 0
    AND TRIM($es.value_text) <> ''
''';

final _suitAttributeJoinsSql = _suitAttributeJoins('e', 'ea', 'es');

/// Orders a dive's suits warmest first, the rule that picks the one suit a
/// dive counts under (issue #5144) and that `Dive.exposureSuit` applies: a
/// drysuit, then a semi-dry, then any other wetsuit, then a shorty; within
/// a kind, the thickest, then one that records its style, then by style
/// and id so the pick is stable.
String _warmestSuitOrderSql(String e, String ea, String es) =>
    '''
  ORDER BY CASE
      WHEN $e.type = 'drysuit' THEN 4
      WHEN TRIM($es.value_text) = 'semi_dry' THEN 3
      WHEN TRIM($es.value_text) = 'shorty' THEN 1
      ELSE 2 END DESC,
    $ea.value_num IS NULL, $ea.value_num DESC,
    $es.value_text IS NULL, TRIM($es.value_text), $e.id
''';

/// What `_focusBuddyKey` reads from a dive. Binds [DiveRole.soloId] first.
/// An Other Diver is not a linked buddy (issue #5361).
final _soloBuddyColumnsSql =
    '''
  EXISTS (SELECT 1 FROM dive_buddies db
    WHERE db.dive_id = d.id AND ${buddyLinkCountsSql('db')})
    AS has_linked,
  NULLIF(TRIM(d.buddy), '') AS buddy_text,
  COALESCE(d.diver_role = ?, 0) AS is_solo
''';

/// The dives behind one number on an Insights chart (issue #3805), resolved
/// when the diver opens them.
///
/// A mixin rather than an extension like the other parts, so a widget test
/// can stand in for the database behind a chart's link.
mixin InsightsChartDives {
  AppDatabase get _db;
  LoggerService get _log;
  ({String clause, List<Object?> params}) _diveFilter(
    DiveFilterState filter, {
    String alias,
    bool gas,
  });

  /// The ids of the dives a statistic counts under [filter]: for a chart
  /// whose category a filter can state, the Insights filter narrowed to that
  /// category.
  Future<List<String>> getCountedDiveIds({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) {
    final df = _diveFilter(filter, alias: 'd');
    return _diveIds(
      'SELECT d.id AS id FROM dives d '
      'WHERE 1=1 ${_diverClause(diverId)} ${df.clause}',
      [?diverId, ...df.params],
    );
  }

  /// Those of [ids] still in the logbook. For ids a chart kept when it last
  /// loaded: a dive deleted since then must not reach the list, while one
  /// merely edited stays, since the list is a snapshot of what was counted.
  // stats-scope-exempt: asks only whether a counted dive still exists
  Future<List<String>> getExistingDiveIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final marks = List.filled(ids.length, '?').join(', ');
    return _diveIds('SELECT id FROM dives WHERE id IN ($marks)', ids);
  }

  /// One `(id, bucket)` row per dive in scope with a visibility recorded, and
  /// the variables it binds, in order.
  ({String sql, List<Object?> params}) _visibilityBucketQuery({
    required VisibilityScales scales,
    String? diverId,
    required DiveFilterState filter,
  }) {
    final diverFilter = diverId != null ? 'AND dives.diver_id = ?' : '';
    final df = _diveFilter(filter, alias: 'dives');
    // Each dive bins on its trip's scale (issue #5543), else the scale for
    // its water type, its own or its site's (issue #5212), so the trip and
    // site are joined; columns are qualified because dive_sites and trips
    // share id and diver_id.
    return (
      sql:
          '''
        SELECT dives.id AS id, CASE
          ${VisibilityBandSql.whenBranches('dives.', waterType: VisibilityBandSql.waterTypeExpr('dives', 'vis_site'))}
          ELSE 'legacy_' || dives.visibility
        END AS bucket
        FROM dives
        LEFT JOIN dive_sites vis_site ON vis_site.id = dives.site_id
        ${VisibilityBandSql.tripJoins('dives')}
        WHERE (
          dives.visibility_meters IS NOT NULL
          OR dives.visibility_min_meters IS NOT NULL
          OR dives.visibility_max_meters IS NOT NULL
          OR (dives.visibility IS NOT NULL AND dives.visibility != '')
        ) $diverFilter ${df.clause}
      ''',
      // Threshold variables come first: they appear before the diver and
      // filter placeholders, and Drift binds positionally.
      params: [...VisibilityBandSql.params(scales), ?diverId, ...df.params],
    );
  }

  /// The dives counted under [bucket] of the visibility chart: a key
  /// `getVisibilityDistribution` emitted.
  Future<List<String>> getVisibilityDiveIds({
    required VisibilityScales scales,
    required String bucket,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) {
    final perDive = _visibilityBucketQuery(
      scales: scales,
      diverId: diverId,
      filter: filter,
    );
    return _diveIds('SELECT id FROM (${perDive.sql}) WHERE bucket = ?', [
      ...perDive.params,
      bucket,
    ]);
  }

  /// The dives counted under one site type: the segment's `key`.
  Future<List<String>> getSiteTypeDiveIds({
    required String siteTypeId,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) {
    final df = _diveFilter(filter, alias: 'd');
    return _diveIds(
      '''
      SELECT d.id AS id FROM dives d
      JOIN site_site_types sst ON sst.site_id = d.site_id
      WHERE sst.site_type_id = ? ${_diverClause(diverId)} ${df.clause}
      ''',
      [siteTypeId, ?diverId, ...df.params],
    );
  }

  /// The dives counted under [gasType] of the gas mix chart: each dive once,
  /// under the gas class of its bottom gas (issue #5510).
  Future<List<String>> getGasMixDiveIds({
    required String gasType,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) {
    final df = _diveFilter(filter, alias: 'd', gas: true);
    return _diveIds(
      '''
      SELECT d.id AS id FROM dives d
      WHERE ${_gasTypeSql('d')} = ? ${_diverClause(diverId)} ${df.clause}
      ''',
      [gasType, ?diverId, ...df.params],
    );
  }

  /// The dives counted under one bar of the Suit Type chart.
  Future<List<String>> getSuitTypeDiveIds({
    required SuitType type,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) {
    final df = _diveFilter(filter, alias: 'd');
    // IS rather than = so a missing thickness or style matches NULL.
    return _diveIds(
      '''
      SELECT DISTINCT d.id AS id FROM dives d
      $_suitJoinsSql
      WHERE su.is_none = ?
        AND su.is_drysuit = ?
        AND su.mm IS ?
        AND su.style IS ?
        ${_diverClause(diverId)} ${df.clause}
      ''',
      [
        type.isNone ? 1 : 0,
        type.isDrysuit ? 1 : 0,
        type.mm,
        type.style,
        ?diverId,
        ...df.params,
      ],
    );
  }

  /// The dives behind each slice of the Solo vs Buddy chart.
  Future<({List<String> solo, List<String> buddy, List<String> notRecorded})>
  getSoloVsBuddyDiveIds({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final df = _diveFilter(filter, alias: 'd');
      final results = await _db
          .customSelect(
            '''
            SELECT d.id AS id, $_soloBuddyColumnsSql
            FROM dives d
            WHERE 1=1 ${_diverClause(diverId)} ${df.clause}
            ''',
            variables: [
              for (final p in [DiveRole.soloId, ?diverId, ...df.params])
                Variable(p),
            ],
          )
          .get();

      final solo = <String>[];
      final buddy = <String>[];
      final notRecorded = <String>[];
      for (final row in results) {
        final key = _focusBuddyKey(
          hasLinked: row.read<bool>('has_linked'),
          text: row.read<String?>('buddy_text'),
          isSolo: row.read<bool>('is_solo'),
        );
        final list = switch (key) {
          'buddy' => buddy,
          'solo' => solo,
          _ => notRecorded,
        };
        list.add(row.read<String>('id'));
      }
      return (solo: solo, buddy: buddy, notRecorded: notRecorded);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get solo vs buddy dive ids',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The dives counted under one depth bucket, by its index in
  /// `DiveStatistics.depthDistribution`.
  Future<List<String>> getDepthBucketDiveIds({
    required int bucket,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) {
    final df = _diveFilter(filter, alias: 'd');
    return _diveIds(
      '''
      SELECT d.id AS id FROM dives d
      WHERE d.max_depth IS NOT NULL ${_diverClause(diverId)} ${df.clause}
        AND $depthBucketSql = ?
      ''',
      [?diverId, ...df.params, bucket],
    );
  }

  /// The dives behind one site's bubble on the Insights map: that site's
  /// dives under [filter].
  Future<List<String>> getSiteMapDiveIds({
    required String siteId,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) {
    final df = _diveFilter(filter, alias: 'd');
    return _diveIds(
      'SELECT d.id AS id FROM dives d '
      'WHERE d.site_id = ? ${_diverClause(diverId)} ${df.clause} '
      'ORDER BY d.dive_date_time DESC',
      [siteId, ?diverId, ...df.params],
    );
  }

  /// The dives under [filter] the Insights map cannot draw: no site, or a
  /// site without usable coordinates.
  Future<List<String>> getOffMapDiveIds({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) {
    final df = _diveFilter(filter, alias: 'd');
    return _diveIds(
      'SELECT d.id AS id FROM dives d '
      'LEFT JOIN dive_sites s ON s.id = d.site_id '
      'WHERE (s.id IS NULL OR NOT (${_siteOnMapSql('s')})) '
      '${_diverClause(diverId)} ${df.clause} '
      'ORDER BY d.dive_date_time DESC',
      [?diverId, ...df.params],
    );
  }

  String _diverClause(String? diverId) =>
      diverId != null ? 'AND d.diver_id = ?' : '';

  Future<List<String>> _diveIds(String sql, List<Object?> params) async {
    try {
      final results = await _db
          .customSelect(sql, variables: [for (final p in params) Variable(p)])
          .get();
      return [for (final row in results) row.read<String>('id')];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get a chart\'s dive ids',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }
}
