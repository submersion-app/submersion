import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_energy/domain/entities/dive_energy_record.dart';

/// Persistence for energy candidates and export receipts.
class DiveEnergyRepository {
  DiveEnergyRepository([AppDatabase? database]) : _databaseOverride = database;

  static const _uuid = Uuid();
  static const _destinationHealthKit = 'healthkit';

  final AppDatabase? _databaseOverride;
  AppDatabase get _db => _databaseOverride ?? DatabaseService.instance.database;

  /// Every candidate of [diveId], the one [resolvedForDive] uses first.
  Future<List<DiveEnergyRecord>> candidatesForDive(String diveId) async {
    final rows = await (_db.select(
      _db.diveEnergyRecords,
    )..where((t) => t.diveId.equals(diveId))).get();
    return (rows..sort(compareRows)).map(_toEntity).toList();
  }

  /// The candidate used by exports and displays.
  Future<DiveEnergyRecord?> resolvedForDive(String diveId) async =>
      (await candidatesForDive(diveId)).firstOrNull;

  /// Orders one dive's rows as [resolvedForDive] prefers them, best first.
  /// The id settles what is left, so the order the database returns rows in
  /// never decides which energy is exported.
  static int compareRows(DiveEnergyRecordRow a, DiveEnergyRecordRow b) {
    int rank(DiveEnergyRecordRow r) =>
        _precedence(DiveEnergyProvenance.values.byName(r.provenance));
    final byProvenance = rank(a).compareTo(rank(b));
    if (byProvenance != 0) return byProvenance;
    final byUpdate = b.updatedAt.compareTo(a.updatedAt);
    return byUpdate != 0 ? byUpdate : a.id.compareTo(b.id);
  }

  Future<void> upsertEstimate({
    required String diveId,
    required double activeKilocalories,
    required String method,
    required String algorithmVersion,
    required Map<String, Object?> inputs,
    required Map<String, Object?> parameters,
  }) {
    _validateKilocalories(activeKilocalories);
    return _upsert(
      DiveEnergyRecord(
        id: '',
        diveId: diveId,
        candidateKey: 'estimated:$method:$algorithmVersion',
        activeKilocalories: activeKilocalories,
        provenance: DiveEnergyProvenance.estimated,
        method: method,
        algorithmVersion: algorithmVersion,
        inputs: inputs,
        parameters: parameters,
      ),
    );
  }

  Future<void> upsertImported({
    required String diveId,
    required double activeKilocalories,
    required String sourceId,
    required String sourceName,
    String method = 'healthkit-workout',
    Map<String, Object?> inputs = const {},
    Map<String, Object?> parameters = const {},
  }) {
    _validateKilocalories(activeKilocalories);
    return _upsert(
      DiveEnergyRecord(
        id: '',
        diveId: diveId,
        candidateKey: 'imported:$sourceName:$sourceId',
        activeKilocalories: activeKilocalories,
        provenance: DiveEnergyProvenance.imported,
        method: method,
        inputs: inputs,
        parameters: parameters,
        sourceId: sourceId,
        sourceName: sourceName,
      ),
    );
  }

  Future<void> upsertMeasured({
    required String diveId,
    required double activeKilocalories,
    required String sourceId,
    required String sourceName,
    String method = 'device',
    Map<String, Object?> inputs = const {},
    Map<String, Object?> parameters = const {},
  }) {
    _validateKilocalories(activeKilocalories);
    return _upsert(
      DiveEnergyRecord(
        id: '',
        diveId: diveId,
        candidateKey: 'measured:$sourceName:$sourceId',
        activeKilocalories: activeKilocalories,
        provenance: DiveEnergyProvenance.measured,
        method: method,
        inputs: inputs,
        parameters: parameters,
        sourceId: sourceId,
        sourceName: sourceName,
      ),
    );
  }

  Future<void> setManualOverride({
    required String diveId,
    required double activeKilocalories,
    Map<String, Object?> inputs = const {},
    Map<String, Object?> parameters = const {},
  }) {
    _validateKilocalories(activeKilocalories);
    return _upsert(
      DiveEnergyRecord(
        id: '',
        diveId: diveId,
        candidateKey: 'manual',
        activeKilocalories: activeKilocalories,
        provenance: DiveEnergyProvenance.manual,
        method: 'manual',
        inputs: inputs,
        parameters: parameters,
      ),
    );
  }

  Future<void> clearManualOverride(String diveId) async {
    await (_db.delete(_db.diveEnergyRecords)..where(
          (t) => t.diveId.equals(diveId) & t.candidateKey.equals('manual'),
        ))
        .go();
  }

  /// Deletes the estimate [method] made for [diveId], for when one can no
  /// longer be made: it would outlive the weight or runtime it came from.
  Future<void> clearEstimate(String diveId, {String? method}) async {
    await (_db.delete(_db.diveEnergyRecords)..where(
          (t) =>
              t.diveId.equals(diveId) &
              t.provenance.equals(DiveEnergyProvenance.estimated.name) &
              (method == null ? const Constant(true) : t.method.equals(method)),
        ))
        .go();
  }

