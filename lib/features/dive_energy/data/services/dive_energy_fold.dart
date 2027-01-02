import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_energy/data/repositories/dive_energy_repository.dart';
import 'package:submersion/features/dive_energy/domain/entities/dive_energy_record.dart';

/// Carries active energy through a combine of dives done one after another,
/// and back when that is undone.
///
/// Energy accumulates, so the combined dive has the sum of its segments, as
/// it has for the OTU dose. An estimate alone is not carried: it is made
/// again for the whole dive when that is saved to Apple Health.
class DiveEnergyFold {
  DiveEnergyFold(this._db);

  final AppDatabase _db;

  static const _uuid = Uuid();

  /// Every energy candidate of [diveIds], for an undo to restore verbatim.
  static Future<List<DiveEnergyRecordRow>> read(
    AppDatabase db,
    List<String> diveIds,
  ) => (db.select(
    db.diveEnergyRecords,
  )..where((t) => t.diveId.isIn(diveIds))).get();

  /// Gives [toDiveId] the energy of [segmentIds], earliest first, from their
  /// captured [rows].
  ///
  /// A device's or an app's value and the diver's own correction are kept
  /// apart, as they are on one dive: the first still marks energy Health
  /// already has, and clearing the second reveals it.
  Future<void> carry({
    required List<DiveEnergyRecordRow> rows,
    required List<String> segmentIds,
    required String toDiveId,
    required int now,
  }) async {
    final segments = [
      for (final id in segmentIds)
        [
          for (final r in rows)
            if (r.diveId == id) r,
        ]..sort(DiveEnergyRepository.compareRows),
    ];
    final recorded = [
      for (final s in segments) s.where((r) => !_isManual(r)).firstOrNull,
    ].nonNulls.toList();
    final corrected = [for (final s in segments) s.firstOrNull].nonNulls;
    if (recorded.any((r) => !_isEstimate(r))) {
      await _write(
        recorded,
        from: recorded.firstWhere((r) => !_isEstimate(r)),
        toDiveId: toDiveId,
        now: now,
      );
    }
    if (corrected.any(_isManual)) {
      await _write(
        corrected.toList(),
        from: corrected.firstWhere(_isManual),
        toDiveId: toDiveId,
        now: now,
      );
    }
  }

  /// One candidate for [toDiveId] with the energy of [parts], described as
  /// [from] is.
  Future<void> _write(
    List<DiveEnergyRecordRow> parts, {
    required DiveEnergyRecordRow from,
    required String toDiveId,
    required int now,
  }) => _db
      .into(_db.diveEnergyRecords)
      .insert(
        from
            .toCompanion(false)
            .copyWith(
              id: Value(_uuid.v4()),
              diveId: Value(toDiveId),
              activeKilocalories: Value(
                parts.fold(0, (sum, r) => sum + r.activeKilocalories),
              ),
              updatedAt: Value(now),
            ),
      );

  static bool _isManual(DiveEnergyRecordRow r) =>
      r.provenance == DiveEnergyProvenance.manual.name;

  static bool _isEstimate(DiveEnergyRecordRow r) =>
      r.provenance == DiveEnergyProvenance.estimated.name;
}
