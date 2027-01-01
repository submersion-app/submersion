import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_stats_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/core/utils/stream_debounce.dart';
import 'package:submersion/features/equipment/data/repositories/dive_gear_usage_sql.dart';
import 'package:submersion/features/equipment/domain/reports/cost_of_ownership.dart';

/// How much one item was dived: its dives, and when the last one was, as the
/// wall clock flagged UTC.
typedef GearDiveUse = ({int dives, DateTime lastDive});

/// Whole-library usage figures for the equipment reports, one query each, so
/// the Insights sections never read every dive's samples to add up a total.
class EquipmentUsageRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final _log = LoggerService.forClass(EquipmentUsageRepository);

  static const _tickDebounce = Duration(milliseconds: 300);

  /// Fires when a dive, or any link between a dive and gear, changes: a
  /// configuration is one, since it decides which of two transmitters that
  /// share a serial a dive counts for (issue #3367).
  Stream<void> watchChanges() => _db
      .tableUpdates(
        TableUpdateQuery.allOf([
          TableUpdateQuery.onTable(_db.dives),
          TableUpdateQuery.onTable(_db.diveEquipment),
          TableUpdateQuery.onTable(_db.diveTanks),
          TableUpdateQuery.onTable(_db.transmitters),
          TableUpdateQuery.onTable(_db.cylinderConfigs),
          TableUpdateQuery.onTable(_db.cylinderConfigItems),
        ]),
      )
      .debounce(_tickDebounce);

  ({String clause, List<Variable<Object>> variables}) _diverFilter(
    String? diverId,
  ) => diverId == null
      ? (clause: '', variables: const [])
      : (clause: 'AND d.diver_id = ?', variables: [Variable(diverId)]);

  /// Each item's dives and hours among the dives that count toward
  /// statistics. Items with none are absent.
  Future<Map<String, GearUsageTotals>> getUsageTotals({String? diverId}) async {
    try {
      final diver = _diverFilter(diverId);
      final rows = await _db.customSelect('''
        SELECT u.equipment_id AS equipment_id,
               COUNT(*) AS dive_count,
               SUM($diveLengthSql) AS seconds
        FROM ($distinctDiveGearPairsSql) u
        JOIN dives d ON d.id = u.dive_id
        WHERE 1 = 1 ${diver.clause} ${DiveStatsScope.and(alias: 'd')}
        GROUP BY u.equipment_id
        ''', variables: diver.variables).get();
      return {
        for (final row in rows)
          row.read<String>('equipment_id'): GearUsageTotals(
            diveCount: row.read<int>('dive_count'),
            hours: row.read<int>('seconds') / 3600,
          ),
      };
    } catch (e, stackTrace) {
      _log.error(
        'Failed to read gear usage totals',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// When each item was last in the water, as the wall clock flagged UTC.
  /// Items never dived are absent.
  Future<Map<String, DateTime>> getLastDiveDates({String? diverId}) async {
    try {
      final diver = _diverFilter(diverId);
      // stats-scope-exempt: a dive left out of statistics still put the gear
      // in the water, so it counts as use. A planned dive did not.
      final rows = await _db.customSelect('''
        SELECT u.equipment_id AS equipment_id,
               MAX(d.dive_date_time) AS last_ms
        FROM ($distinctDiveGearPairsSql) u
        JOIN dives d ON d.id = u.dive_id
        WHERE d.is_planned = 0 ${diver.clause}
        GROUP BY u.equipment_id
        ''', variables: diver.variables).get();
      return {
        for (final row in rows)
          row.read<String>('equipment_id'): wallClockUtcFromMillis(
            row.read<int>('last_ms'),
          ),
      };
    } catch (e, stackTrace) {
      _log.error(
        'Failed to read last dive dates',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Each item's dives and the last of them, for a list that says how often
  /// gear was used (issue #3326). The same dives as the item page's Dives
  /// row. Items never dived are absent, and so are those not marked [status]
  /// when it is given.
  Future<Map<String, GearDiveUse>> getDiveUse({
    String? diverId,
    EquipmentStatus? status,
  }) async {
    try {
      final diver = _diverFilter(diverId);
      final ofStatus = status == null
          ? ''
          : 'AND u.equipment_id IN '
                '(SELECT id FROM equipment WHERE status = ?)';
      // stats-scope-exempt: a dive left out of statistics still put the gear
      // in the water, so it counts as use. A planned dive did not.
      final rows = await _db
          .customSelect(
            '''
        SELECT u.equipment_id AS equipment_id,
               COUNT(*) AS dive_count,
               MAX(d.dive_date_time) AS last_ms
        FROM ($distinctDiveGearPairsSql) u
        JOIN dives d ON d.id = u.dive_id
        WHERE d.is_planned = 0 ${diver.clause} $ofStatus
        GROUP BY u.equipment_id
        ''',
            variables: [
              ...diver.variables,
              if (status != null) Variable.withString(status.name),
            ],
          )
          .get();
      return {
        for (final row in rows)
          row.read<String>('equipment_id'): (
            dives: row.read<int>('dive_count'),
            lastDive: wallClockUtcFromMillis(row.read<int>('last_ms')),
          ),
      };
    } catch (e, stackTrace) {
      _log.error('Failed to read gear use', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// The diver's dives that count toward statistics.
  Future<int> getStatsDiveCount({String? diverId}) async {
    try {
      final diver = _diverFilter(diverId);
      final row = await _db.customSelect('''
        SELECT COUNT(*) AS total
        FROM dives d
        WHERE 1 = 1 ${diver.clause} ${DiveStatsScope.and(alias: 'd')}
        ''', variables: diver.variables).getSingle();
      return row.read<int>('total');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to count statistics dives',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }
}
