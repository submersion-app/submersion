import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_stats_scope.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/site_types/data/repositories/site_type_dive_type_repository.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart'
    as domain;

class DiveTypeRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(DiveTypeRepository);

  // ============================================================================
  // CRUD Operations
  // ============================================================================

  /// Emits whenever the `dive_types` table changes so list providers can
  /// refresh after a sync or any other write.
  Stream<void> watchDiveTypesChanges() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.diveTypes));

  /// Get all dive types, ordered by sort order then name
  /// Returns built-in types plus custom types for the specified diver
  /// If no diverId is provided, returns only built-in types
  Future<List<domain.DiveTypeEntity>> getAllDiveTypes({String? diverId}) async {
    try {
      final query = _db.select(_db.diveTypes)
        ..orderBy([
          (t) => OrderingTerm.asc(t.sortOrder),
          (t) => OrderingTerm.asc(t.name),
        ]);

      // Show built-in types plus current diver's custom types
      // Built-in types: isBuiltIn = true
      // Custom types: isBuiltIn = false AND diverId = currentDiverId
      if (diverId != null) {
        query.where(
          (t) =>
              t.isBuiltIn.equals(true) |
              (t.isBuiltIn.equals(false) & t.diverId.equals(diverId)),
        );
      } else {
        // No diver specified - only show built-in types
        query.where((t) => t.isBuiltIn.equals(true));
      }

      final rows = await query.get();
      return rows.map(_mapRowToDiveType).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get all dive types',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get only built-in dive types
  Future<List<domain.DiveTypeEntity>> getBuiltInDiveTypes() async {
    try {
      final query = _db.select(_db.diveTypes)
        ..where((t) => t.isBuiltIn.equals(true))
        ..orderBy([
          (t) => OrderingTerm.asc(t.sortOrder),
          (t) => OrderingTerm.asc(t.name),
        ]);
      final rows = await query.get();
      return rows.map(_mapRowToDiveType).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get built-in dive types',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get only custom (user-defined) dive types for the specified diver
  /// Returns empty list if no diverId is provided (custom types require a diver)
  Future<List<domain.DiveTypeEntity>> getCustomDiveTypes({
    String? diverId,
  }) async {
    try {
      // Custom types require a diver - return empty list if no diver specified
      if (diverId == null) {
        return [];
      }

      final query = _db.select(_db.diveTypes)
        ..where((t) => t.isBuiltIn.equals(false) & t.diverId.equals(diverId))
        ..orderBy([
          (t) => OrderingTerm.asc(t.sortOrder),
          (t) => OrderingTerm.asc(t.name),
        ]);

      final rows = await query.get();
      return rows.map(_mapRowToDiveType).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get custom dive types',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get a single dive type by ID
  Future<domain.DiveTypeEntity?> getDiveTypeById(String id) async {
    try {
      final query = _db.select(_db.diveTypes)..where((t) => t.id.equals(id));
      final row = await query.getSingleOrNull();
      return row != null ? _mapRowToDiveType(row) : null;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dive type by id: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get a dive type by name (case-insensitive)
  Future<domain.DiveTypeEntity?> getDiveTypeByName(String name) async {
    try {
      // No index keeps names unique, so two can fold equal; the lowest id
      // wins rather than a "too many elements" throw.
      final query = _db.select(_db.diveTypes)
        ..where((t) => t.name.unicodeLower().equals(name.toLowerCase()))
        ..orderBy([(t) => OrderingTerm.asc(t.id)])
        ..limit(1);
      final row = await query.getSingleOrNull();
      return row != null ? _mapRowToDiveType(row) : null;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dive type by name: $name',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Create a new custom dive type
  /// Custom dive types require a diverId to be associated with a diver profile
  Future<domain.DiveTypeEntity> createDiveType(
    domain.DiveTypeEntity diveType,
  ) async {
    try {
      // Custom dive types must have a diver ID
      if (diveType.diverId == null) {
        throw Exception(
          'Cannot create custom dive type without a diver ID. '
          'Custom dive types must be associated with a diver profile.',
        );
      }

      _log.info(
        'Creating dive type: ${diveType.name} for diver: ${diveType.diverId}',
      );

      // Generate slug from name if id is empty
      final id = diveType.id.isEmpty
          ? domain.DiveTypeEntity.generateSlug(diveType.name)
          : diveType.id;

      // Ensure the slug is unique
      final existing = await getDiveTypeById(id);
      final uniqueId = existing != null
          ? '${id}_${_uuid.v4().substring(0, 8)}'
          : id;

      final now = DateTime.now().millisecondsSinceEpoch;

      // Get the next sort order
      final maxSortOrder = await _getMaxSortOrder();

      await _db
          .into(_db.diveTypes)
          .insert(
            DiveTypesCompanion(
              id: Value(uniqueId),
              diverId: Value(diveType.diverId),
              name: Value(diveType.name),
              isBuiltIn: const Value(false), // Custom types are never built-in
              sortOrder: Value(
                diveType.sortOrder > 0 ? diveType.sortOrder : maxSortOrder + 1,
              ),
              createdAt: Value(now),
              updatedAt: Value(now),
              shortName: Value(diveType.shortName),
              showInDetailHeader: Value(diveType.showInDetailHeader),
              showInListView: Value(diveType.showInListView),
            ),
          );

      await _syncRepository.markRecordPending(
        entityType: 'diveTypes',
        recordId: uniqueId,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();

      _log.info(
        'Created dive type with id: $uniqueId for diver: ${diveType.diverId}',
      );
      return diveType.copyWith(
        id: uniqueId,
        sortOrder: diveType.sortOrder > 0
            ? diveType.sortOrder
            : maxSortOrder + 1,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to create dive type',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Update an existing dive type (only custom types can be updated)
  Future<void> updateDiveType(domain.DiveTypeEntity diveType) async {
    try {
      // Check if it's a built-in type
      final existing = await getDiveTypeById(diveType.id);
      if (existing != null && existing.isBuiltIn) {
        throw Exception('Cannot update built-in dive types');
      }

      _log.info('Updating dive type: ${diveType.id}');
      final now = DateTime.now().millisecondsSinceEpoch;

      await (_db.update(
        _db.diveTypes,
      )..where((t) => t.id.equals(diveType.id))).write(
        DiveTypesCompanion(
          name: Value(diveType.name),
          sortOrder: Value(diveType.sortOrder),
          updatedAt: Value(now),
          shortName: Value(diveType.shortName),
          showInDetailHeader: Value(diveType.showInDetailHeader),
          showInListView: Value(diveType.showInListView),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'diveTypes',
        recordId: diveType.id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
      _log.info('Updated dive type: ${diveType.id}');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update dive type: ${diveType.id}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Set which badge rows a type's badge appears in. Unlike [updateDiveType],
  /// this is allowed on built-in types too: badge-row visibility is a
  /// per-diver display preference, not part of the type's core definition
  /// (name/shortName/sortOrder), which built-ins still protect from edits.
  Future<void> setDiveTypeVisibility(
    String id, {
    required bool showInDetailHeader,
    required bool showInListView,
  }) async {
    try {
      _log.info('Setting dive type visibility: $id');
      final now = DateTime.now().millisecondsSinceEpoch;

      await (_db.update(_db.diveTypes)..where((t) => t.id.equals(id))).write(
        DiveTypesCompanion(
          updatedAt: Value(now),
          showInDetailHeader: Value(showInDetailHeader),
          showInListView: Value(showInListView),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'diveTypes',
        recordId: id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
      _log.info('Set dive type visibility: $id');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set dive type visibility: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Delete a custom dive type (built-in types cannot be deleted)
  Future<void> deleteDiveType(String id) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.deletedRecord,
    body: () => _deleteDiveTypeInner(id),
  );

  Future<void> _deleteDiveTypeInner(String id) async {
    try {
      // Check if it's a built-in type
      final existing = await getDiveTypeById(id);
      if (existing != null && existing.isBuiltIn) {
        throw Exception('Cannot delete built-in dive types');
      }

      _log.info('Deleting dive type: $id');
      await _db.transaction(() async {
        // Its mapping rows have no foreign key to cascade through.
        await deleteMappingRowsFor(_db, _syncRepository, diveTypeIds: [id]);
        await (_db.delete(_db.diveTypes)..where((t) => t.id.equals(id))).go();
        await _syncRepository.logDeletion(
          entityType: 'diveTypes',
          recordId: id,
        );
      });
      SyncEventBus.notifyLocalChange();
      _log.info('Deleted dive type: $id');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete dive type: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Statistics
  // ============================================================================

  /// Get dive type usage statistics for the specified diver
  /// Shows built-in types plus custom types for the diver
  /// If no diverId is provided, shows only built-in types
  Future<List<DiveTypeStatistic>> getDiveTypeStatistics({
    String? diverId,
  }) async {
    try {
      final String whereClause;
      final String diverJoinFilter;
      final List<Variable> variables;

      if (diverId != null) {
        // Count only this diver's dives (built-in types are shared, but their
        // per-diver count must exclude other divers' dives). The diver filter
        // sits in the dives join, before the WHERE, so its placeholder binds
        // first.
        diverJoinFilter = 'AND d.diver_id = ?';
        // Built-in types OR (custom types for this diver)
        whereClause =
            'WHERE dt.is_built_in = 1 OR (dt.is_built_in = 0 AND dt.diver_id = ?)';
        variables = [
          Variable.withString(diverId),
          Variable.withString(diverId),
        ];
      } else {
        // No diver specified - only show built-in types
        diverJoinFilter = '';
        whereClause = 'WHERE dt.is_built_in = 1';
        variables = [];
      }

      final result = await _db.customSelect('''
        SELECT dt.*, COUNT(d.id) as dive_count
        FROM dive_types dt
        LEFT JOIN dive_dive_types ddt ON dt.id = ddt.dive_type_id
        LEFT JOIN dives d ON d.id = ddt.dive_id $diverJoinFilter
                         ${DiveStatsScope.and(alias: 'd')}
        $whereClause
        GROUP BY dt.id
        ORDER BY dt.sort_order, dt.name
      ''', variables: variables).get();

      return result
          .map(
            (row) => DiveTypeStatistic(
              diveType: domain.DiveTypeEntity(
                id: row.data['id'] as String,
                diverId: row.data['diver_id'] as String?,
                name: row.data['name'] as String,
                isBuiltIn: (row.data['is_built_in'] as int) == 1,
                sortOrder: row.data['sort_order'] as int,
                createdAt: DateTime.fromMillisecondsSinceEpoch(
                  row.data['created_at'] as int,
                ),
                updatedAt: DateTime.fromMillisecondsSinceEpoch(
                  row.data['updated_at'] as int,
                ),
                shortName: row.data['short_name'] as String?,
                showInDetailHeader:
                    (row.data['show_in_detail_header'] as int) == 1,
                showInListView: (row.data['show_in_list_view'] as int) == 1,
              ),
              diveCount: row.data['dive_count'] as int,
            ),
          )
          .toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dive type statistics',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Check if a dive type is in use
  Future<bool> isDiveTypeInUse(String id) async {
    try {
      final result = await _db
          .customSelect(
            '''
        -- stats-scope-exempt: deletion guard. Must see EVERY referencing
        -- dive, excluded ones included, or deleting this type would strand
        -- a foreign key on a dive the diver still has.
        SELECT COUNT(*) as count FROM dive_dive_types WHERE dive_type_id = ?
      ''',
            variables: [Variable.withString(id)],
          )
          .getSingle();
      return (result.data['count'] as int) > 0;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to check if dive type is in use: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Helpers
  // ============================================================================

  Future<int> _getMaxSortOrder() async {
    final result = await _db.customSelect('''
      SELECT MAX(sort_order) as max_order FROM dive_types
    ''').getSingleOrNull();
    return (result?.data['max_order'] as int?) ?? 0;
  }

  domain.DiveTypeEntity _mapRowToDiveType(DiveType row) {
    return domain.DiveTypeEntity(
      id: row.id,
      diverId: row.diverId,
      name: row.name,
      isBuiltIn: row.isBuiltIn,
      sortOrder: row.sortOrder,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
      shortName: row.shortName,
      showInDetailHeader: row.showInDetailHeader,
      showInListView: row.showInListView,
    );
  }
}

/// Dive type usage statistics
class DiveTypeStatistic {
  final domain.DiveTypeEntity diveType;
  final int diveCount;

  DiveTypeStatistic({required this.diveType, required this.diveCount});
}
