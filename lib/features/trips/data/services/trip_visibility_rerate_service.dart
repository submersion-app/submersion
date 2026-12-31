import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/domain/visibility/visibility_range.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/trips/data/repositories/trip_row_mapper.dart';
import 'package:submersion/features/trips/data/side_trip_sql.dart';
import 'package:submersion/features/trips/domain/services/trip_visibility_rerate.dart';

/// Reads and writes the re-ratings a trip's visibility scale change offers
/// (issue #5543).
class TripVisibilityReRateService {
  TripVisibilityReRateService({AppDatabase? db, DiveRepository? dives})
    : _dbOverride = db,
      _dives = dives ?? DiveRepository();

  final AppDatabase? _dbOverride;
  final DiveRepository _dives;

  AppDatabase get _db => _dbOverride ?? DatabaseService.instance.database;

  /// The re-ratings for [tripId]'s change from [oldTripScale] to
  /// [newTripScale], over the dives that read on the trip's scale: its own,
  /// and those of its valid side trips that set no scale of their own.
  ///
  /// Only [activeDiverId]'s dives, and ownerless ones (from before
  /// profiles), are offered: a shared trip's scale relabels every diver's
  /// dives, but only the diver who owns a dive rewrites its metres. A null
  /// [activeDiverId] (no profiles) offers every dive. A dive with a measured
  /// distance has no chip to re-rate and is never read.
  Future<List<ReRateMove>> candidates({
    required String tripId,
    required String? activeDiverId,
    required VisibilityScales diverScales,
    required VisibilityScale? oldTripScale,
    required VisibilityScale? newTripScale,
  }) async {
    final tripIds = [tripId, ...await _inheritingSideTrips(tripId)];
    final marks = List.filled(tripIds.length, '?').join(', ');
    final rows = await _db
        .customSelect(
          'SELECT d.id, d.water_type AS own, s.water_type AS site, '
          'd.visibility_min_meters AS min_m, '
          'd.visibility_max_meters AS max_m '
          'FROM dives d LEFT JOIN dive_sites s ON s.id = d.site_id '
          'WHERE d.trip_id IN ($marks) '
          'AND d.visibility_meters IS NULL '
          'AND (d.visibility_min_meters IS NOT NULL '
          'OR d.visibility_max_meters IS NOT NULL)'
          '${activeDiverId == null ? '' : ' AND (d.diver_id = ? OR d.diver_id IS NULL)'}',
          variables: [
            for (final id in tripIds) Variable.withString(id),
            if (activeDiverId != null) Variable.withString(activeDiverId),
          ],
          readsFrom: {_db.dives, _db.diveSites},
        )
        .get();
    final byName = WaterType.values.asNameMap();
    return reRateMoves(
      dives: [
        for (final row in rows)
          (
            diveId: row.read<String>('id'),
            waterType:
                byName[row.read<String?>('own')] ??
                byName[row.read<String?>('site')],
            range: VisibilityRange(
              minM: row.read<double?>('min_m'),
              maxM: row.read<double?>('max_m'),
            ),
          ),
      ],
      diverScales: diverScales,
      oldTripScale: oldTripScale,
      newTripScale: newTripScale,
    );
  }

  /// Writes each of [moves]' new ranges, one write per range, through the
  /// dive repository so every dive is marked for sync as any edit is. The
  /// writes are one change log operation, so one undo takes the whole
  /// re-rate back.
  Future<void> apply(List<ReRateMove> moves) async {
    final byRange = <VisibilityRange, List<String>>{};
    for (final m in moves) {
      (byRange[m.to] ??= []).add(m.diveId);
    }
    if (byRange.isEmpty) return;
    await ChangeLogScope.bulk(
      _db,
      label: ChangeLogLabels.visibilityReRate,
      body: () async {
        for (final MapEntry(key: range, value: ids) in byRange.entries) {
          await _dives.bulkUpdateFields(
            ids,
            DivesCompanion(
              visibilityMinMeters: Value(range.minM),
              visibilityMaxMeters: Value(range.maxM),
            ),
          );
        }
      },
    );
  }

  /// [tripId]'s valid side trips with no usable scale of their own, which
  /// read on [tripId]'s.
  Future<List<String>> _inheritingSideTrips(String tripId) async {
    final rows = await _db
        .customSelect(
          'SELECT * FROM trips WHERE id IN (${sideTripIdsSql('?1')})',
          variables: [Variable.withString(tripId)],
          readsFrom: {_db.trips},
        )
        .get();
    return [
      for (final row in rows)
        if (tripFromData(row.data) case final t when t.visibilityScale == null)
          t.id,
    ];
  }
}
