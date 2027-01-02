import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/divers/domain/entities/diver_weight_entry.dart';

DiverWeightEntry _mapRow(DiverWeightEntryRow row) {
  return DiverWeightEntry(
    id: row.id,
    diverId: row.diverId,
    measuredAt: DateTime.fromMillisecondsSinceEpoch(row.measuredAt),
    weightKg: row.weightKg,
    heightCm: row.heightCm,
    bodyFatPercent: row.bodyFatPercent,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
  );
}

/// CRUD for dated diver body-mass entries (`diver_weight_entries`, v104).
///
/// An HLC-synced entity: every write goes through
/// SyncRepository.markRecordPending / logDeletion with entityType
/// 'diverWeightEntries'.
class DiverWeightEntryRepository {
  DiverWeightEntryRepository([AppDatabase? db]) : _dbOverride = db;

  final AppDatabase? _dbOverride;
  AppDatabase get _db => _dbOverride ?? DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(DiverWeightEntryRepository);

  /// Emits whenever the table changes so providers can refresh after a sync
  /// or any other write.
  Stream<void> watchChanges() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.diverWeightEntries));

  /// Newest day first, and of one day's entries the one changed last, then by
  /// id. Never by the time of day: an entry is stored with its day alone, but
  /// those of earlier versions, or synced from one, carry the time they were
  /// logged at, and would win over a later entry of that day.
  static final List<OrderingTerm Function($DiverWeightEntriesTable)>
  _newestFirst = [
    (t) => OrderingTerm.desc(
      FunctionCallExpression<int>(kLocalDayFunction, [t.measuredAt]),
    ),
    (t) => OrderingTerm.desc(t.updatedAt),
    (t) => OrderingTerm.desc(t.id),
  ];

  /// The same order as an `ORDER BY` list, for SQL that reads the table as
  /// [alias].
  static String newestFirstSql(String alias) =>
      '$kLocalDayFunction($alias.measured_at) DESC, '
      '$alias.updated_at DESC, $alias.id DESC';

  /// All entries for [diverId], newest measurement first.
  Future<List<DiverWeightEntry>> getEntriesForDiver(String diverId) async {
    final rows =
        await (_db.select(_db.diverWeightEntries)
              ..where((t) => t.diverId.equals(diverId))
              ..orderBy(_newestFirst))
            .get();
    return rows.map(_mapRow).toList();
  }

  /// The newest entry by measurement date, or null.
  Future<DiverWeightEntry?> latestEntry(String diverId) async {
    final rows = await getEntriesForDiver(diverId);
    return rows.isEmpty ? null : rows.first;
  }

  /// The entry of [diverId] that counts at the instant [at] (see
  /// [inEffectAt]).
  Future<DiverWeightEntry?> entryAtOrBefore(
    String diverId,
    DateTime at,
  ) async => inEffectAt(await getEntriesForDiver(diverId), at);

  /// The first of [newestFirst] whose day is the day of [at] or earlier. An
  /// entry counts for its whole day, also one of an earlier version that
  /// carries a time after [at]. One of a later day is never applied to a
  /// historical dive.
  static DiverWeightEntry? inEffectAt(
    List<DiverWeightEntry> newestFirst,
    DateTime at,
  ) {
    DateTime dayOf(DateTime instant) {
      final local = instant.toLocal();
      return DateTime(local.year, local.month, local.day);
    }

    final day = dayOf(at);
    return newestFirst
        .where((e) => !dayOf(e.measuredAt).isAfter(day))
        .firstOrNull;
  }

  Future<DiverWeightEntry> createEntry(DiverWeightEntry entry) async {
    try {
      final id = entry.id.isEmpty ? _uuid.v4() : entry.id;
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db
          .into(_db.diverWeightEntries)
          .insert(
            DiverWeightEntriesCompanion(
              id: Value(id),
              diverId: Value(entry.diverId),
              measuredAt: Value(entry.measuredAt.millisecondsSinceEpoch),
              weightKg: Value(entry.weightKg),
              heightCm: Value(entry.heightCm),
              bodyFatPercent: Value(entry.bodyFatPercent),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
      await _syncRepository.markRecordPending(
        entityType: 'diverWeightEntries',
        recordId: id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
      return entry.copyWith(
        id: id,
        createdAt: DateTime.fromMillisecondsSinceEpoch(now),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(now),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to create diver weight entry',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<void> updateEntry(DiverWeightEntry entry) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(
        _db.diverWeightEntries,
      )..where((t) => t.id.equals(entry.id))).write(
        DiverWeightEntriesCompanion(
          measuredAt: Value(entry.measuredAt.millisecondsSinceEpoch),
          weightKg: Value(entry.weightKg),
          heightCm: Value(entry.heightCm),
          bodyFatPercent: Value(entry.bodyFatPercent),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'diverWeightEntries',
        recordId: entry.id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update diver weight entry: ${entry.id}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<void> deleteEntry(String id) async {
    try {
      await (_db.delete(
        _db.diverWeightEntries,
      )..where((t) => t.id.equals(id))).go();
      await _syncRepository.logDeletion(
        entityType: 'diverWeightEntries',
        recordId: id,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete diver weight entry: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }
}
