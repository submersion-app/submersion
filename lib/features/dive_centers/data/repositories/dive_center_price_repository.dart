import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';

/// CRUD for a dive centre's price list (issue #5286), the twin of
/// DiveCenterGearNoteRepository: a change stream for the providers and
/// per-row sync bookkeeping after each write.
class DiveCenterPriceRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(DiveCenterPriceRepository);

  Stream<void> watchChanges() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.diveCenterPrices));

  /// The centre's prices in list order.
  Future<List<DiveCenterPrice>> getForCenter(String centerId) async {
    final rows =
        await (_db.select(_db.diveCenterPrices)
              ..where((t) => t.diveCenterId.equals(centerId))
              ..orderBy([
                (t) => OrderingTerm.asc(t.sortOrder),
                (t) => OrderingTerm.asc(t.createdAt),
              ]))
            .get();
    return rows.map(fromRow).toList();
  }

  /// Every stored price of [kind], across centres: the centre list reads
  /// each centre's single-dive price from one query.
  Future<List<DiveCenterPrice>> getOfKind(PriceKind kind) async {
    final rows = await (_db.select(
      _db.diveCenterPrices,
    )..where((t) => t.kind.equals(kind.name))).get();
    return rows.map(fromRow).toList();
  }

  Future<DiveCenterPrice?> getById(String id) async {
    final row = await (_db.select(
      _db.diveCenterPrices,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : fromRow(row);
  }

  /// Insert [price]; an empty id is replaced with a fresh uuid.
  Future<DiveCenterPrice> create(DiveCenterPrice price) async {
    try {
      final id = price.id.isEmpty ? _uuid.v4() : price.id;
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db
          .into(_db.diveCenterPrices)
          .insert(
            _companion(price).copyWith(
              id: Value(id),
              diveCenterId: Value(price.diveCenterId),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
      await _markPending(id, now);
      return (await getById(id))!;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to create a price for ${price.diveCenterId}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<void> update(DiveCenterPrice price) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(_db.diveCenterPrices)
            ..where((t) => t.id.equals(price.id)))
          .write(_companion(price).copyWith(updatedAt: Value(now)));
      await _syncRepository.markRecordPending(
        entityType: 'diveCenterPrices',
        recordId: price.id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update price ${price.id}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<void> delete(String id) async {
    try {
      await _db.transaction(() async {
        await (_db.delete(
          _db.diveCenterPrices,
        )..where((t) => t.id.equals(id))).go();
        await _syncRepository.logDeletion(
          entityType: 'diveCenterPrices',
          recordId: id,
        );
      });
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete price $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<void> _markPending(String id, int now) async {
    await _syncRepository.markRecordPending(
      entityType: 'diveCenterPrices',
      recordId: id,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();
  }

  /// The diver-editable columns of [price].
  static DiveCenterPricesCompanion _companion(DiveCenterPrice price) =>
      DiveCenterPricesCompanion(
        kind: Value(price.kind.name),
        label: Value(_trimmedOrNull(price.label)),
        diveCount: Value(
          price.kind == PriceKind.divePackage ? price.diveCount : null,
        ),
        unit: Value(
          (price.kind.fixesUnit ? price.kind.defaultUnit : price.unit).name,
        ),
        amount: Value(price.amount),
        currency: Value(_trimmedOrNull(price.currency)?.toUpperCase()),
        notes: Value(price.notes.trim()),
        sortOrder: Value(price.sortOrder),
      );

  static String? _trimmedOrNull(String? text) {
    final trimmed = text?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static DiveCenterPrice fromRow(DiveCenterPriceRow row) => DiveCenterPrice(
    id: row.id,
    diveCenterId: row.diveCenterId,
    kind: DiveCenterPrice.kindFromName(row.kind),
    label: row.label,
    diveCount: row.diveCount,
    unit: DiveCenterPrice.unitFromName(row.unit),
    amount: row.amount,
    currency: row.currency,
    notes: row.notes,
    sortOrder: row.sortOrder,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt, isUtc: true),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt, isUtc: true),
  );
}
