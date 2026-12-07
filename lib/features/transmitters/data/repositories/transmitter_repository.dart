import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/cylinder_configs/data/repositories/cylinder_config_repository.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/dive_computer/data/services/transmitter_registry_matcher.dart';
import 'package:submersion/features/dive_log/domain/services/ccr_bailout_timeline.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';
import 'package:submersion/features/transmitters/data/services/bailout_mix_fixer.dart';
import 'package:submersion/features/transmitters/data/services/dive_tank_serials.dart';
import 'package:submersion/features/transmitters/data/services/transmitter_tank_fill.dart';
import 'package:submersion/features/transmitters/domain/entities/transmitter.dart';

/// Thrown when an entry would share a serial (per diver) or a
/// (computer, channel) key with [existing].
class TransmitterConflictException implements Exception {
  final Transmitter existing;
  const TransmitterConflictException(this.existing);

  @override
  String toString() =>
      'TransmitterConflictException: conflicts with ${existing.label}';
}

/// Outcome of [TransmitterRepository.applyToExistingDives].
/// [mixesKept]: dives where a bailout entry changed the role but found no
/// bailout mix to give the tank, so it kept the one it had (issue #3307).
typedef ApplyToExistingResult = ({
  int tanksUpdated,
  int divesUpdated,
  int mixesKept,
});

class TransmitterRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _uuid = const Uuid();

  static const String _entity = 'transmitters';

  /// Watches the configuration cylinders too, since placing a transmitter
  /// on one sets it up (issue #5323).
  Stream<void> watchTransmittersChanges() => _db.tableUpdates(
    TableUpdateQuery.onAllTables([_db.transmitters, _db.cylinderConfigItems]),
  );

  /// Ticks when either the registry or the tanks it is matched against change.
  Stream<void> watchUnassignedChanges() => _db.tableUpdates(
    TableUpdateQuery.onAllTables([
      _db.transmitters,
      _db.diveTanks,
      _db.cylinderConfigItems,
    ]),
  );

  Future<List<Transmitter>> getForDiver(String? diverId) async {
    final query = _db.select(_db.transmitters)
      ..orderBy([(t) => OrderingTerm.asc(t.label.collate(Collate.noCase))]);
    if (diverId != null) {
      query.where((t) => t.diverId.equals(diverId));
    }
    final rows = await query.get();
    final placed = await _placedByDiver();
    return [
      for (final r in sortedByText(rows, (r) => r.label)) _map(r, placed),
    ];
  }

  /// The registry keys behind Transmitter item [equipmentId] (issue #3676),
  /// most recently updated first: usually one serial, or a channel per
  /// computer that reports channels only.
  Future<List<Transmitter>> getForEquipment(String equipmentId) async {
    final rows =
        await (_db.select(_db.transmitters)
              ..where((t) => t.transmitterEquipmentId.equals(equipmentId))
              ..orderBy([
                (t) => OrderingTerm.desc(t.updatedAt),
                (t) => OrderingTerm.asc(t.id),
              ]))
            .get();
    final placed = await _placedByDiver();
    return [for (final r in rows) _map(r, placed)];
  }

  /// Saves the diver's setup of Transmitter item [equipmentId] onto every
  /// key behind it, and marks each configured (issue #3676): role and
  /// cylinder belong to the physical transmitter, not to one key.
  /// [exceptKeyId] is a key the caller has just saved with this setup, so it
  /// is not written, staged and rescanned a second time.
  Future<void> saveSetup(
    String equipmentId, {
    required TankRole role,
    String? cylinderId,
    double? volumeL,
    double? workingPressureBar,
    TankMaterial? material,
    String? presetName,
    String? exceptKeyId,
  }) async {
    for (final key in await getForEquipment(equipmentId)) {
      if (key.id == exceptKeyId) continue;
      await update(
        key.withSetup(
          role: role,
          cylinderId: cylinderId,
          volumeL: volumeL,
          workingPressureBar: workingPressureBar,
          material: material,
          presetName: presetName,
        ),
      );
    }
  }

  Future<Transmitter?> getById(String id) async {
    final row = await (_db.select(
      _db.transmitters,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : _map(row, await _placedByDiver());
  }

  /// The most recently logged [TankRole] among [diverId]'s own dives that
  /// used [equipmentId] as a cylinder, ordered by dive date descending: a
  /// sensible default when a diver links a transmitter to that cylinder
  /// (issue #3367), never a value that overrides a role they already set.
  /// Scoped to the diver: the picker also offers cylinders shared from
  /// another profile, whose dive history is that profile's own and must
  /// never leak into this one's suggestion. Only logged dives count, so a
  /// planned dive never outranks them, and only roles a person or the
  /// registry set: a role the computer read off the transmitter's name
  /// (issue #2595) is an unconfirmed guess, and suggesting it would let
  /// [applyToExistingDives] confirm it on every matching dive. Falls back
  /// to [TankRole.backGas] when no such history exists, matching that
  /// column's own default. An Avelo Hydrotank is passed over: it is a fact
  /// about the dive logged in Avelo mode (issue #4657), not a default for the
  /// cylinder, so the role before it stands.
  Future<TankRole> lastRoleForEquipment(
    String equipmentId, {
    String? diverId,
  }) async {
    final row = await _db
        .customSelect(
          'SELECT dt.tank_role AS tank_role FROM dive_tanks dt '
          'JOIN dives d ON d.id = dt.dive_id '
          'WHERE dt.equipment_id = ? '
          'AND d.is_planned = 0 '
          'AND dt.role_source IS NULL '
          "AND dt.tank_role IS NOT '${TankRole.hydrotank.name}' "
          'AND (? IS NULL OR d.diver_id = ?) '
          'ORDER BY d.dive_date_time DESC LIMIT 1',
          variables: [
            Variable<String>(equipmentId),
            Variable<String>(diverId),
            Variable<String>(diverId),
          ],
          readsFrom: {_db.diveTanks, _db.dives},
        )
        .getSingleOrNull();
    final tankRole = row?.read<String>('tank_role');
    return TankRole.values.firstWhere(
      (e) => e.name == tankRole,
      orElse: () => TankRole.backGas,
    );
  }

  /// The normalised serials of every registry row that names [equipmentId]
  /// as its transmitter gear item (condition phase 3b): the condition engine
  /// keys a transmitter item's gap entries on them. Not the row's
  /// equipmentId, which is the cylinder it feeds.
  Future<Set<String>> getSerialsForEquipment(String equipmentId) async {
    final rows = await (_db.select(
      _db.transmitters,
    )..where((t) => t.transmitterEquipmentId.equals(equipmentId))).get();
    return {
      for (final r in rows) ?normalizeTransmitterSerial(r.transmitterSerial),
    };
  }

  Future<Transmitter> create(Transmitter t) async {
    final normalized = _normalized(
      t,
    ).copyWith(id: t.id.isEmpty ? _uuid.v4() : t.id);
    await _checkConflicts(normalized);
    final now = DateTime.now().millisecondsSinceEpoch;
    await _insertRow(normalized, now);
    SyncEventBus.notifyLocalChange();
    await _rescanAffectedDives([normalized]);
    return normalized.copyWith(
      createdAt: DateTime.fromMillisecondsSinceEpoch(now),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(now),
    );
  }

  /// An unknown-transmitter finding clears itself on the next scan of its
  /// dive, so queue one, in a single batch, for the dives that carry any of
  /// [entries]' keys.
  Future<void> _rescanAffectedDives(Iterable<Transmitter> entries) async {
    final affected = {
      for (final t in entries)
        ...(await _tanksForEntry(t)).map((r) => r.diveId),
    };
    if (affected.isNotEmpty) scheduleQualityScan(affected);
  }

  /// Queues a rescan of the dives each of [transmitterIds] matches, after a
  /// change of owner (issue #2852): which profile's registry knows the
  /// serial decides the unknown-transmitter finding.
  Future<void> rescanDivesForTransmitters(
    Iterable<String> transmitterIds,
  ) async {
    for (final id in transmitterIds.toSet()) {
      final t = await getById(id);
      if (t != null) await _rescanAffectedDives([t]);
    }
  }

  /// Clears every registry link to [equipmentId], as the cylinder an entry
  /// feeds or the transmitter item it is, and stages each changed row. Call
  /// it before the item is deleted: ON DELETE SET NULL would clear the link
  /// too, but moves no clock and stages nothing, so a peer would keep it.
  Future<void> unlinkFromDeletedEquipment(String equipmentId) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      final rows =
          await (_db.select(_db.transmitters)..where(
                (t) =>
                    t.equipmentId.equals(equipmentId) |
                    t.transmitterEquipmentId.equals(equipmentId),
              ))
              .get();
      if (rows.isEmpty) return;
      await (_db.update(
        _db.transmitters,
      )..where((t) => t.equipmentId.equals(equipmentId))).write(
        TransmittersCompanion(
          equipmentId: const Value(null),
          updatedAt: Value(now),
        ),
      );
      await (_db.update(
        _db.transmitters,
      )..where((t) => t.transmitterEquipmentId.equals(equipmentId))).write(
        TransmittersCompanion(
          transmitterEquipmentId: const Value(null),
          updatedAt: Value(now),
        ),
      );
      for (final row in rows) {
        await _syncRepository.markRecordPending(
          entityType: _entity,
          recordId: row.id,
          localUpdatedAt: now,
        );
      }
    });
  }

  /// Before computer [computerId] is deleted (issue #3676): a row keyed only
  /// by its channel on that computer could never match again, so it is
  /// deleted and tombstoned; a row with a serial keeps the serial key and
  /// loses the channel, staged rather than nulled by the FK. The transmitter
  /// item stays, as gear.
  Future<void> detachFromDeletedComputer(String computerId) async {
    final rows = await (_db.select(
      _db.transmitters,
    )..where((t) => t.diveComputerId.equals(computerId))).get();
    if (rows.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final row in rows) {
      if (normalizeTransmitterSerial(row.transmitterSerial) == null) {
        await (_db.delete(
          _db.transmitters,
        )..where((t) => t.id.equals(row.id))).go();
        await _syncRepository.logDeletion(
          entityType: _entity,
          recordId: row.id,
        );
      } else {
        await (_db.update(
          _db.transmitters,
        )..where((t) => t.id.equals(row.id))).write(
          TransmittersCompanion(
            diveComputerId: const Value(null),
            channelIndex: const Value(null),
            updatedAt: Value(now),
          ),
        );
        await _syncRepository.markRecordPending(
          entityType: _entity,
          recordId: row.id,
          localUpdatedAt: now,
        );
      }
    }
    SyncEventBus.notifyLocalChange();
  }

  Future<void> update(Transmitter t) async {
    final normalized = _normalized(t);
    await _checkConflicts(normalized);
    // The dives the entry matched before the edit lose its findings (or
    // gain an unknown-transmitter one) when its key changes, so they are
    // rescanned along with the dives it matches now.
    final previous = await getById(normalized.id);
    final now = DateTime.now().millisecondsSinceEpoch;
    await _writeRow(normalized, now);
    SyncEventBus.notifyLocalChange();
    await _rescanAffectedDives([normalized, ?previous]);
  }

  /// Writes [entry] onto [unclaimed]'s row, replacing the key [entry] edits
  /// if it has one (issue #3367). The row is kept rather than replaced: its
  /// id derives from the serial, so a peer downloading the same serial still
  /// lands on it. Returns the saved key, whose id is [unclaimed]'s only when
  /// the row was taken over.
  ///
  /// One transaction holds the checks, the delete and the write, and reads
  /// the row afresh: one a sync has set up since the clash refuses as a clash
  /// does, and one that is gone or no longer holds the serial has nothing to
  /// take over, so [entry] is saved as it is.
  Future<Transmitter> takeOverKey(
    Transmitter entry,
    Transmitter unclaimed,
  ) async {
    final normalized = _normalized(
      entry,
    ).copyWith(id: entry.id.isEmpty ? _uuid.v4() : entry.id);
    final now = DateTime.now().millisecondsSinceEpoch;
    Transmitter? replaced;
    var saved = normalized;
    await _db.transaction(() async {
      final row = await getById(unclaimed.id);
      final holder =
          row != null &&
              normalizeTransmitterSerial(row.transmitterSerial) ==
                  normalized.transmitterSerial
          ? row
          : null;
      if (holder != null && holder.isConfigured) {
        throw TransmitterConflictException(holder);
      }
      if (holder != null) saved = normalized.copyWith(id: holder.id);
      await _checkConflicts(saved, ignoring: normalized.id);
      replaced = await getById(normalized.id);
      if (holder == null) {
        if (replaced == null) {
          await _insertRow(saved, now);
        } else {
          await _writeRow(saved, now);
        }
        return;
      }
      if (replaced != null) await _deleteRow(normalized.id);
      await _writeRow(saved, now);
    });
    SyncEventBus.notifyLocalChange();
    // The placeholder carried the same serial, so the saved key's dives
    // already include its own; the replaced key's are rescanned as an
    // edit's are.
    await _rescanAffectedDives([saved, ?replaced]);
    return saved;
  }

  /// Removes the key [id], as a deletion of its own in History, as a record
  /// page's Delete is (issue #4527, phase 4); inside an operation already
  /// running (the item's own delete), part of that one.
  Future<void> delete(String id) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.deletedRecord,
    body: () async {
      // Read before the row goes: its dives are rescanned by its key.
      final previous = await getById(id);
      await _deleteRow(id);
      SyncEventBus.notifyLocalChange();
      if (previous != null) await _rescanAffectedDives([previous]);
    },
  );

  /// Queues a rescan of the dives matched by every entry that names
  /// [equipmentId] as its transmitter gear item, after that item's own
  /// serial changed (issue #3367): the gear-serial mismatch finding reads it.
  Future<void> rescanDivesForTransmitterItem(String equipmentId) async {
    final rows = await (_db.select(
      _db.transmitters,
    )..where((t) => t.transmitterEquipmentId.equals(equipmentId))).get();
    await _rescanAffectedDives(rows.map(_map));
  }

  /// The canonical serials of the diver's entries that are not set up
  /// (issue #3676): unconfigured, or naming no cylinder. What the
  /// post-download notice and the data-quality nudge ask about.
  Future<Set<String>> serialsNeedingSetup(String? diverId) async => {
    for (final t in await getForDiver(diverId))
      if (!t.isSetUp) ?normalizeTransmitterSerial(t.transmitterSerial),
  };

  /// The Transmitter item of the entry whose serial is [serial], if any.
  Future<String?> itemIdForSerial(String serial, {String? diverId}) async {
    final wanted = normalizeTransmitterSerial(serial);
    if (wanted == null) return null;
    for (final t in await getForDiver(diverId)) {
      if (normalizeTransmitterSerial(t.transmitterSerial) == wanted &&
          t.transmitterEquipmentId != null) {
        return t.transmitterEquipmentId;
      }
    }
    return null;
  }

  /// How many distinct serials seen on [computerId]'s dives have an entry
  /// that is set up, and how many do not. Set up, not merely registered
  /// (issue #3676): a download now registers every serial it sees.
  Future<({int known, int unassigned})> serialCountsForComputer(
    String computerId, {
    String? diverId,
  }) async {
    final knownSerials = Transmitter.setUpSerials(await getForDiver(diverId));
    final rows = await _db
        .customSelect(
          'SELECT DISTINCT dt.transmitter_serial AS serial '
          'FROM dive_tanks dt JOIN dives d ON d.id = dt.dive_id '
          'WHERE dt.transmitter_serial IS NOT NULL '
          'AND (dt.computer_id = ? OR d.computer_id = ?)',
          variables: [
            Variable<String>(computerId),
            Variable<String>(computerId),
          ],
          readsFrom: {_db.diveTanks, _db.dives},
        )
        .get();
    final seen = <String>{};
    for (final row in rows) {
      final serial = normalizeTransmitterSerial(row.read<String>('serial'));
      if (serial != null) seen.add(serial);
    }
    final known = seen.where(knownSerials.contains).length;
    return (known: known, unassigned: seen.length - known);
  }

  /// The counts [applyToExistingDives] would report, without writing: only
  /// the cylinders the fill would change (issue #4347), so a setup already
  /// applied previews as nothing left to do.
  Future<ApplyToExistingResult> previewApplyToExistingDives(
    Transmitter t, {
    Iterable<String> slotTankIds = const [],
  }) async {
    final changing = [
      for (final row in await _rowsToApply(t, slotTankIds))
        if (transmitterFillFor(row, t) != null) row,
    ];
    return (
      tanksUpdated: changing.length,
      divesUpdated: changing.map((r) => r.diveId).toSet().length,
      mixesKept: 0,
    );
  }

  /// Retroactive fill for the tanks that carry [t]'s key, plus
  /// [slotTankIds]: the serial-less cylinders the diver matched by computer
  /// slot in the apply dialog (issue #4347), which never gain the serial.
  /// What each cylinder gains is [transmitterFillFor]'s. An open-circuit
  /// entry also replaces a name-derived role's 100% O2 default mix (#3307).
  /// One transaction; a failure leaves no half-applied dive.
  Future<ApplyToExistingResult> applyToExistingDives(
    Transmitter t, {
    Iterable<String> slotTankIds = const [],
  }) async {
    final candidates = await _rowsToApply(t, slotTankIds);
    return _fill([for (final row in candidates) (row, t, null)]);
  }

  /// Fills each set-up transmitter onto the tanks of [diveIds] that carry
  /// its serial (issue #4388): the step a file import, resync, re-download
  /// or dive merge runs on its own dives, so a serial the diver has already
  /// set up arrives configured instead of waiting for "Apply to existing
  /// dives". Matched on serial only, within each dive's own diver; a channel
  /// entry is left to that dialog, since a file's tank order need not be the
  /// computer's channel. What each cylinder gains is [transmitterFillFor]'s.
  Future<ApplyToExistingResult> applyToDives(Iterable<String> diveIds) async {
    final serialTanks = await serialTanksOfDives(_db, diveIds);
    if (serialTanks.isEmpty) return _nothingFilled;

    // Only divers with a transmitter they have set up can fill anything.
    final matchers = <String?, TransmitterMatcher>{};
    for (final diverId in {for (final t in serialTanks) t.diverId}) {
      // A transmitter on a configuration's cylinder has no one setup to
      // fill (issue #5323): the configurations come along so its tanks take
      // the one configuration their dive fits instead.
      // The dive's own diver's configurations, as its keys are: with no
      // diver, getAllConfigs would read every diver's.
      final configurations = [
        for (final config in await CylinderConfigRepository().getAllConfigs(
          diverId: diverId,
          includeItems: true,
        ))
          if (config.diverId == diverId) config,
      ];
      final matcher = TransmitterMatcher.fromEntries(
        await _entriesOfDiver(diverId),
        configurations: configurations,
      );
      if (!matcher.isEmpty) matchers[diverId] = matcher;
    }
    if (matchers.isEmpty) return _nothingFilled;

    final entryByTank = <String, Transmitter>{
      for (final t in serialTanks)
        t.tankId: ?matchers[t.diverId]?.match(
          serial: t.serial,
          computerId: null,
          index: 0,
        ),
    };
    // A transmitter on a configuration's cylinder takes the one
    // configuration its dive fits, as on a download (issue #5323).
    final placedByTank = <String, Transmitter>{
      for (final t in serialTanks)
        t.tankId: ?matchers[t.diverId]?.placed(
          serial: t.serial,
          computerId: null,
          index: 0,
        ),
    };
    final diverOfTank = {for (final t in serialTanks) t.tankId: t.diverId};
    final tankIds = [...entryByTank.keys, ...placedByTank.keys];
    final pairs = <(DiveTank, Transmitter, String?)>[];
    final placedRowsByDive = <String, List<DiveTank>>{};
    for (var i = 0; i < tankIds.length; i += 500) {
      final chunk = tankIds.sublist(i, (i + 500).clamp(0, tankIds.length));
      final rows =
          await (_db.select(_db.diveTanks)
                ..where((d) => d.id.isIn(chunk))
                ..orderBy([
                  (d) => OrderingTerm.asc(d.diveId),
                  (d) => OrderingTerm.asc(d.tankOrder),
                ]))
              .get();
      for (final row in rows) {
        if (entryByTank[row.id] case final entry?) {
          pairs.add((row, entry, null));
        } else {
          placedRowsByDive.putIfAbsent(row.diveId, () => []).add(row);
        }
      }
    }
    final modes = await _diveModes(placedRowsByDive.keys);
    for (final MapEntry(key: diveId, value: rows) in placedRowsByDive.entries) {
      final matcher = matchers[diverOfTank[rows.first.id]]!;
      final configuration = matcher.configurationFor({
        for (final row in rows) ?placedByTank[row.id]!.transmitterEquipmentId,
      }, modes[diveId] ?? DiveMode.oc);
      if (configuration == null) continue;
      for (final row in rows) {
        if (configuration.setupFor(placedByTank[row.id]!) case final setup?) {
          // The cylinder's own label names it; an entry's never does.
          pairs.add((row, setup, setup.label));
        }
      }
    }
    return _fill(pairs);
  }

  /// The dive mode of each of [diveIds], chunked under SQLite's variable
  /// limit.
  Future<Map<String, DiveMode>> _diveModes(Iterable<String> diveIds) async {
    final ids = diveIds.toList();
    final modes = <String, DiveMode>{};
    for (var i = 0; i < ids.length; i += 500) {
      final chunk = ids.sublist(i, (i + 500).clamp(0, ids.length));
      final rows =
          await (_db.selectOnly(_db.dives)
                ..addColumns([_db.dives.id, _db.dives.diveMode])
                ..where(_db.dives.id.isIn(chunk)))
              .get();
      for (final row in rows) {
        modes[row.read(_db.dives.id)!] = DiveMode.fromCode(
          row.read(_db.dives.diveMode) ?? DiveMode.oc.code,
        );
      }
    }
    return modes;
  }

  /// [diverId]'s own registry rows; for a dive with no diver, the rows that
  /// name none, rather than every diver's.
  Future<List<Transmitter>> _entriesOfDiver(String? diverId) async {
    if (diverId != null) return getForDiver(diverId);
    final rows = await (_db.select(
      _db.transmitters,
    )..where((t) => t.diverId.isNull())).get();
    final placed = await _placedByDiver();
    return [for (final r in rows) _map(r, placed)];
  }

  /// Whether a cylinder of one of [diverId]'s configurations names
  /// Transmitter item [equipmentId] (issue #5323), so that diver's keys are
  /// set up from the configurations, including one that has no key yet.
  /// Another diver's configuration, on an item shared with them, does not
  /// count: downloads read only the diver's own.
  Future<bool> isOnConfiguration(
    String equipmentId, {
    required String? diverId,
  }) async => (await _placedByDiver())[diverId]?.contains(equipmentId) ?? false;

  /// The Transmitter gear items each diver's configurations name (issue
  /// #5323), keyed by the configuration's diver: a download's matcher loads
  /// only the diver's own configurations, so a key is placed only by those.
  Future<Map<String?, Set<String>>> _placedByDiver() async {
    final rows = await _db
        .customSelect(
          'SELECT DISTINCT c.diver_id AS diver_id, '
          'i.transmitter_equipment_id AS id '
          'FROM cylinder_config_items i '
          'JOIN cylinder_configs c ON c.id = i.config_id '
          'WHERE i.transmitter_equipment_id IS NOT NULL',
          readsFrom: {_db.cylinderConfigItems, _db.cylinderConfigs},
        )
        .get();
    final placed = <String?, Set<String>>{};
    for (final row in rows) {
      placed
          .putIfAbsent(row.read<String?>('diver_id'), () => <String>{})
          .add(row.read<String>('id'));
    }
    return placed;
  }

  static const ApplyToExistingResult _nothingFilled = (
    tanksUpdated: 0,
    divesUpdated: 0,
    mixesKept: 0,
  );

  /// Writes [transmitterFillFor] for each (cylinder, entry, configuration
  /// cylinder's name) triple, in one transaction; a failure leaves no
  /// half-applied dive.
  Future<ApplyToExistingResult> _fill(
    List<(DiveTank, Transmitter, String?)> pairs,
  ) async {
    if (pairs.isEmpty) return _nothingFilled;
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
    final keyed = await _tanksForEntry(t);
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

  Transmitter _normalized(Transmitter t) {
    final serial = normalizeTransmitterSerial(t.transmitterSerial);
    final channelComplete = t.diveComputerId != null && t.channelIndex != null;
    if (serial == null && !channelComplete) {
      throw ArgumentError(
        'A transmitter needs a serial or a dive computer plus channel index',
      );
    }
    return t.copyWith(
      transmitterSerial: serial,
      clearTransmitterSerial: serial == null,
      label: t.label.trim(),
    );
  }

  /// Inserts [t] and stages it, without the checks or notifications, so a
  /// caller can hold it in a transaction.
  Future<void> _insertRow(Transmitter t, int now) async {
    await _db
        .into(_db.transmitters)
        .insert(_companion(t, now: now, createdAt: now));
    await _syncRepository.markRecordPending(
      entityType: _entity,
      recordId: t.id,
      localUpdatedAt: now,
    );
  }

  /// Writes [t] over its stored row and stages it, as [_insertRow] does.
  Future<void> _writeRow(Transmitter t, int now) async {
    await (_db.update(
      _db.transmitters,
    )..where((r) => r.id.equals(t.id))).write(_companion(t, now: now));
    await _syncRepository.markRecordPending(
      entityType: _entity,
      recordId: t.id,
      localUpdatedAt: now,
    );
  }

  /// Deletes row [id] and tombstones it, as [_insertRow] does.
  Future<void> _deleteRow(String id) async {
    await (_db.delete(_db.transmitters)..where((t) => t.id.equals(id))).go();
    await _syncRepository.logDeletion(entityType: _entity, recordId: id);
  }

  Future<void> _checkConflicts(Transmitter t, {String? ignoring}) async {
    final siblings = await getForDiver(t.diverId);
    final serial = normalizeTransmitterSerial(t.transmitterSerial);
    for (final other in siblings) {
      if (other.id == t.id || other.id == ignoring) continue;
      // The sibling may have been stored raw by a sync payload, so compare
      // canonical forms rather than trusting write-time normalization.
      final serialClash =
          serial != null &&
          normalizeTransmitterSerial(other.transmitterSerial) == serial;
      final channelClash =
          t.hasChannel &&
          other.diveComputerId == t.diveComputerId &&
          other.channelIndex == t.channelIndex;
      if (serialClash || channelClash) {
        throw TransmitterConflictException(other);
      }
    }
  }

  TransmittersCompanion _companion(
    Transmitter t, {
    required int now,
    int? createdAt,
  }) => TransmittersCompanion(
    id: Value(t.id),
    diverId: Value(t.diverId),
    transmitterSerial: Value(t.transmitterSerial),
    diveComputerId: Value(t.diveComputerId),
    channelIndex: Value(t.channelIndex),
    label: Value(t.label),
    tankRole: Value(t.role.name),
    volumeL: Value(t.volumeL),
    workingPressureBar: Value(t.workingPressureBar),
    tankMaterial: Value(t.material?.name),
    presetName: Value(t.presetName),
    equipmentId: Value(t.equipmentId),
    transmitterEquipmentId: Value(t.transmitterEquipmentId),
    isConfigured: Value(t.isConfigured),
    createdAt: createdAt != null ? Value(createdAt) : const Value.absent(),
    updatedAt: Value(now),
  );

  Transmitter _map(
    TransmitterRow r, [
    Map<String?, Set<String>> placed = const {},
  ]) => Transmitter(
    id: r.id,
    diverId: r.diverId,
    transmitterSerial: r.transmitterSerial,
    diveComputerId: r.diveComputerId,
    channelIndex: r.channelIndex,
    label: r.label,
    role: TankRole.values.firstWhere(
      (e) => e.name == r.tankRole,
      orElse: () => TankRole.backGas,
    ),
    volumeL: r.volumeL,
    workingPressureBar: r.workingPressureBar,
    material: r.tankMaterial == null
        ? null
        : TankMaterial.values.firstWhere(
            (e) => e.name == r.tankMaterial,
            orElse: () => TankMaterial.aluminum,
          ),
    presetName: r.presetName,
    equipmentId: r.equipmentId,
    transmitterEquipmentId: r.transmitterEquipmentId,
    isConfigured: r.isConfigured,
    onConfiguration:
        placed[r.diverId]?.contains(r.transmitterEquipmentId) ?? false,
    createdAt: DateTime.fromMillisecondsSinceEpoch(r.createdAt),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(r.updatedAt),
  );
}