  /// The active kilocalories saved with workout [workoutUuid], or null when
  /// the receipt is missing or stands for another workout.
  Future<double?> exportedEnergy(
    String diveId, {
    required String workoutUuid,
  }) async {
    final row =
        await (_db.select(_db.diveEnergyExports)..where(
              (t) =>
                  t.diveId.equals(diveId) &
                  t.destination.equals(_destinationHealthKit) &
                  t.externalRecordId.equals(workoutUuid),
            ))
            .getSingleOrNull();
    return row?.activeKilocalories;
  }

  Future<String?> exportedFingerprint(String diveId) async {
    final row =
        await (_db.select(_db.diveEnergyExports)..where(
              (t) =>
                  t.diveId.equals(diveId) &
                  t.destination.equals(_destinationHealthKit),
            ))
            .getSingleOrNull();
    return row?.fingerprint;
  }

  Future<String?> exportedExternalRecordId(String diveId) async {
    final row =
        await (_db.select(_db.diveEnergyExports)..where(
              (t) =>
                  t.diveId.equals(diveId) &
                  t.destination.equals(_destinationHealthKit),
            ))
            .getSingleOrNull();
    return row?.externalRecordId;
  }

  Future<void> forgetExport(String diveId) async {
    await (_db.delete(_db.diveEnergyExports)..where(
          (t) =>
              t.diveId.equals(diveId) &
              t.destination.equals(_destinationHealthKit),
        ))
        .go();
  }

  Future<void> recordExport({
    required String diveId,
    required String fingerprint,
    required double activeKilocalories,
    required String? externalRecordId,
  }) async {
    final existing =
        await (_db.select(_db.diveEnergyExports)..where(
              (t) =>
                  t.diveId.equals(diveId) &
                  t.destination.equals(_destinationHealthKit),
            ))
            .getSingleOrNull();
    final now = DateTime.now().millisecondsSinceEpoch;
    final id =
        existing?.id ??
        _uuid.v5(
          Namespace.url.value,
          'submersion:dive-energy-export:$_destinationHealthKit:$diveId',
        );
    await _db
        .into(_db.diveEnergyExports)
        .insertOnConflictUpdate(
          DiveEnergyExportsCompanion(
            id: Value(id),
            diveId: Value(diveId),
            destination: const Value(_destinationHealthKit),
            fingerprint: Value(fingerprint),
            externalRecordId: Value(externalRecordId),
            activeKilocalories: Value(activeKilocalories),
            exportedAt: Value(now),
          ),
        );
  }

  Future<void> _upsert(DiveEnergyRecord record) async {
    final existing =
        await (_db.select(_db.diveEnergyRecords)..where(
              (t) =>
                  t.diveId.equals(record.diveId) &
                  t.candidateKey.equals(record.candidateKey),
            ))
            .getSingleOrNull();
    if (existing != null &&
        existing.activeKilocalories == record.activeKilocalories &&
        existing.inputsJson == jsonEncode(record.inputs) &&
        existing.parametersJson == jsonEncode(record.parameters) &&
        existing.sourceName == record.sourceName &&
        existing.method == record.method) {
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = existing?.id ?? (record.id.isEmpty ? _uuid.v4() : record.id);
    await _db
        .into(_db.diveEnergyRecords)
        .insertOnConflictUpdate(
          DiveEnergyRecordsCompanion(
            id: Value(id),
            diveId: Value(record.diveId),
            candidateKey: Value(record.candidateKey),
            activeKilocalories: Value(record.activeKilocalories),
            provenance: Value(record.provenance.name),
            method: Value(record.method),
            algorithmVersion: Value(record.algorithmVersion),
            inputsJson: Value(jsonEncode(record.inputs)),
            parametersJson: Value(jsonEncode(record.parameters)),
            sourceId: Value(record.sourceId),
            sourceName: Value(record.sourceName),
            createdAt: Value(existing?.createdAt ?? now),
            updatedAt: Value(
              existing == null || now > existing.updatedAt
                  ? now
                  : existing.updatedAt + 1,
            ),
          ),
        );
  }

  DiveEnergyRecord _toEntity(DiveEnergyRecordRow row) => DiveEnergyRecord(
    id: row.id,
    diveId: row.diveId,
    candidateKey: row.candidateKey,
    activeKilocalories: row.activeKilocalories,
    provenance: DiveEnergyProvenance.values.byName(row.provenance),
    method: row.method,
    algorithmVersion: row.algorithmVersion,
    inputs: _decode(row.inputsJson),
    parameters: _decode(row.parametersJson),
    sourceId: row.sourceId,
    sourceName: row.sourceName,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
  );

  Map<String, Object?> _decode(String json) {
    final value = jsonDecode(json);
    if (value is! Map) return const {};
    return value.map((key, value) => MapEntry(key.toString(), value));
  }

  static int _precedence(DiveEnergyProvenance provenance) =>
      switch (provenance) {
        DiveEnergyProvenance.manual => 0,
        DiveEnergyProvenance.measured => 1,
        DiveEnergyProvenance.imported => 2,
        DiveEnergyProvenance.estimated => 3,
      };

  void _validateKilocalories(double value) {
    if (!value.isFinite || value <= 0) {
      throw ArgumentError.value(value, 'activeKilocalories');
    }
  }
}
