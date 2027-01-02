import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_energy/domain/entities/dive_energy_record.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart'
    as domain;

/// The active energy that leaves a dive with its Apple Watch recording, when
/// that is split off or removed.
///
/// A combine moves a watch dive's imported energy onto the dive it joins,
/// where it marks the dive as one Apple Health already has. It goes along, so
/// that it still does for the dive the recording is on.
///
/// Only the device the workout was imported on has the energy. When another
/// device takes the recording off, the energy stays, and `readDiveExportFacts`
/// stops counting it.
class DepartingWatchEnergy {
  const DepartingWatchEnergy(
    this._db, {
    required DiveDataSourcesData leaving,
    required List<DiveDataSourcesData> sources,
  }) : _leaving = leaving,
       _sources = sources;

  final AppDatabase _db;
  final DiveDataSourcesData _leaving;

  /// Every source of the dive, the leaving one included.
  final List<DiveDataSourcesData> _sources;

  /// Gives the energy to [diveId], the dive the recording moves to. Rewritten
  /// in place, so a revert from History can move it back.
  Future<void> moveTo(String diveId) async {
    if (!await _leaves()) return;
    await (_db.update(_db.diveEnergyRecords)..where(_isImported)).write(
      DiveEnergyRecordsCompanion(diveId: Value(diveId)),
    );
  }

  /// Deletes the energy, along with the recording.
  Future<void> delete() async {
    if (!await _leaves()) return;
    await (_db.delete(_db.diveEnergyRecords)..where(_isImported)).go();
  }

  Expression<bool> _isImported($DiveEnergyRecordsTable t) =>
      t.diveId.equals(_leaving.diveId) &
      t.provenance.equals(DiveEnergyProvenance.imported.name);

  /// Whether the leaving source is an Apple Watch's, and the dive's last one.
  /// Energy is not tied to one source, so while another watch recording
  /// stays, so does the energy: Health has that dive either way.
  Future<bool> _leaves() async {
    final computerIds = {for (final s in _sources) ?s.computerId};
    final watches =
        await (_db.select(_db.diveComputers)..where(
              (c) =>
                  c.id.isIn(computerIds) &
                  c.manufacturer.equals(
                    domain.DiveComputer.appleWatchManufacturer,
                  ) &
                  c.model.equals(domain.DiveComputer.appleWatchModel),
            ))
            .map((c) => c.id)
            .get();
    // With its computer deleted, a recording is known by the name it kept.
    bool isWatch(DiveDataSourcesData s) => s.computerId == null
        ? domain.DiveComputer.appleWatchNames.contains(s.computerModel)
        : watches.contains(s.computerId);
    return isWatch(_leaving) &&
        !_sources.any((s) => s.id != _leaving.id && isWatch(s));
  }
}
