import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_note_lines.dart';
import 'package:submersion/features/universal_import/data/services/suit_classifier.dart';

/// What a clean-up run did.
class DivingLogNoteCleanupResult {
  const DivingLogNoteCleanupResult({
    required this.diveIds,
    required this.failed,
    required this.operationId,
  });

  /// The dives whose notes the run changed.
  final List<String> diveIds;
  final int failed;

  /// The run's one change log entry, or null when nothing changed.
  final String? operationId;
}

/// Takes the needless lines an earlier Diving Log import wrote out of the
/// notes of dives already in the log (issue #6332), by the rules of
/// [DivingLogNoteLines] that the import itself follows now.
///
/// Only a dive with a Diving Log source is touched: the CSV and Subsurface
/// importers write a suit line of the same form.
class DivingLogNoteCleanupService {
  DivingLogNoteCleanupService({DiveRepository? dives})
    : _dives = dives ?? DiveRepository();

  final DiveRepository _dives;
  static const _log = LoggerService('DivingLogNoteCleanupService');

  /// Dives per transaction, so a large log does not hold the database for
  /// the whole run.
  static const _chunk = 100;

  AppDatabase get _db => DatabaseService.instance.database;

  /// The dives of [diverId] (every dive when null), and of [scopeDiveIds]
  /// when given, whose notes the clean-up would change.
  Future<List<String>> affectedDives({
    String? diverId,
    Set<String>? scopeDiveIds,
  }) async {
    final cleaned = await _cleanedNotes(diverId: diverId);
    return [
      for (final id in cleaned.keys)
        if (scopeDiveIds == null || scopeDiveIds.contains(id)) id,
    ];
  }

  /// Ticks when a table [affectedDives] reads changes, such as by an edit, a
  /// sync or a revert.
  Stream<void> watchChanges() => _db
      .tableUpdates(
        TableUpdateQuery.onAllTables([
          _db.dives,
          _db.diveDataSources,
          _db.diveEquipment,
          _db.equipment,
          _db.diveTanks,
        ]),
      )
      .map((_) {});

  /// Cleans the notes of [diveIds] under one change log operation, so one
  /// revert puts every line back.
  Future<DivingLogNoteCleanupResult> clean(
    List<String> diveIds, {
    void Function(int done, int total)? onProgress,
  }) async {
    String? operationId;
    final changed = <String>[];
    var failed = 0;
    await ChangeLogScope.run(
      _db,
      source: ChangeLogSource.manual,
      label: ChangeLogLabels.cleanImportNotes,
      body: () async {
        operationId = ChangeLogScope.currentOperationId;
        for (var i = 0; i < diveIds.length; i += _chunk) {
          onProgress?.call(i, diveIds.length);
          final chunk = diveIds.skip(i).take(_chunk).toList();
          try {
            changed.addAll(await _db.transaction(() => _cleanChunk(chunk)));
          } catch (error, stackTrace) {
            failed += chunk.length;
            _log.warning(
              'Could not clean the notes of ${chunk.length} dives',
              error: error,
              stackTrace: stackTrace,
            );
          }
        }
        onProgress?.call(diveIds.length, diveIds.length);
      },
    );
    if (changed.isNotEmpty) SyncEventBus.notifyLocalChange();
    return DivingLogNoteCleanupResult(
      diveIds: changed,
      failed: failed,
      operationId: changed.isEmpty ? null : operationId,
    );
  }

  /// Reads the notes again inside the transaction, so an edit made since the
  /// count was shown is kept.
  Future<List<String>> _cleanChunk(List<String> diveIds) async {
    final cleaned = await _cleanedNotes(diveIds: diveIds);
    for (final MapEntry(key: id, value: notes) in cleaned.entries) {
      await _dives.bulkUpdateFields([id], DivesCompanion(notes: Value(notes)));
    }
    return cleaned.keys.toList();
  }

  /// Dive id to its notes without the needless lines, for each dive that
  /// has any.
  Future<Map<String, String>> _cleanedNotes({
    String? diverId,
    List<String>? diveIds,
  }) async {
    final rows = await _db
        .customSelect(
          'SELECT d.id AS id, d.notes AS notes, '
          '(SELECT json_group_array(e.name) FROM dive_equipment de '
          'JOIN equipment e ON e.id = de.equipment_id '
          'WHERE de.dive_id = d.id AND e.type IN (?, ?)) AS suit_names, '
          // As GasMix.isNitrox and GasMix.isTrimix, which the import uses.
          'EXISTS (SELECT 1 FROM dive_tanks t WHERE t.dive_id = d.id '
          'AND t.o2_percent > 22 AND t.he_percent = 0) AS nitrox, '
          'EXISTS (SELECT 1 FROM dive_tanks t WHERE t.dive_id = d.id '
          'AND t.he_percent > 0) AS helium '
          'FROM dives d '
          'WHERE (instr(d.notes, ?) > 0 OR instr(d.notes, ?) > 0 '
          'OR instr(d.notes, ?) > 0) '
          'AND EXISTS (SELECT 1 FROM dive_data_sources s '
          'WHERE s.dive_id = d.id AND s.source_file_format = ?) '
          '${diverId == null ? '' : 'AND d.diver_id = ? '}'
          '${diveIds == null ? '' : 'AND d.id IN (${List.filled(diveIds.length, '?').join(', ')}) '}'
          'ORDER BY d.dive_date_time',
          variables: [
            Variable.withString(EquipmentType.wetsuit.name),
            Variable.withString(EquipmentType.drysuit.name),
            Variable.withString(DivingLogNoteLines.suitPrefix),
            Variable.withString(DivingLogNoteLines.altitudePrefix),
            Variable.withString(DivingLogNoteLines.gasPrefix),
            Variable.withString(ImportFormat.divingLogSqlite.name),
            if (diverId != null) Variable.withString(diverId),
            for (final id in diveIds ?? const <String>[])
              Variable.withString(id),
          ],
          readsFrom: {
            _db.dives,
            _db.diveDataSources,
            _db.diveEquipment,
            _db.equipment,
            _db.diveTanks,
          },
        )
        .get();
    final out = <String, String>{};
    for (final row in rows) {
      final notes = row.read<String>('notes');
      final suits = (jsonDecode(row.read<String>('suit_names')) as List)
          .cast<String>();
      final cleaned = DivingLogNoteLines.clean(
        notes,
        suitLinked: suits.any((name) => !namesOnlySuitAccessory(name)),
        recorded: (
          nitrox: row.read<bool>('nitrox'),
          helium: row.read<bool>('helium'),
        ),
      );
      if (cleaned != notes) out[row.read<String>('id')] = cleaned;
    }
    return out;
  }
}
