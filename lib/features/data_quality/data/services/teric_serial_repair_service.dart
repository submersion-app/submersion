import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_computer_gear_identity.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/change_log/data/services/change_log_operation_undo.dart';
import 'package:submersion/features/change_log/data/services/change_log_revert_service.dart';
import 'package:submersion/features/data_quality/data/repositories/quality_findings_repository.dart';
import 'package:submersion/features/data_quality/data/services/duplicate_cylinder_service.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/data/services/derived_metrics_scheduler.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/services/equipment_item_fold.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';
import 'package:submersion/features/transmitters/data/repositories/transmitter_repository.dart';
import 'package:submersion/features/transmitters/data/services/transmitter_auto_registrar.dart';
import 'package:submersion/features/transmitters/data/services/transmitter_key_adoption.dart';
import 'package:submersion/features/transmitters/domain/entities/transmitter.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

const _log = LoggerService('TericSerialRepairService');

/// The detector whose findings this repair answers.
const String tericSerialOrderDetectorId = 'teric_serial_order';

/// What correcting the Teric serials did, for its summary and its Undo.
class TericSerialRepairResult {
  const TericSerialRepairResult({
    this.correctedDives = 0,
    this.rekeyedEntries = 0,
    this.conflicts = 0,
    this.mergedDives = 0,
    this.skippedMixes = 0,
    this.failedMerges = 0,
    this.operationIds = const [],
    this.diveIds = const [],
  });

  /// Dives at least one of whose cylinders now carries the corrected serial.
  final int correctedDives;

  /// Registry entries that now go by the corrected serial: re-keyed, folded
  /// into the downloaded entry they took over, or a reversed placeholder
  /// removed because the corrected serial has an entry.
  final int rekeyedEntries;

  /// Reversed entries left as they were, theirs to sort out on the
  /// Transmitters page: the diver has set up another entry for the corrected
  /// serial, or another download still reads a transmitter labelled with the
  /// reversed one.
  final int conflicts;

  /// Dives where two cylinders turned out to be one and were merged.
  final int mergedDives;

  /// Cylinder groups left unmerged because their gases disagree: their twin
  /// finding asks the diver which gas it held.
  final int skippedMixes;

  /// Dives whose cylinders could not be merged: their twin finding stays.
  final int failedMerges;

  /// The change log operations the run filed under, in order. Undo reverts
  /// them last first ([undoTericSerialRepair]).
  final List<String> operationIds;

  /// Every dive the run changed, to rescan after an Undo.
  final List<String> diveIds;
}

/// Reverts everything [result] did: the merges, then the serials, entries
/// and items. True when every operation came back whole.
Future<bool> undoTericSerialRepair(
  TericSerialRepairResult result, {
  ChangeLogRevertService? revert,
}) async {
  var whole = true;
  for (final id in result.operationIds.reversed) {
    whole = await undoChangeLogOperation(id, revert: revert) && whole;
  }
  return whole;
}

/// Corrects the transmitter serials a Shearwater Teric stored reversed, on
/// the dives the Teric serial check flagged that the inbox shows (issue
/// #5782):
///
/// 1. Each flagged cylinder takes the serial printed on its transmitter,
///    unless it was edited since the scan.
/// 2. Each registry entry for a reversed serial goes by the corrected one,
///    as an edit of its serial on the Transmitters page would: it takes over
///    a downloaded entry the diver never set up, and its own transmitter
///    item takes the serial too. A reversed entry the diver never set up is
///    removed when the corrected serial already has one; one they did set up
///    is a conflict, left for them. So is an entry whose serial another
///    download still reads: that may be a real transmitter with that label,
///    and the entries of pairs that undo each other across dives. A planned
///    dive's cylinder copied the entry's serial, so it follows the entry.
/// 3. Cylinders that now share a serial on a dive merge, as Remove duplicate
///    cylinders would. Rows on different gases stay, for the diver to say
///    which gas it held.
///
/// Steps 1 and 2 are one change log operation, step 3 another (the merge
/// opens its own so the pressure series it moves are recorded), and
/// [undoTericSerialRepair] reverts both.
class TericSerialRepairService {
  /// [nameFor] names a placeholder entry and item for a serial; pass the
  /// one downloads use (the app's language), so a placeholder name is
  /// recognised and follows the corrected serial.
  factory TericSerialRepairService({
    AppDatabase? database,
    QualityFindingsRepository? findings,
    TransmitterRepository? transmitters,
    EquipmentRepository? equipment,
    DuplicateCylinderService? duplicates,
    String Function(String serial)? nameFor,
  }) {
    final resolvedFindings = findings ?? QualityFindingsRepository();
    return TericSerialRepairService._(
      database: database,
      findings: resolvedFindings,
      transmitters: transmitters ?? TransmitterRepository(),
      equipment: equipment ?? EquipmentRepository(),
      duplicates:
          duplicates ??
          DuplicateCylinderService(
            database: database,
            findings: resolvedFindings,
          ),
      nameFor:
          nameFor ??
          ((serial) => l10nForLocaleTag('system').transmitters_serial(serial)),
    );
  }

