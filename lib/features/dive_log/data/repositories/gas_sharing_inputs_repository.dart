import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_repository.dart';
import 'package:submersion/features/dive_log/domain/services/gas_sharing_detector.dart';

/// Another diver profile's copy of a dive: the dive a buddy logged at the
/// same time.
class GasSharingCompanion {
  const GasSharingCompanion({
    required this.diveId,
    required this.startOffsetSeconds,
    required this.revision,
  });

  final String diveId;

  /// How long after the diver's own dive the companion started, by the two
  /// computers' clocks. Negative when it started first.
  final int startOffsetSeconds;

  /// Changes whenever the companion dive is written. Compare it only for
  /// equality.
  final String revision;
}

/// Reads what the gas sharing rule of the safety review needs of two dives
/// (issue #5709).
class GasSharingInputsRepository {
  GasSharingInputsRepository({
    AppDatabase? db,
    DiveRepository? diveRepository,
    TankPressureRepository? tankPressureRepository,
  }) : _dbOverride = db,
       _dives = diveRepository ?? DiveRepository(),
       _tankPressures = tankPressureRepository ?? TankPressureRepository();

  final AppDatabase? _dbOverride;
  final DiveRepository _dives;
  final TankPressureRepository _tankPressures;

  // Lazy, so a restore that swaps the database is picked up.
  AppDatabase get _db => _dbOverride ?? DatabaseService.instance.database;

  /// Two computers on one dive start within moments of each other; a buddy
  /// who entered ten minutes later was on another dive.
  static const int maxStartDifferenceMs = 10 * 60 * 1000;

  /// The open-circuit dive another profile logged at the time of [diveId],
  /// or null. With several, the one that started nearest; the id breaks a
  /// tie so two devices pick the same dive.
  Future<GasSharingCompanion?> findCompanion(String diveId) async {
    final row = await _db
        .customSelect(
          'SELECT o.id AS id, o.updated_at AS updated_at, '
          'COALESCE(o.entry_time, o.dive_date_time) '
          '- COALESCE(d.entry_time, d.dive_date_time) AS offset_ms '
          'FROM dives d JOIN dives o ON o.id != d.id '
          'AND o.diver_id IS NOT NULL AND o.diver_id != d.diver_id '
          "AND o.dive_mode = 'oc' AND o.is_planned = 0 AND o.is_draft = 0 "
          'AND COALESCE(o.entry_time, o.dive_date_time) BETWEEN '
          'COALESCE(d.entry_time, d.dive_date_time) - ?2 AND '
          'COALESCE(d.entry_time, d.dive_date_time) + ?2 '
          "WHERE d.id = ?1 AND d.diver_id IS NOT NULL AND d.dive_mode = 'oc' "
          'ORDER BY ABS(offset_ms), o.id LIMIT 1',
          variables: [
            Variable.withString(diveId),
            Variable.withInt(maxStartDifferenceMs),
          ],
          readsFrom: {_db.dives},
        )
        .getSingleOrNull();
    if (row == null) return null;
    final id = row.read<String>('id');
    return GasSharingCompanion(
      diveId: id,
      startOffsetSeconds: (row.read<int>('offset_ms') / 1000).round(),
      revision: '$id@${row.read<int>('updated_at')}',
    );
  }

  /// The depth profile and the pressure series of [diveId], or null when the
  /// dive cannot be judged: no profile, no pressure series, or more than one
  /// cylinder with a series, where a flat cylinder is a gas switch and not a
  /// share.
  Future<GasSharingSeries?> loadSeries(String diveId) async {
    final byTank = await _tankPressures.getTankPressuresForDive(diveId);
    if (byTank.length != 1) return null;
    final profile = await _dives.getDiveProfile(diveId);
    if (profile.isEmpty) return null;
    return GasSharingSeries(
      depths: [for (final p in profile) (t: p.timestamp, value: p.depth)],
      pressures: [
        for (final p in byTank.values.single)
          (t: p.timestamp, value: p.pressure),
      ],
    );
  }
}
