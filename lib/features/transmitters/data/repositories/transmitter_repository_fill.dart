part of 'transmitter_repository.dart';

/// The cylinder fills behind [TransmitterRepository.applyToExistingDives]
/// and [TransmitterRepository.applyToDives], kept apart so the repository
/// stays under the file size limit.
extension _TransmitterFill on TransmitterRepository {
  /// Writes [transmitterFillFor] for each (cylinder, entry, configuration
  /// cylinder's name) triple, in one transaction; a failure leaves no
  /// half-applied dive.
  Future<ApplyToExistingResult> _fill(
    List<(DiveTank, Transmitter, String?)> pairs,
  ) async {
    if (pairs.isEmpty) return TransmitterRepository._nothingFilled;
    final now = DateTime.now().millisecondsSinceEpoch;
    final touchedDives = <String>{};
    var tanks = 0;
    final mixesKeptDives = <String>{};
    final mixFixer = BailoutMixFixer();
    await _db.transaction(() async {
      for (final (row, t, cylinderName) in pairs) {
        final companion = transmitterFillFor(
          row,
          t,
          cylinderName: cylinderName,
        );
        if (companion == null) continue;
        // An open-circuit entry (bailout, deco, stage) also replaces the
        // importer's 100% O2 default with that gas's own mix, before the role
        // write below (#3307).
        if (isNameDerivedRole(row) && !isLoopTankRole(t.role.name)) {
          if (!await mixFixer.fix(row)) mixesKeptDives.add(row.diveId);
        }
        await (_db.update(
          _db.diveTanks,
        )..where((d) => d.id.equals(row.id))).write(companion);
        await _syncRepository.markRecordPending(
          entityType: 'diveTanks',
          recordId: row.id,
          localUpdatedAt: now,
        );
        touchedDives.add(row.diveId);
        tanks++;
      }
    });
    if (tanks > 0) {
      SyncEventBus.notifyLocalChange();
      // The scan create/update queued ran on the roles before this apply,
      // so a finding about a role it just fixed would stay open (#3307).
      scheduleQualityScan(touchedDives);
    }
    return (
      tanksUpdated: tanks,
      divesUpdated: touchedDives.length,
      mixesKept: mixesKeptDives.length,
    );
  }

  /// [t]'s key matches plus the [slotTankIds] still without a serial, each
  /// cylinder once. A slot id that gained a serial since the dialog read it
  /// is no longer the diver's pick to make.
  Future<List<DiveTank>> _rowsToApply(
    Transmitter t,
    Iterable<String> slotTankIds,
  ) async {
    // A transmitter on a configuration's cylinder moves between cylinders
    // (issue #5323): it has no one setup to write onto every dive.
    final placed = (await _placedByDiver())[t.diverId] ?? const <String>{};
    if (placed.contains(t.transmitterEquipmentId)) {
      return const [];
    }
    final keyed = await _ofOwnDives(t, await _tanksForEntry(t));
    final seen = {for (final r in keyed) r.id};
    final wanted = slotTankIds.where((id) => !seen.contains(id)).toSet();
    if (wanted.isEmpty) return keyed;
    final slotRows = await (_db.select(
      _db.diveTanks,
    )..where((d) => d.id.isIn(wanted))).get();
    return [
      ...keyed,
      for (final r in slotRows)
        if (normalizeTransmitterSerial(r.transmitterSerial) == null) r,
    ];
  }

  /// Those of [rows] not on another diver's dive: a setup belongs to one
  /// profile, and a buddy's log can hold the same serial or computer (issue
  /// #3367). A dive or an entry that names no diver is no other profile's.
  Future<List<DiveTank>> _ofOwnDives(Transmitter t, List<DiveTank> rows) async {
    final diverId = t.diverId;
    if (diverId == null || rows.isEmpty) return rows;
    final others =
        await (_db.selectOnly(_db.dives)
              ..addColumns([_db.dives.id])
              ..where(_db.dives.diverId.equals(diverId).not()))
            .map((r) => r.read(_db.dives.id)!)
            .get();
    final foreign = others.toSet();
    return [
      for (final r in rows)
        if (!foreign.contains(r.diveId)) r,
    ];
  }

  /// Every cylinder [t]'s key matches, on any diver's dive: a rescan after a
  /// key changes owner also has to reach the previous owner's dives.
  Future<List<DiveTank>> _tanksForEntry(Transmitter t) async {
    // Canonical on both sides: an entry can arrive unnormalized through a
    // sync payload even though local writes normalize on the way in.
    final wanted = normalizeTransmitterSerial(t.transmitterSerial);
    if (wanted != null) {
      final rows = await (_db.select(
        _db.diveTanks,
      )..where((d) => d.transmitterSerial.isNotNull())).get();
      return rows
          .where(
            (r) => normalizeTransmitterSerial(r.transmitterSerial) == wanted,
          )
          .toList();
    }
    if (!t.hasChannel) return const [];
    final rows = await _db
        .customSelect(
          'SELECT dt.id AS id FROM dive_tanks dt '
          'JOIN dives d ON d.id = dt.dive_id '
          'WHERE (dt.computer_id = ? OR d.computer_id = ?) '
          'AND COALESCE(dt.source_tank_index, dt.tank_order) = ? '
          // A channel is a download's parsed index. A cylinder a file brought
          // in has neither that index nor a computer of its own, and its
          // order is only its place in the file (#4347), so it never
          // matches. A download from before source indices keeps its order.
          'AND NOT (dt.source_tank_index IS NULL '
          'AND dt.computer_id IS NULL '
          'AND EXISTS (SELECT 1 FROM dive_data_sources s '
          'WHERE s.dive_id = d.id AND s.is_primary = 1 '
          'AND s.source_file_format IS NOT NULL))',
          variables: [
            Variable<String>(t.diveComputerId),
            Variable<String>(t.diveComputerId),
            Variable<int>(t.channelIndex),
          ],
          readsFrom: {_db.diveTanks, _db.dives},
        )
        .get();
    final ids = rows.map((r) => r.read<String>('id')).toList();
    if (ids.isEmpty) return const [];
    return (_db.select(_db.diveTanks)..where((d) => d.id.isIn(ids))).get();
  }
}