  TericSerialRepairService._({
    required AppDatabase? database,
    required QualityFindingsRepository findings,
    required TransmitterRepository transmitters,
    required EquipmentRepository equipment,
    required DuplicateCylinderService duplicates,
    required String Function(String serial) nameFor,
  }) : _database = database,
       _findings = findings,
       _transmitters = transmitters,
       _equipment = equipment,
       _duplicates = duplicates,
       _nameFor = nameFor;

  final AppDatabase? _database;
  final QualityFindingsRepository _findings;
  final TransmitterRepository _transmitters;
  final EquipmentRepository _equipment;
  final DuplicateCylinderService _duplicates;
  final String Function(String serial) _nameFor;

  AppDatabase get _db => _database ?? DatabaseService.instance.database;

  /// Answers the open Teric serial findings the inbox shows: those on
  /// [diverId]'s dives, every diver's when null, and only on [diveIds] when
  /// the inbox is scoped to them. Each profile acts on its own dives alone
  /// (issue #3049).
  Future<TericSerialRepairResult> repairAll({
    String? diverId,
    Set<String>? diveIds,
  }) async {
    final found = [
      for (final f in await _findings.getFindings(status: QualityStatus.open))
        if (f.detectorId == tericSerialOrderDetectorId) f,
    ];
    if (found.isEmpty) return const TericSerialRepairResult();

    // Tank -> serial it should carry, and reversed -> corrected per diver:
    // one diver's Teric says nothing about another diver's transmitters.
    final diverOf = await _diversOf(found.map((f) => f.diveId));
    // A finding whose dive has gone since the read names no diver, which
    // would file its pairs with the diver-less dives'. The dive's deletion
    // takes the finding with it.
    final open = [
      for (final f in found)
        if (diverOf.containsKey(f.diveId) &&
            (diverId == null || diverOf[f.diveId] == diverId) &&
            (diveIds == null || diveIds.contains(f.diveId)))
          f,
    ];
    final corrections = <String, ({String diveId, String serial})>{};
    final serialsByDiver = <String?, Map<String, String>>{};
    for (final f in open) {
      final tanks = f.params['tanks'];
      if (tanks is Map) {
        for (final MapEntry(:key, :value) in tanks.entries) {
          if (key is String && value is String) {
            corrections[key] = (diveId: f.diveId, serial: value);
          }
        }
      }
      if (f.params['serials'] is Map) {
        (serialsByDiver[diverOf[f.diveId]] ??= {}).addAll(_pairsOf(f));
      }
    }
    // The diver's findings this run leaves to a later one, outside the
    // inbox's dive scope. Their dives still carry the reversed serials, so
    // an entry on one waits for them, and their pairs still say which
    // serials undo each other.
    final inRun = {for (final f in open) f.id};
    final waiting = <String?, Map<String, String>>{};
    for (final f in found) {
      if (inRun.contains(f.id) || !diverOf.containsKey(f.diveId)) continue;
      final owner = diverOf[f.diveId];
      if (diverId != null && owner != diverId) continue;
      final pairs = _pairsOf(f);
      if (pairs.isNotEmpty) (waiting[owner] ??= {}).addAll(pairs);
    }

    // A pair whose two numbers both have an entry the diver set up is theirs
    // to settle: nothing of it moves, tanks included, so its findings stay
    // open in the inbox instead of being resolved over an unresolved clash.
    final conflicted = <String?, Set<String>>{};
    for (final MapEntry(key: owner, value: serials) in serialsByDiver.entries) {
      final setUp = {
        for (final e in await _transmitters.getForDiver(owner))
          if (e.diverId == owner && e.isConfigured)
            ?normalizeTransmitterSerial(e.transmitterSerial),
      };
      final clashing = {
        for (final MapEntry(key: from, value: to) in serials.entries)
          if (setUp.contains(from) && setUp.contains(to)) from,
      };
      if (clashing.isEmpty) continue;
      conflicted[owner] = clashing;
      serials.removeWhere((from, _) => clashing.contains(from));
    }
    var conflicts = conflicted.values.fold<int>(0, (n, s) => n + s.length);
    bool settles(QualityFinding f) {
      final clashing = conflicted[diverOf[f.diveId]];
      final pairs = f.params['serials'];
      if (clashing == null || pairs is! Map) return true;
      return !pairs.keys.any(
        (k) => clashing.contains(normalizeTransmitterSerial(k as String?)),
      );
    }

    final operationIds = <String>[];
    final touched = <String>{};
    final correctedTanks = <String>{};
    final plans = <String>{};
    var rekeyed = 0;
    await ChangeLogScope.run(
      _database ?? DatabaseService.instance.databaseOrNull,
      source: ChangeLogSource.manual,
      label: ChangeLogLabels.qualityRepair,
      body: () async {
        final id = ChangeLogScope.currentOperationId;
        if (id != null) operationIds.add(id);
        await _db.transaction(() async {
          for (final MapEntry(key: tankId, :value) in corrections.entries) {
            if (await _correctTank(
              tankId,
              value.diveId,
              value.serial,
              serialsByDiver[diverOf[value.diveId]] ?? const {},
            )) {
              touched.add(value.diveId);
              correctedTanks.add(tankId);
            }
          }
        });
        for (final MapEntry(key: owner, value: serials)
            in serialsByDiver.entries) {
          final (:done, :clashes, plans: moved) = await _rekeyRegistry(
            owner,
            serials,
            waiting: waiting[owner] ?? const {},
          );
          rekeyed += done;
          conflicts += clashes;
          plans.addAll(moved);
        }
      },
    );
    if (touched.isNotEmpty || plans.isNotEmpty) {
      SyncEventBus.notifyLocalChange();
    }

    // The serials are in already: a merge step that fails leaves the
    // duplicate rows to their twin finding rather than losing the Undo.
    var merge = const DuplicateRemovalResult(
      merged: 0,
      skippedMixes: 0,
      failed: 0,
      operationId: null,
    );
    try {
      merge = await _duplicates.removeAll(
        await _duplicates.previewSerialGroups(
          touched.toList(),
          tankIds: correctedTanks,
        ),
      );
    } catch (error, stackTrace) {
      _log.warning(
        'Could not merge the cylinders the corrected serials join',
        error: error,
        stackTrace: stackTrace,
      );
    }
    if (merge.operationId != null && merge.merged > 0) {
      operationIds.add(merge.operationId!);
    }

    try {
      await _findings.resolveAll([
        for (final f in open)
          if (settles(f)) f.id,
      ]);
    } catch (error, stackTrace) {
      _log.warning(
        'Could not resolve the Teric serial findings',
        error: error,
        stackTrace: stackTrace,
      );
    }
    final dives = {
      ...touched,
      ...plans,
      for (final f in open) f.diveId,
    }.toList();
    scheduleQualityScan(dives);
    scheduleSensorSummaryRefresh(dives, force: true);
    scheduleDerivedMetricsRefresh(dives, force: true);

    return TericSerialRepairResult(
      correctedDives: touched.length,
      rekeyedEntries: rekeyed,
      conflicts: conflicts,
      mergedDives: merge.merged,
      skippedMixes: merge.skippedMixes,
      failedMerges: merge.failedDives,
      operationIds: operationIds,
      diveIds: dives,
    );
  }

