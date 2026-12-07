part of 'insights_repository.dart';

/// Dive focus factor rows (issue #1611), kept beside the repository so the
/// main file does not grow further; a part shares its scope helpers.
extension InsightsRepositoryFocus on InsightsRepository {
  /// One row of Dive focus factors per in-scope dive (issue #1611).
  ///
  /// Scoped like every descriptive aggregate. The comparison baseline is
  /// narrowed further by the caller to the dives that have the ranked
  /// metric, so a gas-excluded dive drops out there, not here.
  Future<List<FocusFactorRow>> getFocusFactorRows({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
    required VisibilityScales visibilityScales,
  }) async {
    try {
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final df = _diveFilter(filter, alias: 'd');
      // Drift binds positionally: the visibility thresholds and the Solo
      // role id sit in the SELECT list, ahead of the WHERE placeholders.
      final params = [
        ...VisibilityBandSql.params(visibilityScales),
        DiveRole.soloId,
        ?diverId,
        ...df.params,
      ];

      final results = await _db.customSelect('''
        SELECT
          d.id,
          d.dive_date_time,
          ${diveStartMillisSql('d')} AS start_ms,
          ${diveExitMillisSql('d')} AS exit_ms,
          s.latitude AS site_latitude,
          s.longitude AS site_longitude,
          d.max_depth,
          d.avg_depth,
          ${measuredRuntimeSecondsSql('d')} / 60.0 AS duration_minutes,
          d.water_temp,
          CASE
            ${VisibilityBandSql.whenBranches('d.', waterType: VisibilityBandSql.waterTypeExpr('d', 's'))}
            ELSE 'legacy_' || NULLIF(d.visibility, '')
          END AS visibility_key,
          NULLIF(d.current_strength, '') AS current_strength,
          ${VisibilityBandSql.waterTypeExpr('d', 's')} AS water_type,
          COALESCE(
            NULLIF(d.entry_method, ''),
            ${singleSiteEntryMethodSql('s.entry_method')}
          ) AS entry_method,
          d.site_id,
          s.name AS site_name,
          (SELECT GROUP_CONCAT(ddt.dive_type_id, char(31))
            FROM dive_dive_types ddt WHERE ddt.dive_id = d.id) AS dive_types,
          (SELECT CASE
              WHEN COUNT(*) = 0 THEN NULL
              WHEN MAX(t.he_percent) > 0 THEN 'trimix'
              WHEN MAX(t.o2_percent) > 21.5 THEN 'nitrox'
              ELSE 'air'
            END
            FROM dive_tanks t WHERE t.dive_id = d.id
              AND ${breathingTankSql('t')}) AS gas_class,
          (SELECT t.volume FROM dive_tanks t WHERE t.dive_id = d.id
            AND ${breathingTankSql('t')}
            ORDER BY t.tank_order LIMIT 1) AS first_tank_volume,
          ${recordedWeightKgSql('d')} AS weight_amount,
          (SELECT CASE
              WHEN e.type = 'drysuit' THEN 'drysuit'
              ELSE 'wetsuit:' || COALESCE(ea.value_num, '') || ':'
                || COALESCE(TRIM(es.value_text), '')
            END
            FROM dive_equipment de
            JOIN equipment e ON e.id = de.equipment_id
              AND e.type IN ('wetsuit', 'drysuit')
            $_suitAttributeJoinsSql
            WHERE de.dive_id = d.id
            -- One suit names the dive: a drysuit, else the thickest wetsuit,
            -- preferring one that records its style.
            ORDER BY e.type = 'drysuit' DESC,
              ea.value_num IS NULL, ea.value_num DESC,
              es.value_text IS NULL, TRIM(es.value_text)
            LIMIT 1) AS suit_key,
          EXISTS (SELECT 1 FROM dive_buddies db
            WHERE db.dive_id = d.id AND ${buddyLinkCountsSql('db')})
            AS has_linked_buddy,
          NULLIF(TRIM(d.buddy), '') AS buddy_text,
          COALESCE(d.diver_role = ?, 0) AS is_solo
        FROM dives d
        LEFT JOIN dive_sites s ON s.id = d.site_id
        WHERE 1 = 1 $diverFilter ${df.clause}
        ORDER BY d.dive_date_time
        ''', variables: params.map((p) => Variable(p)).toList()).get();

      DateTime? wallClock(int? ms) => ms == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
      final classifier = TimeOfDayClassifier();

      return [
        for (final row in results)
          FocusFactorRow(
            diveId: row.read<String>('id'),
            dateTime: wallClock(row.read<int>('dive_date_time'))!,
            timeOfDay: classifier
                .classify(
                  entry: wallClock(row.read<int>('start_ms'))!,
                  exit: wallClock(row.read<int?>('exit_ms')),
                  latitude: row.read<double?>('site_latitude'),
                  longitude: row.read<double?>('site_longitude'),
                )
                .bucket,
            maxDepth: row.read<double?>('max_depth'),
            avgDepth: row.read<double?>('avg_depth'),
            durationMinutes: row.read<double?>('duration_minutes'),
            waterTemp: row.read<double?>('water_temp'),
            visibilityKey: row.read<String?>('visibility_key'),
            currentStrength: row.read<String?>('current_strength'),
            waterType: row.read<String?>('water_type'),
            entryMethod: row.read<String?>('entry_method'),
            siteId: row.read<String?>('site_id'),
            siteName: row.read<String?>('site_name'),
            // Unit separator: a dive type id never contains it.
            diveTypes:
                row.read<String?>('dive_types')?.split('\u001f') ?? const [],
            gasClass: row.read<String?>('gas_class'),
            firstTankVolume: row.read<double?>('first_tank_volume'),
            weight: row.read<double?>('weight_amount'),
            suitKey: _focusSuitKey(row.read<String?>('suit_key')),
            buddyKey: _focusBuddyKey(
              hasLinked: row.read<bool>('has_linked_buddy'),
              text: row.read<String?>('buddy_text'),
              isSolo: row.read<bool>('is_solo'),
            ),
          ),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dive focus factor rows',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }
}

/// The canonical [SuitType.key] for the suit the query picked: SQLite
/// renders a REAL as "5.0", and the key reads "5" like the chart's label.
String? _focusSuitKey(String? raw) {
  if (raw == null) return null;
  return SuitType.fromKey(raw)?.key ?? raw;
}

/// The same rule `getSoloVsBuddyCount` applies, per dive.
String? _focusBuddyKey({
  required bool hasLinked,
  required String? text,
  required bool isSolo,
}) {
  if (hasLinked || LegacyNameParser.parse(text).isNotEmpty) return 'buddy';
  return isSolo ? 'solo' : null;
}