  /// Gives [tankId] on [diveId] the serial [corrected], when it still
  /// carries the reversed serial the scan saw. False when it has gone or was
  /// edited since.
  Future<bool> _correctTank(
    String tankId,
    String diveId,
    String corrected,
    Map<String, String> serials,
  ) async {
    final row =
        await (_db.select(_db.diveTanks)
              ..where((t) => t.id.equals(tankId) & t.diveId.equals(diveId)))
            .getSingleOrNull();
    final stored = normalizeTransmitterSerial(row?.transmitterSerial);
    if (row == null || stored == null || serials[stored] != corrected) {
      return false;
    }
    final sync = SyncRepository(database: _database);
    final now = DateTime.now().millisecondsSinceEpoch;
    await (_db.update(_db.diveTanks)..where((t) => t.id.equals(tankId))).write(
      DiveTanksCompanion(
        transmitterSerial: Value(corrected),
        hlc: Value(await sync.issueRowClock()),
      ),
    );
    await sync.markRecordPending(
      entityType: 'diveTanks',
      recordId: tankId,
      localUpdatedAt: now,
    );
    return true;
  }

  /// The reversed -> corrected serials [f] names, normalised.
  static Map<String, String> _pairsOf(QualityFinding f) {
    final pairs = f.params['serials'];
    if (pairs is! Map) return const {};
    // A pair whose either side is no serial is left out.
    return {
      for (final MapEntry(:key, :value) in pairs.entries)
        ?normalizeTransmitterSerial(key as String?):
            ?normalizeTransmitterSerial(value as String?),
    };
  }

  /// Each of [diveIds]' diver, read in chunks so a large library stays
  /// under SQLite's bound-variable limit.
  Future<Map<String, String?>> _diversOf(Iterable<String> diveIds) async {
    final out = <String, String?>{};
    for (final chunk in seriesIdChunks(diveIds.toSet().toList())) {
      final rows = await (_db.select(
        _db.dives,
      )..where((d) => d.id.isIn(chunk))).get();
      for (final r in rows) {
        out[r.id] = r.diverId;
      }
    }
    return out;
  }

  /// Moves [diverId]'s registry entries off the reversed serials in
  /// [serials]. Counts the entries that now go by the corrected serial and
  /// the clashes left for the diver, and names the planned dives whose
  /// cylinders followed a moved entry. Never throws: the cylinders are
  /// corrected already, so an entry it cannot read or move is left for the
  /// diver, as a clash is, and the run keeps its Undo.
  ///
  /// [waiting] holds the pairs of the diver's findings outside this run: an
  /// entry on one of their reversed serials waits for that run, which the
  /// diver has yet to make, and their pairs count when telling which
  /// serials undo each other.
  Future<({int done, int clashes, Set<String> plans})> _rekeyRegistry(
    String? diverId,
    Map<String, String> serials, {
    Map<String, String> waiting = const {},
  }) async {
    var done = 0;
    var clashes = 0;
    final plans = <String>{};
    // Exactly this diver's entries: getForDiver(null) reads every diver's.
    Future<List<Transmitter>> entriesNow() async => [
      for (final e in await _transmitters.getForDiver(diverId))
        if (e.diverId == diverId) e,
    ];
    final List<Transmitter> initial;
    try {
      initial = await entriesNow();
    } catch (error, stackTrace) {
      _log.warning(
        'Could not read the transmitter entries to re-key',
        error: error,
        stackTrace: stackTrace,
      );
      return (done: 0, clashes: serials.length, plans: plans);
    }
    final readElsewhere = <String, Future<bool>>{};
    // Pairs that undo each other (one Teric's 770718 is 180777, another's
    // 180777 is 770718) name two transmitters, and the registry cannot say
    // which placeholder was which: moving either would fold one into the
    // other, so both serials' entries stay for the diver.
    final ambiguous = {
      for (final MapEntry(key: from, value: to) in serials.entries)
        if (serials.containsKey(to) || waiting.containsKey(to)) ...{from, to},
    };
    for (final first in initial) {
      // Only an entry on a reversed serial moves. A move writes a corrected
      // serial, which is a reversed one only in a pair that undoes another,
      // and those stay; so the first read says which entries to visit.
      if (!serials.containsKey(
        normalizeTransmitterSerial(first.transmitterSerial),
      )) {
        continue;
      }
      try {
        // Read afresh: an earlier entry's takeover or removal changes the
        // rows this one is judged against.
        final entries = await entriesNow();
        final entry = entries.where((e) => e.id == first.id).firstOrNull;
        if (entry == null) continue;
        final from = normalizeTransmitterSerial(entry.transmitterSerial);
        final to = from == null ? null : serials[from];
        if (from == null || to == null) continue;
        // A dive outside this run still carries [from]: the entry waits for
        // that dive's own repair, rather than leave it naming no entry.
        if (waiting.containsKey(from)) continue;
        // Another download reads a transmitter labelled [from]: the entry
        // may be that one rather than the Teric's reversed [to], and the
        // raw bytes cannot say which. Left for the diver, as is an entry
        // whose check could not be read.
        if (ambiguous.contains(from) ||
            await (readElsewhere[from] ??= _carriedElsewhere(diverId, from))) {
          clashes++;
          continue;
        }
        final holder = entries
            .where(
              (e) =>
                  e.id != entry.id &&
                  normalizeTransmitterSerial(e.transmitterSerial) == to,
            )
            .firstOrNull;
        await _moveEntry(entry, holder, diverId, from, to);
        done++;
        plans.addAll(await _followPlans(diverId, from, to));
      } on TransmitterConflictException {
        clashes++;
      } catch (error, stackTrace) {
        clashes++;
        _log.warning(
          'Could not re-key the transmitter entry ${first.id}',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return (done: done, clashes: clashes, plans: plans);
  }

  /// Moves [entry] off the reversed [from] onto the corrected [to], which
  /// [holder] holds already when not null. Throws
  /// [TransmitterConflictException] when [holder] cannot give it up.
  Future<void> _moveEntry(
    Transmitter entry,
    Transmitter? holder,
    String? diverId,
    String from,
    String to,
  ) async {
    if (holder != null && holder.isConfigured && !entry.isConfigured) {
      // The diver set up the corrected serial already; the reversed entry
      // is only a download's placeholder.
      await _transmitters.delete(entry.id);
      await _foldPlaceholderItem(
        entry.transmitterEquipmentId,
        diverId: diverId,
        from: from,
        intoId: holder.transmitterEquipmentId,
      );
      return;
    }
    if (holder == null &&
        !entry.isConfigured &&
        entry.id == autoTransmitterRowId(diverId, from) &&
        await _moveDownloadedPlaceholder(entry, diverId, from, to)) {
      return;
    }
    final saved = await saveTransmitterKey(
      entry.copyWith(
        transmitterSerial: to,
        label: _isPlaceholderName(entry.label, from)
            ? _nameFor(to)
            : entry.label,
      ),
      isNew: false,
      repository: _transmitters,
    );
    await _rekeyItem(saved.transmitterEquipmentId, from, to);
  }

  /// Whether a tank on one of [diverId]'s logged dives still carries [from]
  /// once the flagged ones are corrected: then a download the Teric check
  /// did not flag reads a transmitter labelled [from], and an entry under it
  /// is not the repair's to move. A plan's serial was copied from the
  /// registry, not read by a download, and so is a draft's, which is a plan
  /// adopted at the site; neither is such evidence.
  Future<bool> _carriedElsewhere(String? diverId, String from) async {
    final query = _tanksOn(diverId, from, copies: false)..limit(1);
    return (await query.get()).isNotEmpty;
  }

  /// Gives the cylinders of [diverId]'s plans and drafts that carry [from]
  /// the serial [to], now that the entry they were copied from goes by it.
  /// Returns the dives changed. Best-effort: the entry moved, and a plan
  /// left on [from] only names a transmitter the registry no longer has.
  Future<Set<String>> _followPlans(
    String? diverId,
    String from,
    String to,
  ) async {
    final plans = <String>{};
    try {
      final rows = await _tanksOn(diverId, from, copies: true).get();
      if (rows.isEmpty) return plans;
      final sync = SyncRepository(database: _database);
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final row in rows) {
        final tank = row.readTable(_db.diveTanks);
        await (_db.update(
          _db.diveTanks,
        )..where((t) => t.id.equals(tank.id))).write(
          DiveTanksCompanion(
            transmitterSerial: Value(to),
            hlc: Value(await sync.issueRowClock()),
          ),
        );
        await sync.markRecordPending(
          entityType: 'diveTanks',
          recordId: tank.id,
          localUpdatedAt: now,
        );
        plans.add(tank.diveId);
      }
    } catch (error, stackTrace) {
      _log.warning(
        'Could not give the planned cylinders the corrected serial',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return plans;
  }

  /// [diverId]'s tanks carrying [from]: on plans and drafts, whose
  /// cylinders copy a serial ([copies]), or on the dives a download read.
  JoinedSelectStatement<HasResultSet, dynamic> _tanksOn(
    String? diverId,
    String from, {
    required bool copies,
  }) {
    final tanks = _db.diveTanks;
    final dives = _db.dives;
    final copied = dives.isPlanned.equals(true) | dives.isDraft.equals(true);
    return _db.select(tanks).join([
      innerJoin(dives, dives.id.equalsExp(tanks.diveId)),
    ])..where(
      tanks.transmitterSerial.trim().equals(from) &
          (copies ? copied : copied.not()) &
          (diverId == null
              ? dives.diverId.isNull()
              : dives.diverId.equals(diverId)),
    );
  }

  /// Moves a download's placeholder for the reversed [from] to the ids the
  /// corrected [to] derives, so a peer that downloads [to] with the fixed
  /// parser lands on the same row and item rather than minting a second of
  /// each. The placeholder's item folds into the new one when the download
  /// minted it; an item the diver made takes [to] first, so the new entry
  /// links it. False, with nothing changed, when another entry the
  /// registrar reads names [to] already: a diver-less library's registrar
  /// reads every diver's, and would register nothing.
  Future<bool> _moveDownloadedPlaceholder(
    Transmitter entry,
    String? diverId,
    String from,
    String to,
  ) async {
    final others = await _transmitters.getForDiver(diverId);
    if (others.any(
      (e) =>
          e.id != entry.id &&
          normalizeTransmitterSerial(e.transmitterSerial) == to,
    )) {
      return false;
    }
    final itemId = entry.transmitterEquipmentId;
    final minted =
        itemId != null &&
        isDownloadedTransmitterItem(itemId, diverId: diverId, serial: from);
    if (!minted) await _rekeyItem(itemId, from, to);
    await TransmitterAutoRegistrar(
      nameFor: _nameFor,
    ).registerNewSerials([to], diverId: diverId);
    final moved = await _transmitters.getById(
      autoTransmitterRowId(diverId, to),
    );
    if (moved == null ||
        moved.diverId != diverId ||
        normalizeTransmitterSerial(moved.transmitterSerial) != to) {
      // Nothing registered for [to]: the entry is renamed in place instead.
      return false;
    }
    await _transmitters.delete(entry.id);
    if (minted) {
      await _foldPlaceholderItem(
        itemId,
        diverId: diverId,
        from: from,
        intoId: moved.transmitterEquipmentId,
      );
    }
    return true;
  }

  /// Folds [itemId] into [intoId] when a download minted it for the
  /// reversed [from], so a removed key leaves no orphaned item behind. An
  /// item the diver made keeps its own entry in Equipment.
  Future<void> _foldPlaceholderItem(
    String? itemId, {
    required String? diverId,
    required String from,
    required String? intoId,
  }) async {
    if (itemId == null ||
        intoId == null ||
        itemId == intoId ||
        !isDownloadedTransmitterItem(itemId, diverId: diverId, serial: from)) {
      return;
    }
    try {
      await EquipmentItemFold().fold(fromId: itemId, intoId: intoId);
    } catch (error, stackTrace) {
      // The key moved; an item left over is only an empty entry.
      _log.warning(
        'Could not fold the reversed placeholder transmitter item',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Whether [name] is the placeholder a download or a re-parse gave
  /// [serial]. A download names it in the app's language and a re-parse or
  /// file import in the platform's, so any language the app speaks counts.
  bool _isPlaceholderName(String? name, String serial) =>
      name != null &&
      (name == _nameFor(serial) ||
          AppLocalizations.supportedLocales.any(
            (locale) =>
                lookupAppLocalizations(locale).transmitters_serial(serial) ==
                name,
          ));

  /// Gives the transmitter item [itemId] the serial [to] when it carries
  /// the reversed [from], and its placeholder name with it. An item the
  /// diver gave another serial keeps it.
  Future<void> _rekeyItem(String? itemId, String from, String to) async {
    if (itemId == null) return;
    final item = await _equipment.getEquipmentById(itemId);
    if (item == null || normalizeTransmitterSerial(item.serialNumber) != from) {
      return;
    }
    await _equipment.updateEquipment(
      item.copyWith(
        serialNumber: to,
        name: _isPlaceholderName(item.name, from) ? _nameFor(to) : item.name,
      ),
    );
  }
}
