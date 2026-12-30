import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/features/cylinder_configs/data/repositories/cylinder_config_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_catalogue_answers.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/data/visibility/visibility_filter.dart';
import 'package:submersion/core/database/cylinder_volume_repair.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_source_stamp.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/text/fuzzy_match.dart' show foldForSearch;
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_location_move_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_share_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_tag_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_seller_links.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_seller_rules.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_color_queries.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_visibility_queries.dart';
import 'package:submersion/features/equipment/data/repositories/service_schedule_repository.dart';
import 'package:submersion/features/equipment/data/repositories/dive_gear_usage_sql.dart';
import 'package:submersion/features/equipment/data/repositories/tank_regulator_sql.dart';
import 'package:submersion/features/media/data/repositories/media_gear_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media_store/data/media_deletion_coordinator.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_dependency.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/equipment_sale.dart';
import 'package:submersion/features/equipment/domain/services/ownership_end.dart';
import 'package:submersion/features/equipment/domain/services/attribute_service_baselines.dart';
import 'package:submersion/features/equipment/domain/services/dive_sensor_summary_service.dart';
import 'package:submersion/features/equipment/domain/services/equipment_ownership.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/domain/entities/tank_extra_regulators.dart';
import 'package:submersion/features/equipment/data/repositories/cylinder_gear_links.dart';
import 'package:submersion/features/safety/data/repositories/incident_repository.dart';
import 'package:submersion/features/cylinder_passports/data/repositories/cylinder_fill_repository.dart';
import 'package:submersion/features/transmitters/data/repositories/transmitter_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_equipment_repository.dart';
import 'package:submersion/features/documents/data/repositories/document_repository.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';

/// The dives behind the item page's Dives and Dive Time rows: `d` happened,
/// carries the item `?1`, directly or through a tank, and belongs to the diver
/// `?2` when one is given. Each row reads a dive once however many ways it is
/// linked, which a join against `dive_tanks` would not.
final String _diveOnItemSql =
    '''
(EXISTS (SELECT 1 FROM dive_equipment de
                       WHERE de.dive_id = d.id AND de.equipment_id = ?1)
            OR EXISTS (SELECT 1 FROM dive_tanks dt
                       WHERE dt.dive_id = d.id AND dt.equipment_id = ?1)
            -- A regulator on a tank, first or extra (#3375).
            OR d.id IN (${tankRegulatorDiveIdsSql('?1')}))
          AND (?2 IS NULL OR d.diver_id = ?2)
          AND d.is_planned = 0''';

/// One item's exposure as [EquipmentRepository.getItemExposure] wires it:
/// its parent, its parts still fitted, whether it breathes a loop, and the
/// dives it was exposed on.
typedef ItemExposure = ({
  EquipmentItem? parent,
  List<EquipmentItem> fittedChildren,
  bool isRebreather,
  List<EquipmentExposureSample> samples,
});

class EquipmentRepository {
  /// Injectable seams mirror [SiteRepository]: tests hand in a coordinator
  /// over an in-memory queue, production builds the default. A redirecting
  /// GENERATIVE constructor (not a factory) so existing test fakes that
  /// `extends EquipmentRepository` keep their implicit super() call.
  EquipmentRepository({
    MediaRepository? mediaRepository,
    MediaDeletionCoordinator? mediaDeletionCoordinator,
  }) : this._(mediaRepository ?? MediaRepository(), mediaDeletionCoordinator);

  EquipmentRepository._(
    this._mediaRepository,
    MediaDeletionCoordinator? coordinator,
  ) : _mediaDeletionCoordinator =
          coordinator ??
          MediaDeletionCoordinator(
            mediaRepository: _mediaRepository,
            queue: () => MediaTransferQueueRepository(),
            // No worker kick from the data layer (provider cycles): queued
            // intents drain on the next connectivity event, app start, or
            // any other kick; the Verify Library sweep is the backstop.
          );

  final MediaRepository _mediaRepository;
  final MediaDeletionCoordinator _mediaDeletionCoordinator;
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  EquipmentVisibilityQueries get _visibility => EquipmentVisibilityQueries(_db);
  EquipmentColorQueries get _colors => EquipmentColorQueries(_db);
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(EquipmentRepository);

  /// Get all active equipment
  Future<List<EquipmentItem>> getActiveEquipment({String? diverId}) async {
    try {
      final query = _db.select(_db.equipment)
        // status is the user-visible retirement flag; legacy rows can carry
        // status=retired with isActive still true, so filter on both (#636).
        // "Sold" is the same kind of terminal status -- gear that has left
        // the kit -- so it drops out of the active list the same way, and
        // "Wanted" gear has not joined the kit yet (#2025). Gear the diver
        // does not own (#3326) is part of it while it is active.
        ..where(
          (t) =>
              t.isActive.equals(true) &
              t.status.isNotValue(EquipmentStatus.retired.name) &
              t.status.isNotValue(EquipmentStatus.sold.name) &
              t.status.isNotValue(EquipmentStatus.wanted.name),
        )
        ..orderBy([
          (t) => OrderingTerm.asc(t.type),
          (t) => OrderingTerm.asc(t.name.collate(Collate.noCase)),
        ]);

      VisibilityFilter.applyToEquipment(_db, query, diverId);

      final rows = await query.get();
      return await _mapRowsWithAttributes(
        sortedByText(rows, (r) => r.name, groupOf: (r) => r.type),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get active equipment',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get all retired equipment
  Future<List<EquipmentItem>> getRetiredEquipment({String? diverId}) async {
    try {
      // Either retirement marker counts, so items retired before the two
      // fields were kept in sync are still listed (#636). Sold gear is also
      // isActive=false but is not retired -- keep it out of this list so the
      // Sold status stays distinct. Wanted gear (#2025) and gear the diver
      // does not own (#3326) are inactive too and not retired either.
      final query = _db.select(_db.equipment)
        ..where(
          (t) =>
              (t.isActive.equals(false) |
                  t.status.equals(EquipmentStatus.retired.name)) &
              t.status.isNotValue(EquipmentStatus.sold.name) &
              t.status.isNotValue(EquipmentStatus.wanted.name) &
              t.status.isNotValue(EquipmentStatus.rental.name),
        )
        ..orderBy([(t) => OrderingTerm.asc(t.name.collate(Collate.noCase))]);

      VisibilityFilter.applyToEquipment(_db, query, diverId);

      final rows = await query.get();
      return await _mapRowsWithAttributes(sortedByText(rows, (r) => r.name));
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get retired equipment',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Emits whenever the `equipment` table changes so list providers can
  /// refresh after a sync or any other write.
  ///
  /// Deliberately NOT the assembly template: every clock evaluation hangs
  /// off this stream, and a membership edit changes no schedule or record.
  /// Assembly-aware providers follow
  /// EquipmentComponentRepository.watchComponentEdgeChanges instead.
  Stream<void> watchEquipmentChanges() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.equipment));

  /// Ticks when a dive computer or transmitter record changes, which can
  /// make an item a device's entry or stop it being one (issue #3676).
  Stream<void> watchDeviceRecordChanges() => _db.tableUpdates(
    TableUpdateQuery.onAllTables([_db.diveComputers, _db.transmitters]),
  );

  /// Ticks when any item's attributes change (a cell slot, an install
  /// date). `saveAttributes` and a sync pull write only
  /// `equipment_attributes`, which [watchEquipmentChanges] does not see.
  Stream<void> watchAttributeChanges() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.equipmentAttributes));

  /// Get all equipment
  ///
  /// [ids] narrows the read to those records (Global Search's few rows,
  /// issue #4247), on the same terms.
  Future<List<EquipmentItem>> getAllEquipment({
    String? diverId,
    List<String>? ids,
  }) async {
    if (ids != null && ids.isEmpty) return const [];
    try {
      final query = _db.select(_db.equipment)
        ..orderBy([
          (t) => OrderingTerm.asc(t.type),
          (t) => OrderingTerm.asc(t.name.collate(Collate.noCase)),
        ]);
      if (ids != null) query.where((t) => t.id.isIn(ids));

      VisibilityFilter.applyToEquipment(_db, query, diverId);

      final rows = await query.get();
      return await _mapRowsWithAttributes(
        sortedByText(rows, (r) => r.name, groupOf: (r) => r.type),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get all equipment',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get equipment by status
  Future<List<EquipmentItem>> getEquipmentByStatus(
    EquipmentStatus status, {
    String? diverId,
  }) async {
    try {
      // The Retired filter also matches legacy rows that only ever had
      // isActive flipped, so nothing becomes unreachable in the UI (#636) --
      // but not sold, wanted (#2025) or not owned (#3326) gear, which are
      // isActive=false yet have their own status.
      final query = _db.select(_db.equipment)
        ..where(
          (t) => status == EquipmentStatus.retired
              ? (t.status.equals(status.name) | t.isActive.equals(false)) &
                    t.status.isNotValue(EquipmentStatus.sold.name) &
                    t.status.isNotValue(EquipmentStatus.wanted.name) &
                    t.status.isNotValue(EquipmentStatus.rental.name)
              : t.status.equals(status.name),
        )
        ..orderBy([
          (t) => OrderingTerm.asc(t.type),
          (t) => OrderingTerm.asc(t.name.collate(Collate.noCase)),
        ]);

      VisibilityFilter.applyToEquipment(_db, query, diverId);

      final rows = await query.get();
      return await _mapRowsWithAttributes(
        sortedByText(rows, (r) => r.name, groupOf: (r) => r.type),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get equipment by status: ${status.name}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get equipment by ID
  Future<EquipmentItem?> getEquipmentById(String id) async {
    try {
      final query = _db.select(_db.equipment)..where((t) => t.id.equals(id));

      final row = await query.getSingleOrNull();
      if (row == null) return null;
      return _mapRowToEquipment(
        row,
        attributes: await getAttributesForEquipment(id),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get equipment by id: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Active items installed in [parentId] (O2 cells, batteries).
  Future<List<EquipmentItem>> getChildEquipment(
    String parentId, {
    bool includeRetired = false,
  }) async {
    final rows =
        await (_db.select(_db.equipment)
              ..where(
                (t) =>
                    t.parentEquipmentId.equals(parentId) &
                    (includeRetired
                        ? const Constant(true)
                        : t.isActive.equals(true)),
              )
              ..orderBy([
                (t) => OrderingTerm.asc(t.name.collate(Collate.noCase)),
              ]))
            .get();
    return _mapRowsWithAttributes(sortedByText(rows, (r) => r.name));
  }

  /// Get multiple equipment items by IDs
  Future<List<EquipmentItem>> getEquipmentByIds(List<String> ids) async {
    if (ids.isEmpty) return [];

    try {
      final query = _db.select(_db.equipment)..where((t) => t.id.isIn(ids));

      final rows = await query.get();
      return await _mapRowsWithAttributes(rows);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get equipment by ids',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The members of a set, in [ids] order, that applying it gives
  /// [diverId]'s dive: every member except one another profile owns and
  /// does not share with [diverId] (issue #2046, "applying the set skips
  /// them"). Ownerless or missing rows apply as they always have. Every
  /// set-application path (dive edit, download and import defaulting, the
  /// computer-set linker, the planner) goes through this.
  Future<List<String>> usableSetMemberIds(List<String> ids, String diverId) =>
      _visibility.usableSetMemberIds(ids, diverId);

  /// Whether [diverId] owns [equipmentId] or holds a share of it.
  Future<bool> isVisibleTo(String equipmentId, String diverId) async =>
      (await visibleIdsAmong([equipmentId], diverId)).isNotEmpty;

  /// The subset of [ids] visible to [diverId] (owned or shared).
  Future<Set<String>> visibleIdsAmong(Iterable<String> ids, String diverId) =>
      _visibility.visibleIdsAmong(ids, diverId);

  /// The off-palette colours on [diverId]'s own gear, newest first (issue
  /// #4537); see [EquipmentColorQueries.gearColors].
  Future<List<String>> getGearColors(String? diverId) =>
      _colors.gearColors(diverId);

  /// Create new equipment. With [notify] false the caller notifies sync once
  /// its own transaction commits, as [createEquipmentWithTags] does.
  Future<EquipmentItem> createEquipment(
    EquipmentItem item, {
    bool notify = true,
  }) async {
    // Only Sold gear has a sale (issue #6254).
    final equipment = withSaleRules(item);
    try {
      // One seller at most (issue #5140).
      await applySellerRules(_db, stored: null, next: equipment);
      _log.info('Creating equipment: ${equipment.name}');
      final id = equipment.id.isEmpty ? _uuid.v4() : equipment.id;
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db
          .into(_db.equipment)
          .insert(
            EquipmentCompanion(
              id: Value(id),
              diverId: Value(equipment.diverId),
              name: Value(equipment.name),
              type: Value(equipment.type.name),
              brand: Value(equipment.brand),
              model: Value(equipment.model),
              serialNumber: Value(equipment.serialNumber),
              status: Value(equipment.status.name),
              purchaseDate: Value(
                equipment.purchaseDate?.millisecondsSinceEpoch,
              ),
              purchasePrice: Value(equipment.purchasePrice),
              purchaseCurrency: Value(equipment.purchaseCurrency),
              lastServiceDate: Value(
                equipment.lastServiceDate?.millisecondsSinceEpoch,
              ),
              serviceIntervalDays: Value(equipment.serviceIntervalDays),
              notes: Value(equipment.notes),
              isActive: Value(equipment.isActive),
              customReminderEnabled: Value(equipment.customReminderEnabled),
              customReminderDays: Value(
                equipment.customReminderDays != null
                    ? jsonEncode(equipment.customReminderDays)
                    : null,
              ),
              parentEquipmentId: Value(equipment.parentEquipmentId),
              catalogueId: Value(equipment.catalogueId),
              catalogueAnswers: Value(equipment.catalogueAnswers.encode()),
              sellerBuddyId: Value(equipment.sellerBuddyId),
              sellerDiveCenterId: Value(equipment.sellerDiveCenterId),
              buyerBuddyId: Value(equipment.buyerBuddyId),
              buyerDiveCenterId: Value(equipment.buyerDiveCenterId),
              salePrice: Value(equipment.salePrice),
              saleCurrency: Value(equipment.saleCurrency),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );

      await saveAttributes(id, equipment.attributes);

      await _syncRepository.markRecordPending(
        entityType: 'equipment',
        recordId: id,
        localUpdatedAt: now,
      );
      if (notify) SyncEventBus.notifyLocalChange();

      // Seed service clocks for kinds flagged auto-attach (hydro/VIP for
      // tanks, reg service for regulators, ...). Best-effort: the equipment
      // row is already committed and marked pending above, so a failure here
      // must not rethrow and make the caller treat the whole create as failed
      // (which could prompt a retry and duplicate the item). The clocks can be
      // added manually later; log and continue.
      // Each step is caught on its own so one failing does not skip the
      // other, and so the log names the step that actually failed.
      // A rental gets them too, though none is read while it is one (#5838):
      // gear the diver later buys has its clocks at once (#3326).
      try {
        await ServiceScheduleRepository().autoAttachForEquipment(
          equipmentId: id,
          type: equipment.type,
          diverId: equipment.diverId,
          notify: notify,
        );
      } catch (e, stackTrace) {
        _log.error(
          'Auto-attach of default service clocks failed for equipment $id; '
          'the equipment was still created',
          error: e,
          stackTrace: stackTrace,
        );
      }
      try {
        await ServiceScheduleRepository().applyBaselines(
          id,
          attributeServiceBaselines(current: equipment.attributes),
          notify: notify,
        );
      } catch (e, stackTrace) {
        _log.error(
          'Setting service clock baselines from the inspection dates failed '
          'for equipment $id; the equipment was still created',
          error: e,
          stackTrace: stackTrace,
        );
      }
      try {
        await _attachLegacyIntervalClock(id, equipment, notify: notify);
      } catch (e, stackTrace) {
        _log.error(
          'Mirroring the legacy service interval onto the ledger failed for '
          'equipment $id; the equipment was still created',
          error: e,
          stackTrace: stackTrace,
        );
      }

      _log.info('Created equipment with id: $id');
      return equipment.copyWith(
        id: id,
        attributes: await getAttributesForEquipment(id),
        createdAt: DateTime.fromMillisecondsSinceEpoch(now),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to create equipment: ${equipment.name}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Mirror a legacy single-clock interval onto the service ledger.
  ///
  /// The ledger is the only source the due-service surfaces read, and the
  /// legacy `serviceIntervalDays` column has no editor left in the app -- but
  /// UDDF import still carries one, so an imported item would otherwise land
  /// with an interval nothing evaluates. The deterministic
  /// `legacy-svc-<equipment id>` id and General service kind match the v122
  /// and v131 migrations, so an item that arrives by import and the same item
  /// that arrives by migration or sync converge on one clock, not two.
  Future<void> _attachLegacyIntervalClock(
    String id,
    EquipmentItem equipment, {
    required bool notify,
  }) async {
    final intervalDays = equipment.serviceIntervalDays;
    if (intervalDays == null) return;
    final scheduleId = 'legacy-svc-$id';
    final repository = ServiceScheduleRepository();
    final existing = await repository.getSchedulesForEquipment(id);
    if (existing.any((s) => s.id == scheduleId)) return;
    final now = DateTime.now();
    await repository.createSchedule(
      ServiceSchedule(
        id: scheduleId,
        equipmentId: id,
        serviceKindId: 'general-service',
        intervalDays: intervalDays,
        anchorDate: equipment.lastServiceDate,
        createdAt: now,
        updatedAt: now,
      ),
      notify: notify,
    );
  }

  /// Runs [action] in one database transaction, so an edit built from
  /// several calls here commits all or nothing. [updateEquipment] is atomic
  /// on its own; [createEquipment] seeds its clocks outside its writes.
  Future<T> transaction<T>(Future<T> Function() action) =>
      _db.transaction(action);

  /// Links item [id] to equipment catalogue record [catalogueId] (or
  /// unlinks it with null) and stores [answers] (issue #5118). The only
  /// write of either: [updateEquipment] never touches them, so a path that
  /// rebuilds an item whole cannot drop its link. What [answers] remember
  /// seeing of any record but [catalogueId] is dropped (issue #5218): only
  /// the linked record has a remembered view.
  Future<void> setCatalogueLink(
    String id, {
    required String? catalogueId,
    required EquipmentCatalogueAnswers answers,
    bool notify = true,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await (_db.update(_db.equipment)..where((t) => t.id.equals(id))).write(
      EquipmentCompanion(
        catalogueId: Value(catalogueId),
        catalogueAnswers: Value(answers.withSeenOnlyFor(catalogueId).encode()),
        updatedAt: Value(now),
      ),
    );
    await _syncRepository.markRecordPending(
      entityType: 'equipment',
      recordId: id,
      localUpdatedAt: now,
    );
    if (notify) SyncEventBus.notifyLocalChange();
  }

  /// Update equipment. [notify] as for [createEquipment].
  Future<void> updateEquipment(EquipmentItem item, {bool notify = true}) async {
    try {
      _log.info('Updating equipment: ${item.id}');
      final now = DateTime.now().millisecondsSinceEpoch;

      // One transaction: a clock baseline that fails to save must not leave
      // its date stored, or a retry would see the date as unchanged and
      // never anchor the clock (issue #3662).
      await _db.transaction(() async {
        // A retailer changed by anything but the Seller field drops the
        // seller links (issue #5140), judged against the row as this
        // transaction reads it. And only Sold gear has a sale (#6254).
        final equipment = withSaleRules(
          await applySellerRules(
            _db,
            stored: await getEquipmentById(item.id),
            next: item,
          ),
        );
        await (_db.update(
          _db.equipment,
        )..where((t) => t.id.equals(equipment.id))).write(
          EquipmentCompanion(
            name: Value(equipment.name),
            type: Value(equipment.type.name),
            brand: Value(equipment.brand),
            model: Value(equipment.model),
            serialNumber: Value(equipment.serialNumber),
            status: Value(equipment.status.name),
            purchaseDate: Value(equipment.purchaseDate?.millisecondsSinceEpoch),
            purchasePrice: Value(equipment.purchasePrice),
            purchaseCurrency: Value(equipment.purchaseCurrency),
            lastServiceDate: Value(
              equipment.lastServiceDate?.millisecondsSinceEpoch,
            ),
            serviceIntervalDays: Value(equipment.serviceIntervalDays),
            notes: Value(equipment.notes),
            isActive: Value(equipment.isActive),
            customReminderEnabled: Value(equipment.customReminderEnabled),
            customReminderDays: Value(
              equipment.customReminderDays != null
                  ? jsonEncode(equipment.customReminderDays)
                  : null,
            ),
            parentEquipmentId: Value(equipment.parentEquipmentId),
            sellerBuddyId: Value(equipment.sellerBuddyId),
            sellerDiveCenterId: Value(equipment.sellerDiveCenterId),
            buyerBuddyId: Value(equipment.buyerBuddyId),
            buyerDiveCenterId: Value(equipment.buyerDiveCenterId),
            salePrice: Value(equipment.salePrice),
            saleCurrency: Value(equipment.saleCurrency),
            updatedAt: Value(now),
          ),
        );
        final previous = await saveAttributes(
          equipment.id,
          equipment.attributes,
        );
        await _syncRepository.markRecordPending(
          entityType: 'equipment',
          recordId: equipment.id,
          localUpdatedAt: now,
        );
        // Only a date entered, changed or cleared here moves a clock
        // (issue #3662).
        await ServiceScheduleRepository().applyBaselines(
          equipment.id,
          attributeServiceBaselines(
            current: equipment.attributes,
            previous: previous,
          ),
          cleared: clearedServiceBaselines(
            current: equipment.attributes,
            previous: previous,
          ),
          notify: false,
        );
        // Inside the save: the device's name and notes move with the item's
        // (issue #3676).
        await _mirrorNameToDevices(equipment, now);
      });
      if (notify) SyncEventBus.notifyLocalChange();
      _log.info('Updated equipment: ${item.id}');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update equipment: ${item.id}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Whether item [id] is a dive computer's or a transmitter's one entry
  /// (issue #3676): a device record names it.
  Future<bool> hasDeviceRecord(String id) async {
    final computer =
        await (_db.select(_db.diveComputers)
              ..where((t) => t.equipmentId.equals(id))
              ..limit(1))
            .getSingleOrNull();
    if (computer != null) return true;
    final key =
        await (_db.select(_db.transmitters)
              ..where((t) => t.transmitterEquipmentId.equals(id))
              ..limit(1))
            .getSingleOrNull();
    return key != null;
  }

  /// A device's item is its one entry (issue #3676): its name and notes are
  /// the dive computer's, and its name is the transmitter rows' label, so
  /// anything that still reads those columns (a data-source label, a tank
  /// name the registry stamps) shows the same text. Only rows that differ
  /// are written, and each is staged.
  Future<void> _mirrorNameToDevices(EquipmentItem item, int now) async {
    final computers =
        await (_db.select(_db.diveComputers)..where(
              (t) =>
                  t.equipmentId.equals(item.id) &
                  (t.name.equals(item.name).not() |
                      t.notes.equals(item.notes).not()),
            ))
            .get();
    for (final c in computers) {
      await (_db.update(
        _db.diveComputers,
      )..where((t) => t.id.equals(c.id))).write(
        DiveComputersCompanion(
          name: Value(item.name),
          notes: Value(item.notes),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'diveComputers',
        recordId: c.id,
        localUpdatedAt: now,
      );
    }
    final keys =
        await (_db.select(_db.transmitters)..where(
              (t) =>
                  t.transmitterEquipmentId.equals(item.id) &
                  t.label.equals(item.name).not(),
            ))
            .get();
    for (final k in keys) {
      await (_db.update(
        _db.transmitters,
      )..where((t) => t.id.equals(k.id))).write(
        TransmittersCompanion(label: Value(item.name), updatedAt: Value(now)),
      );
      await _syncRepository.markRecordPending(
        entityType: 'transmitters',
        recordId: k.id,
        localUpdatedAt: now,
      );
    }
  }

  /// Creates [equipment] and gives it exactly [tagIds] (issue #1942), in one
  /// transaction: a tag write that fails leaves no item behind, and the
  /// best-effort service clocks [createEquipment] seeds roll back with it.
  ///
  /// The tag links are clockless children of the item: only the junction
  /// rows are marked pending, never the row again (#1769). Sync hears of the
  /// save once, after it commits. The demo data seeder uses it to create
  /// tagged gear.
  Future<EquipmentItem> createEquipmentWithTags(
    EquipmentItem equipment,
    List<String> tagIds,
  ) async {
    final created = await transaction(() async {
      final item = await createEquipment(equipment, notify: false);
      await EquipmentTagRepository().replaceTags(
        item.id,
        tagIds,
        notify: false,
      );
      return item;
    });
    SyncEventBus.notifyLocalChange();
    return created;
  }

  /// Splits a dying item's attachments (issue #1517): rows only this item
  /// referenced die with it, rows a dive or site still needs survive with
  /// equipment_id cleared and an HLC stamp -- which a silent FK SET NULL
  /// never produces, so without this the unlink would not propagate to the
  /// diver's other devices.
  Future<void> _cascadeMediaForEquipmentDeletion(
    List<String> ids, {
    bool holdRemoteMedia = false,
  }) async {
    final split = await _mediaRepository.partitionMediaForEquipmentDeletion(
      ids,
    );
    if (split.doomed.isNotEmpty) {
      await _mediaDeletionCoordinator.deleteMediaItems(
        split.doomed,
        holdRemoteDelete: holdRemoteMedia,
      );
    }
    if (split.unlinkIds.isNotEmpty) {
      await _mediaRepository.unlinkMediaFromDeletedEquipment(
        split.unlinkIds,
        ids,
      );
    }
  }

  /// The dive computer and transmitter records an item is the one entry
  /// for (issue #3676), deleted with it through their own repositories.
  Future<void> _deleteDevicesOf(String itemId) async {
    final computers = await (_db.select(
      _db.diveComputers,
    )..where((t) => t.equipmentId.equals(itemId))).get();
    for (final c in computers) {
      await DiveComputerRepository().deleteComputer(c.id);
    }
    final keys = await (_db.select(
      _db.transmitters,
    )..where((t) => t.transmitterEquipmentId.equals(itemId))).get();
    for (final k in keys) {
      await TransmitterRepository().delete(k.id);
    }
  }

  /// Delete equipment. Service schedules, service records, assembly
  /// component rows, tag links, shares and share events are first-class
  /// synced children
  /// cascade-deleted by SQLite, but cascades emit no deletion-log entries, so
  /// each is tombstoned explicitly (mirrors EquipmentSetRepository.deleteSet).
  /// Cylinders linked to the item are cleared and staged for sync.
  ///
  /// [holdRemoteMedia] leaves the media's remote blobs alone for now, for a
  /// delete that can still go back.
  Future<void> deleteEquipment(String id, {bool holdRemoteMedia = false}) =>
      ChangeLogScope.bulk(
        DatabaseService.instance.databaseOrNull,
        label: ChangeLogLabels.deletedRecord,
        body: () => _deleteEquipmentInner(id, holdRemoteMedia: holdRemoteMedia),
      );

  Future<void> _deleteEquipmentInner(
    String id, {
    required bool holdRemoteMedia,
  }) async {
    try {
      _log.info('Deleting equipment: $id');
      // Attachments first, outside the transaction: the coordinator's queue
      // writes live in another database, so no cross-DB transaction exists
      // and every step is individually idempotent/tombstoned. Same shape and
      // same reasoning as SiteRepository's media cascade.
      await _cascadeMediaForEquipmentDeletion([
        id,
      ], holdRemoteMedia: holdRemoteMedia);
      // One delete for a device and its item (issue #3676): the dive
      // computer or transmitter rows behind it go first, each through its
      // own repository so it is tombstoned and its dives are kept.
      await _deleteDevicesOf(id);
      await _db.transaction(() async {
        // Its documents go with it, tombstoned (issue #2613).
        await DocumentRepository().deleteForOwner(
          DocumentOwnerKind.equipment,
          id,
        );
        final schedules = await (_db.select(
          _db.serviceSchedules,
        )..where((t) => t.equipmentId.equals(id))).get();
        final records = await (_db.select(
          _db.serviceRecords,
        )..where((t) => t.equipmentId.equals(id))).get();
        // Assembly rows in both directions: this item as a parent and as a
        // part (issue #1487). Cascaded away by SQLite, so tombstoned here.
        final componentRows =
            await (_db.select(_db.equipmentComponents)..where(
                  (t) =>
                      t.parentEquipmentId.equals(id) |
                      t.componentEquipmentId.equals(id),
                ))
                .get();
        // Twin set pairings naming the item from either side (issue
        // #4242): cascaded away by SQLite, so tombstoned here.
        final pairingRows =
            await (_db.select(_db.cylinderPairings)..where(
                  (t) => t.cylinderAId.equals(id) | t.cylinderBId.equals(id),
                ))
                .get();
        // Gear check-ins are a synced root of their own, also cascaded
        // away by SQLite (condition phase 3a), so tombstoned here too.
        final observations = await (_db.select(
          _db.equipmentObservations,
        )..where((t) => t.equipmentId.equals(id))).get();
        // Condition findings sync too and go by the same cascade (condition
        // phase 3b); the device-local review marker needs no tombstone.
        final findings = await (_db.select(
          _db.equipmentFindings,
        )..where((t) => t.equipmentId.equals(id))).get();
        // Incidents naming the item stay; their gear link is staged, not
        // just nulled by SQLite.
        await IncidentRepository().unlinkFromDeletedEquipment(id);
        // Registry rows naming the item (as a cylinder or a transmitter)
        // stay; the link is staged, not just nulled.
        await TransmitterRepository().unlinkFromDeletedEquipment(id);
        // Configuration cylinders naming it as their transmitter (issue
        // #5323) stay; the link is staged, not just nulled.
        await CylinderConfigRepository().unlinkFromDeletedEquipment(id);
        // Fill history keeps its passport id and drops the gear link, staged
        // for sync; "Link an existing tag" restores it on a new row.
        await CylinderFillRepository().unlinkFromDeletedEquipment(id);
        // Cylinders linked to this item, as their own gear or the regulator
        // they were breathed from: cleared, and each tank staged for sync.
        await clearCylinderGearLinks(_db, _syncRepository, [
          id,
        ], now: DateTime.now().millisecondsSinceEpoch);
        // Tag links (issue #1942): deleted and tombstoned before the row, so
        // the cascade finds nothing and every peer drops them too.
        await EquipmentTagRepository().deleteLinksForEquipment(id);
        // Shares and their event log (issue #2046): deleted and tombstoned
        // before the row, like the tag links, so every peer drops them too.
        await EquipmentShareRepository().deleteForEquipment(id);
        // Trip packing links (issue #2338), tombstoned like the shares.
        await TripEquipmentRepository().deleteForEquipment(id);
        // Location history (v268), tombstoned like the shares.
        await EquipmentLocationMoveRepository().deleteForEquipment(id);
        // Photos it is linked to (issue #5046): the links go, tombstoned;
        // the photos stay.
        await MediaGearRepository().deleteForEquipment(id);
        await (_db.delete(_db.equipment)..where((t) => t.id.equals(id))).go();
        for (final s in schedules) {
          await _syncRepository.logDeletion(
            entityType: 'serviceSchedules',
            recordId: s.id,
          );
        }
        for (final r in records) {
          await _syncRepository.logDeletion(
            entityType: 'serviceRecords',
            recordId: r.id,
          );
        }
        for (final c in componentRows) {
          await _syncRepository.logDeletion(
            entityType: 'equipmentComponents',
            recordId: c.id,
          );
        }
        for (final p in pairingRows) {
          await _syncRepository.logDeletion(
            entityType: 'cylinderPairings',
            recordId: p.id,
          );
        }
        for (final o in observations) {
          await _syncRepository.logDeletion(
            entityType: 'equipmentObservations',
            recordId: o.id,
          );
        }
        for (final f in findings) {
          await _syncRepository.logDeletion(
            entityType: 'equipmentFindings',
            recordId: f.id,
          );
        }
        await _syncRepository.logDeletion(
          entityType: 'equipment',
          recordId: id,
        );
      });
      SyncEventBus.notifyLocalChange();
      _log.info('Deleted equipment: $id');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete equipment: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Deletes [id] only when [actingDiverId] owns it; delete is owner-only
  /// (issue #2046), so a profile the item is shared with gets false and
  /// nothing changes. A null [actingDiverId] (no diver profile exists) or an
  /// ownerless item deletes as [deleteEquipment] does.
  Future<bool> deleteOwnedEquipment(
    String id, {
    required String? actingDiverId,
    bool holdRemoteMedia = false,
  }) async {
    final item = await getEquipmentById(id);
    if (item != null && !canDeleteEquipment(item, actingDiverId)) return false;
    await deleteEquipment(id, holdRemoteMedia: holdRemoteMedia);
    return true;
  }

  /// Mark equipment as serviced
  Future<void> markAsServiced(String id) async {
    try {
      final now = DateTime.now();
      await (_db.update(_db.equipment)..where((t) => t.id.equals(id))).write(
        EquipmentCompanion(
          lastServiceDate: Value(now.millisecondsSinceEpoch),
          updatedAt: Value(now.millisecondsSinceEpoch),
        ),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to mark equipment as serviced: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Retire equipment. For gear the diver does not own (issue #3326) that is
  /// turning its Keep with my gear switch off: it stays not owned, and has no
  /// day it left them.
  Future<void> retireEquipment(String id) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      // Write BOTH retirement fields: status is the user-visible flag and
      // what the Retired filter and getActiveEquipment read, isActive is
      // the legacy one. Flipping only isActive left items invisible under
      // the Retired filter (#636).
      // One transaction: the end of ownership (issue #5588) is never left
      // behind without the retirement staged for sync, nor the other way.
      final written = await _db.transaction(() async {
        final before = await (_db.select(
          _db.equipment,
        )..where((t) => t.id.equals(id))).getSingleOrNull();
        // An item gone already (deleted by a sync) gets no orphan date.
        if (before == null) return false;
        final notOwned = before.status == EquipmentStatus.rental.name;
        final rows =
            await (_db.update(
              _db.equipment,
            )..where((t) => t.id.equals(id))).write(
              EquipmentCompanion(
                isActive: const Value(false),
                status: notOwned
                    ? const Value.absent()
                    : Value(EquipmentStatus.retired.name),
                updatedAt: Value(now),
              ),
            );
        if (rows == 0) return false;
        await clearEquipmentSale(_db, _syncRepository, [id]);
        if (!notOwned) {
          // A date on gear that was already gone (Lost, then retired) is the
          // real one; on gear still owned it is stale (issue #5588).
          final beforeStatus = EquipmentStatus.values
              .asNameMap()[before.status];
          await _stampOwnershipEnd(
            id,
            now,
            keepExisting:
                beforeStatus != null &&
                endsOwnership(
                  EquipmentItem.effectiveStatusOf(
                    beforeStatus,
                    isActive: before.isActive,
                  ),
                ),
          );
        }
        // Retiring is a real edit to the row, so it has to be staged for
        // sync like create/update -- otherwise the item stays active on
        // every other device, which now also hides it from the active-gear
        // queries.
        await _syncRepository.markRecordPending(
          entityType: 'equipment',
          recordId: id,
          localUpdatedAt: now,
        );
        return true;
      });
      if (written) SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to retire equipment: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Records today as the day [id] left the diver's hands (issue #5588).
  /// With [keepExisting], a date already there stays: the item was gone
  /// before and the diver may have entered the real one. Staged for sync
  /// like any attribute write.
  Future<void> _stampOwnershipEnd(
    String id,
    int nowMs, {
    required bool keepExisting,
  }) async {
    final rowId = EquipmentAttribute.curatedId(
      id,
      EquipmentAttrKeys.ownershipEndDate,
    );
    final existing = await (_db.select(
      _db.equipmentAttributes,
    )..where((t) => t.id.equals(rowId))).getSingleOrNull();
    if (keepExisting && existing?.valueNum != null) return;
    final now = DateTime.fromMillisecondsSinceEpoch(nowMs);
    final day = DateTime(now.year, now.month, now.day);
    await _db
        .into(_db.equipmentAttributes)
        .insertOnConflictUpdate(
          EquipmentAttributesCompanion(
            id: Value(rowId),
            equipmentId: Value(id),
            attrKey: const Value(EquipmentAttrKeys.ownershipEndDate),
            isCustom: const Value(false),
            valueNum: Value(day.millisecondsSinceEpoch.toDouble()),
            createdAt: Value(existing?.createdAt ?? nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    await _syncRepository.markRecordPending(
      entityType: 'equipmentAttributes',
      recordId: rowId,
      localUpdatedAt: nowMs,
    );
  }

  /// Drops [id]'s end of ownership (issue #5588), for an item back in hand.
  Future<void> _clearOwnershipEnd(String id) async {
    final rowId = EquipmentAttribute.curatedId(
      id,
      EquipmentAttrKeys.ownershipEndDate,
    );
    final deleted = await (_db.delete(
      _db.equipmentAttributes,
    )..where((t) => t.id.equals(rowId))).go();
    if (deleted == 0) return;
    await _syncRepository.logDeletion(
      entityType: 'equipmentAttributes',
      recordId: rowId,
    );
  }

  /// Sets [status] on every item in [ids], for the status offer after a
  /// location move. Only ever In Service, Loaned Out or Active, so the items
  /// stay active: is_active pairs with retired and sold only (#636).
  Future<void> setStatusForMany(
    Iterable<String> ids,
    EquipmentStatus status,
  ) async {
    final list = ids.toSet().toList();
    if (list.isEmpty) return;
    assert(
      status != EquipmentStatus.retired && status != EquipmentStatus.sold,
      'Retire through retireEquipment, which also clears is_active',
    );
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        await (_db.update(_db.equipment)..where((t) => t.id.isIn(list))).write(
          EquipmentCompanion(
            status: Value(status.name),
            isActive: const Value(true),
            updatedAt: Value(now),
          ),
        );
        await clearEquipmentSale(_db, _syncRepository, list);
        for (final id in list) {
          // Lost gear found again is back in hand (issue #5588).
          if (!EquipmentItem.endsOwnershipStatuses.contains(status)) {
            await _clearOwnershipEnd(id);
          }
          await _syncRepository.markRecordPending(
            entityType: 'equipment',
            recordId: id,
            localUpdatedAt: now,
          );
        }
      });
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set status ${status.name} on ${list.length} items',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Retires [old] and creates its successor in the same parent and slot
  /// (condition phase 4a): same diver, type, name, brand and model, the
  /// `cell_slot` attribute when present, `installed_date` set to [now];
  /// serial, notes and purchase details start empty because it is a new
  /// part. Both rows are staged for sync. Returns the new item.
  ///
  /// The stored row decides, not the caller's copy: an item that no longer
  /// exists or has no parent throws [ArgumentError], one already retired
  /// throws [StateError], and nothing is written. The create and the retire
  /// share one transaction, so a failure in either leaves neither behind
  /// and watchers see the swap as one change, never two active parts in
  /// the slot.
  ///
  /// [now] is only the successor's install date, which the diver may
  /// backdate. The rows' own timestamps stay on the real clock, since the
  /// sync clock must never move backwards.
  Future<EquipmentItem> replaceChild(EquipmentItem old, {DateTime? now}) async {
    final stamp = now ?? DateTime.now();
    return _db.transaction(() async {
      final current = await getEquipmentById(old.id);
      if (current == null) {
        throw ArgumentError.value(old.id, 'old', 'No such equipment');
      }
      final parentId = current.parentEquipmentId;
      if (parentId == null) {
        throw ArgumentError.value(old.id, 'old', 'Not a child part');
      }
      // isFitted, not isActive: a legacy row can be retired or sold with
      // isActive left true, and the repository treats both as gone.
      if (!current.isFitted) {
        throw StateError('Equipment ${old.id} is already retired');
      }
      // The successor is the same kind of part, so its physical spec carries
      // over (a cell's slot, a battery's chemistry and rechargeability).
      // Its install date, identifier and purchase record are its own.
      final specKeys = {
        for (final def in EquipmentAttributeCatalog.attributesFor(current.type))
          if (def.group == AttributeGroup.spec &&
              def.key != EquipmentAttrKeys.installedDate &&
              def.key != EquipmentAttrKeys.identifier)
            def.key,
      };
      final successor = EquipmentItem(
        id: '',
        diverId: current.diverId,
        name: current.name,
        type: current.type,
        brand: current.brand,
        model: current.model,
        parentEquipmentId: parentId,
        attributes: [
          for (final a in current.attributes)
            if (!a.isCustom && specKeys.contains(a.key))
              EquipmentAttribute.curated(
                equipmentId: '',
                key: a.key,
                valueText: a.valueText,
                valueNum: a.valueNum,
                valueUnit: a.valueUnit,
              ),
          EquipmentAttribute.curated(
            equipmentId: '',
            key: EquipmentAttrKeys.installedDate,
            valueNum: stamp.millisecondsSinceEpoch.toDouble(),
          ),
        ],
      );
      final created = await createEquipment(successor);
      await retireEquipment(current.id);
      return created;
    });
  }

  /// Reactivate equipment. For gear the diver does not own (issue #3326) that
  /// is turning its Keep with my gear switch on; it stays not owned.
  Future<void> reactivateEquipment(String id) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      // Clear a terminal status (retired / sold) on the way back in, but
      // leave any other status (needsService, inService, loaned) alone --
      // reactivating is not the same as declaring the item serviceable
      // (#636). Left as-is, a reactivated sold/retired row would stay
      // hidden from the active list, which reads the status too.
      final current = await (_db.select(
        _db.equipment,
      )..where((t) => t.id.equals(id))).getSingleOrNull();
      // Wanted gear is not owned yet (#2025): reactivating would leave a
      // wishlist row flagged active. Buying it is the header block's Mark
      // purchased, saved with the item's sitting.
      if (current == null || current.status == EquipmentStatus.wanted.name) {
        return;
      }
      final clearsTerminalStatus =
          current.status == EquipmentStatus.retired.name ||
          current.status == EquipmentStatus.sold.name;
      await _db.transaction(() async {
        await (_db.update(_db.equipment)..where((t) => t.id.equals(id))).write(
          EquipmentCompanion(
            isActive: const Value(true),
            status: clearsTerminalStatus
                ? Value(EquipmentStatus.active.name)
                : const Value.absent(),
            updatedAt: Value(now),
          ),
        );
        await clearEquipmentSale(_db, _syncRepository, [id]);
        // Back in hand, so no longer gone (issue #5588); lost gear stays
        // lost.
        final after = clearsTerminalStatus
            ? EquipmentStatus.active
            : EquipmentStatus.values.asNameMap()[current.status];
        if (!EquipmentItem.endsOwnershipStatuses.contains(after)) {
          await _clearOwnershipEnd(id);
        }
        await _syncRepository.markRecordPending(
          entityType: 'equipment',
          recordId: id,
          localUpdatedAt: now,
        );
      });
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to reactivate equipment: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get all active equipment with service due dates for notification scheduling
  Future<List<EquipmentItem>> getEquipmentWithServiceDates({
    String? diverId,
  }) async {
    try {
      final query = _db.select(_db.equipment)
        ..where((t) => t.isActive.equals(true))
        ..where((t) => t.lastServiceDate.isNotNull())
        ..where((t) => t.serviceIntervalDays.isNotNull());

      VisibilityFilter.applyToEquipment(_db, query, diverId);

      final rows = await query.get();
      return await _mapRowsWithAttributes(rows);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get equipment with service dates',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Search equipment by name, brand, model, serial number or tag name
  /// (issue #1942). Each item comes back once, however many of its tags
  /// match.
  Future<List<EquipmentItem>> searchEquipment(
    String query, {
    String? diverId,
  }) async {
    try {
      final searchTerm = '%${foldForSearch(query)}%';
      // Qualified: tags has a diver_id and a name column too. Owned or
      // shared with [diverId] (issue #2046).
      final visibility = VisibilityFilter.equipmentSqlFragment(
        tableAlias: 'e',
        diverId: diverId,
        conjunction: 'AND',
      );
      final variables = [
        Variable.withString(searchTerm),
        Variable.withString(searchTerm),
        Variable.withString(searchTerm),
        Variable.withString(searchTerm),
        Variable.withString(searchTerm),
        ...visibility.variables,
      ];

      final results = await _db.customSelect('''
        SELECT DISTINCT e.* FROM equipment e
        LEFT JOIN equipment_tags et ON et.equipment_id = e.id
        LEFT JOIN tags t ON t.id = et.tag_id
        WHERE (search_fold(e.name) LIKE ?
           OR search_fold(e.brand) LIKE ?
           OR search_fold(e.model) LIKE ?
           OR search_fold(e.serial_number) LIKE ?
           OR search_fold(t.name) LIKE ?)
        ${visibility.whereClause}
        ORDER BY e.is_active DESC, e.type ASC, e.name COLLATE NOCASE ASC
      ''', variables: variables).get();

      final ordered = sortedByText(
        results,
        (r) => r.data['name'] as String,
        groupOf: (r) => (r.data['is_active'], r.data['type']),
      );
      final items = ordered.map((row) {
        return EquipmentItem(
          id: row.data['id'] as String,
          diverId: row.data['diver_id'] as String?,
          name: row.data['name'] as String,
          type: EquipmentType.values.firstWhere(
            (t) => t.name == row.data['type'],
            orElse: () => EquipmentType.other,
          ),
          brand: row.data['brand'] as String?,
          model: row.data['model'] as String?,
          serialNumber: row.data['serial_number'] as String?,
          status: EquipmentStatus.values.firstWhere(
            (s) => s.name == (row.data['status'] as String? ?? 'active'),
            orElse: () => EquipmentStatus.active,
          ),
          purchaseDate: row.data['purchase_date'] != null
              ? DateTime.fromMillisecondsSinceEpoch(
                  row.data['purchase_date'] as int,
                )
              : null,
          purchasePrice: (row.data['purchase_price'] as num?)?.toDouble(),
          purchaseCurrency: (row.data['purchase_currency'] as String?) ?? 'USD',
          lastServiceDate: row.data['last_service_date'] != null
              ? DateTime.fromMillisecondsSinceEpoch(
                  row.data['last_service_date'] as int,
                )
              : null,
          serviceIntervalDays: row.data['service_interval_days'] as int?,
          notes: (row.data['notes'] as String?) ?? '',
          isActive: row.data['is_active'] == 1,
          customReminderEnabled: row.data['custom_reminder_enabled'] == 1
              ? true
              : row.data['custom_reminder_enabled'] == 0
              ? false
              : null,
          customReminderDays: row.data['custom_reminder_days'] != null
              ? (jsonDecode(row.data['custom_reminder_days'] as String)
                        as List<dynamic>)
                    .cast<int>()
              : null,
          parentEquipmentId: row.data['parent_equipment_id'] as String?,
          sellerBuddyId: row.data['seller_buddy_id'] as String?,
          sellerDiveCenterId: row.data['seller_dive_center_id'] as String?,
          buyerBuddyId: row.data['buyer_buddy_id'] as String?,
          buyerDiveCenterId: row.data['buyer_dive_center_id'] as String?,
          salePrice: (row.data['sale_price'] as num?)?.toDouble(),
          saleCurrency: row.data['sale_currency'] as String?,
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            row.data['created_at'] as int,
          ),
        );
      }).toList();
      final attrsById = await getAttributesForEquipmentIds(
        items.map((i) => i.id).toList(),
      );
      return items
          .map((i) => i.copyWith(attributes: attrsById[i.id] ?? const []))
          .toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to search equipment: $query',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Dives [equipmentId] is on, for the item page's Dives row: linked
  /// directly or through a tank the registry matched to a cylinder, the link
  /// set the dive list's equipment filter uses. With [diverId], only that
  /// diver's dives, since the dive list shows only the active profile (issue
  /// #2046); null counts every diver's.
  ///
  /// A planned dive does not count: it has not happened, so it has put no
  /// use on the item, whatever its date (issue #3932). The list the row opens
  /// still shows it, marked as planned.
  ///
  /// Deliberately does NOT apply DiveStatsScope. A dive the diver excluded
  /// from statistics still physically happened, and the dive list it opens
  /// shows it too. Do not "fix" this.
  // stats-scope-exempt: gear wear is physical, not descriptive
  Future<int> getDiveCountForEquipment(
    String equipmentId, {
    String? diverId,
  }) async {
    try {
      final result = await _db
          .customSelect(
            '''
        SELECT COUNT(*) AS count
        FROM dives d
        WHERE $_diveOnItemSql
      ''',
            variables: [
              Variable.withString(equipmentId),
              Variable<String>(diverId),
            ],
          )
          .getSingle();

      return result.data['count'] as int? ?? 0;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dive count for equipment: $equipmentId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The ids of the dives [getDiveCountForEquipment] counts, newest first:
  /// the dives a photo picker opens on for the item (issue #5046), so it
  /// agrees with the Dives row.
  // stats-scope-exempt: gear wear is physical, not descriptive
  Future<List<String>> getDiveIdsForEquipment(
    String equipmentId, {
    String? diverId,
  }) async {
    final rows = await _db
        .customSelect(
          '''
        SELECT d.id AS id
        FROM dives d
        WHERE $_diveOnItemSql
        ORDER BY d.dive_date_time DESC, d.id
      ''',
          variables: [
            Variable.withString(equipmentId),
            Variable<String>(diverId),
          ],
        )
        .get();
    return [for (final r in rows) r.read<String>('id')];
  }

  /// Total seconds of the dives [getDiveCountForEquipment] counts, for the
  /// item page's Dive Time row: the same dives, so the two rows describe one
  /// set. A dive with no recorded length adds nothing.
  ///
  /// Not the Exposure card's hours, which answer how much wear the item has
  /// had and so also take a part's parent dives, count every diver's dives,
  /// and read only loop time on a rebreather.
  ///
  /// Deliberately does NOT apply DiveStatsScope, for the reason on
  /// [getDiveCountForEquipment]. Do not "fix" this.
  // stats-scope-exempt: gear wear is physical, not descriptive
  Future<int> getDiveTimeForEquipment(
    String equipmentId, {
    String? diverId,
  }) async {
    try {
      final result = await _db
          .customSelect(
            '''
        SELECT COALESCE(SUM($diveLengthSql), 0) AS seconds
        FROM dives d
        WHERE $_diveOnItemSql
      ''',
            variables: [
              Variable.withString(equipmentId),
              Variable<String>(diverId),
            ],
          )
          .getSingle();

      // A fractional stored length makes SUM a double.
      return (result.data['seconds'] as num?)?.toInt() ?? 0;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dive time for equipment: $equipmentId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Every dive this item was on, with what it was exposed to. One SQL union
  /// over the link paths (junction, cylinder, regulator, a transmitter's
  /// registered serials, parent),
  /// left-joined to the sensor summary so profile extremes win over the dive
  /// header when a summary exists.
  ///
  /// [parentEquipmentId] and [installedSince] make a child inherit its
  /// parent's dives from its install date. [rebreatherContact] enables the
  /// diluent and oxygen-supply cylinder path and the CCR fallback (a CCR
  /// dive with no supply cylinder recorded is still 100 percent O2 contact
  /// for the unit).
  ///
  /// A planned dive is not a sample: it has not happened, so it has worn
  /// nothing, and its date must not charge a clock today (issue #3932).
  ///
  /// Deliberately does NOT apply DiveStatsScope. A dive the diver excluded
  /// from statistics still physically happened: it cycled this gear and put
  /// hours on it. Suppressing it here would push a real service interval
  /// later than it should be, a safety-relevant error rather than a cosmetic
  /// one. Do not "fix" this.
  // stats-scope-exempt: gear wear is physical, not descriptive
  Future<List<EquipmentExposureSample>> getExposureSamplesForEquipment(
    String equipmentId, {
    String? parentEquipmentId,
    DateTime? installedSince,
    bool rebreatherContact = false,
    DateTime? since,
  }) async {
    try {
      final rows = await _db
          .customSelect(
            '''
        SELECT d.id AS dive_id,
               -- The dive and its synced series (#1769): the stamp a
               -- current summary was built from, and the fingerprint's.
               ${diveSourceStampSql()} AS updated_at,
               d.dive_date_time AS date_ms,
               $diveLengthSql AS duration_sec,
               d.dive_mode AS dive_mode,
               d.water_type AS water_type,
               COALESCE(s.max_depth, d.max_depth) AS max_depth,
               COALESCE(s.min_temperature, d.water_temp) AS min_temp,
               MAX(je.contact_o2) AS contact_o2
        FROM (
          SELECT dive_id, NULL AS contact_o2, 0 AS via_parent
            FROM dive_equipment WHERE equipment_id = ?1
          UNION ALL
          SELECT dive_id, o2_percent, 0 FROM dive_tanks
            WHERE equipment_id = ?1 OR regulator_equipment_id = ?1
          UNION ALL
          SELECT dive_id, o2_percent, 0
            FROM ($tankExtraRegulatorRowsSql) WHERE regulator_id = ?1
          UNION ALL
          SELECT de.dive_id, t.o2_percent, 0
            FROM dive_equipment de
            JOIN dive_tanks t ON t.dive_id = de.dive_id
              AND t.tank_role IN ('diluent', 'oxygenSupply')
            WHERE de.equipment_id = ?1 AND ?5 = 1
          UNION ALL
          -- A transmitter item: the tanks that carried a serial the
          -- registry assigns to it. That link writes no dive_equipment
          -- row. Only the entry's diver, and a blank or all-zero serial
          -- (normalizeTransmitterSerial) names no transmitter.
          SELECT t.dive_id, NULL, 0
            FROM transmitters r
            JOIN dive_tanks t
              ON TRIM(t.transmitter_serial) = TRIM(r.transmitter_serial)
            JOIN dives rd ON rd.id = t.dive_id
            WHERE r.transmitter_equipment_id = ?1
              AND LTRIM(TRIM(r.transmitter_serial), '0') <> ''
              AND (r.diver_id IS NULL OR rd.diver_id IS NULL
                OR rd.diver_id = r.diver_id)
          UNION ALL
          SELECT dive_id, NULL, 1 FROM dive_equipment WHERE equipment_id = ?2
          UNION ALL
          SELECT dive_id, o2_percent, 1 FROM dive_tanks
            WHERE equipment_id = ?2 OR regulator_equipment_id = ?2
          UNION ALL
          SELECT dive_id, o2_percent, 1
            FROM ($tankExtraRegulatorRowsSql) WHERE regulator_id = ?2
          UNION ALL
          SELECT de.dive_id, t.o2_percent, 1
            FROM dive_equipment de
            JOIN dive_tanks t ON t.dive_id = de.dive_id
              AND t.tank_role IN ('diluent', 'oxygenSupply')
            WHERE de.equipment_id = ?2 AND ?5 = 1
        ) je
        JOIN dives d ON d.id = je.dive_id
        LEFT JOIN dive_sensor_summaries s ON s.dive_id = d.id
          AND s.source_updated_at = ${diveSourceStampSql()}
          AND s.engine_version >= ?6
        WHERE d.is_planned = 0
          AND (je.via_parent = 0 OR ?3 IS NULL OR d.dive_date_time >= ?3)
          AND (?4 IS NULL OR d.dive_date_time >= ?4)
        GROUP BY d.id
        ORDER BY d.dive_date_time
      ''',
            variables: [
              Variable.withString(equipmentId),
              // An empty string never matches an id, so "no parent" needs
              // no second query shape.
              Variable.withString(parentEquipmentId ?? ''),
              Variable(installedSince?.millisecondsSinceEpoch),
              Variable(since?.millisecondsSinceEpoch),
              Variable.withInt(rebreatherContact ? 1 : 0),
              // Only a current summary: one built from an older version of
              // the dive, or by an older algorithm, is stale until the
              // sweep rebuilds it, and the header is the truth till then.
              Variable.withInt(DiveSensorSummaryService.version),
            ],
          )
          .get();
      return [
        for (final r in rows)
          _exposureSampleFromRow(r, rebreatherContact: rebreatherContact),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get exposure samples for equipment: $equipmentId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// [item]'s exposure, wired one way for every surface that reads it: the
  /// item page's clocks, exposure card and trend, and the condition engine.
  /// [getItemExposures] is the same wiring for the surfaces that read many
  /// items at once. Samples come from the item's own
  /// dives plus, for a part, its parent's dives from its install date; a
  /// part no longer fitted stops at the install date of the next part of
  /// its type in the same slot, so a replaced cell's history does not keep
  /// growing with its successor's dives. [fittedChildren] leaves out parts
  /// retired or sold (even with isActive left true), which must not switch
  /// the parent's battery cycles off.
  Future<ItemExposure> getItemExposure(EquipmentItem item) async {
    final parentId = item.parentEquipmentId;
    final parent = parentId == null ? null : await getEquipmentById(parentId);
    final fittedChildren = [
      for (final c in await getChildEquipment(item.id))
        if (c.isFitted) c,
    ];
    final isRebreather =
        item.type == EquipmentType.rebreather ||
        parent?.type == EquipmentType.rebreather;
    final samples = await getExposureSamplesForEquipment(
      item.id,
      parentEquipmentId: parentId,
      installedSince: item.parentDivesFrom,
      rebreatherContact: isRebreather,
    );
    // Only a part no longer fitted can have a successor.
    final until = parentId == null || item.isFitted
        ? null
        : successorStart(
            item,
            await getChildEquipment(parentId, includeRetired: true),
          );
    return (
      parent: parent,
      fittedChildren: fittedChildren,
      isRebreather: isRebreather,
      samples: until == null
          ? samples
          : [
              for (final s in samples)
                if (s.date.isBefore(until)) s,
            ],
    );
  }

  /// The dives [item] was used on, each with its diver, for the item's
  /// History card (issue #2046). The same dive set the service clocks count
  /// ([getItemExposure]), so the card and the clocks never disagree.
  // stats-scope-exempt: gear wear is physical, not descriptive
  Future<List<({String diveId, String? diverId, DateTime date})>>
  getUsageByDiver(EquipmentItem item) async {
    final exposure = await getItemExposure(item);
    final diverByDive = await _visibility.diversOfDives([
      for (final s in exposure.samples) s.diveId,
    ]);
    return [
      for (final s in exposure.samples)
        (diveId: s.diveId, diverId: diverByDive[s.diveId], date: s.date),
    ];
  }

  /// [getItemExposure] for many items at once, keyed by item id, in a
  /// fixed number of statements however many items there are: one for any
  /// parents outside [items], one for the children of every item and
  /// parent, and one exposure query per 200 items. Retired and spare items
  /// are evaluated like any other; the caller chooses the set.
  Future<Map<String, ItemExposure>> getItemExposures(
    List<EquipmentItem> items,
  ) async {
    if (items.isEmpty) return const {};
    final known = {for (final i in items) i.id: i};
    final parentIds = {
      for (final i in items)
        if (i.parentEquipmentId != null) i.parentEquipmentId!,
    };
    final missingParents = [
      for (final id in parentIds)
        if (!known.containsKey(id)) id,
    ];
    final byId = {
      ...known,
      for (final p in await getEquipmentByIds(missingParents)) p.id: p,
    };
    // Retired children too: a fitted-parts list filters them out below, and
    // a replaced part's successor may itself be retired by now.
    final childrenOf = await _getChildrenOf([
      ...known.keys,
      for (final id in parentIds)
        if (!known.containsKey(id)) id,
    ]);

    final shapes = [
      for (final item in items)
        (
          item: item,
          parent: item.parentEquipmentId == null
              ? null
              : byId[item.parentEquipmentId],
        ),
    ];
    bool loopOf(({EquipmentItem item, EquipmentItem? parent}) s) =>
        s.item.type == EquipmentType.rebreather ||
        s.parent?.type == EquipmentType.rebreather;

    final samplesByOwner = await _getExposureSamplesForOwners([
      for (final s in shapes)
        (
          id: s.item.id,
          parentId: s.item.parentEquipmentId,
          installedSince: s.item.parentDivesFrom,
          rebreatherContact: loopOf(s),
        ),
    ]);

    return {
      for (final s in shapes)
        s.item.id: _trimmedExposure(
          s.item,
          parent: s.parent,
          fittedChildren: [
            for (final c in childrenOf[s.item.id] ?? const <EquipmentItem>[])
              if (c.isFitted) c,
          ],
          isRebreather: loopOf(s),
          samples: samplesByOwner[s.item.id] ?? const [],
          parentChildren: s.item.parentEquipmentId == null
              ? const []
              : childrenOf[s.item.parentEquipmentId] ?? const [],
        ),
    };
  }

  /// Every child of each of [parentIds], retired ones included, keyed by
  /// parent id and ordered by name as [getChildEquipment] orders them.
  Future<Map<String, List<EquipmentItem>>> _getChildrenOf(
    List<String> parentIds,
  ) async {
    if (parentIds.isEmpty) return const {};
    final rows = <EquipmentData>[];
    for (final chunk in seriesIdChunks(parentIds)) {
      rows.addAll(
        await (_db.select(
          _db.equipment,
        )..where((t) => t.parentEquipmentId.isIn(chunk))).get(),
      );
    }
    final children = await _mapRowsWithAttributes(
      sortedByText(rows, (r) => r.name),
    );
    final byParent = <String, List<EquipmentItem>>{};
    for (final child in children) {
      byParent.putIfAbsent(child.parentEquipmentId!, () => []).add(child);
    }
    return byParent;
  }

  /// [item]'s exposure once its parts and samples are known: a part no
  /// longer fitted stops at its successor's install date. [parentChildren]
  /// is every child of [item]'s parent, retired ones included.
  static ItemExposure _trimmedExposure(
    EquipmentItem item, {
    required EquipmentItem? parent,
    required List<EquipmentItem> fittedChildren,
    required bool isRebreather,
    required List<EquipmentExposureSample> samples,
    required List<EquipmentItem> parentChildren,
  }) {
    // Only a part no longer fitted can have a successor.
    final until = item.parentEquipmentId == null || item.isFitted
        ? null
        : successorStart(item, parentChildren);
    return (
      parent: parent,
      fittedChildren: fittedChildren,
      isRebreather: isRebreather,
      samples: until == null
          ? samples
          : [
              for (final s in samples)
                if (s.date.isBefore(until)) s,
            ],
    );
  }

  /// One exposure query row as a sample. Shared by the single-item and the
  /// batched query, which select the same columns.
  static EquipmentExposureSample _exposureSampleFromRow(
    QueryRow r, {
    required bool rebreatherContact,
  }) {
    final mode = DiveMode.values.firstWhere(
      (m) => m.name == r.data['dive_mode'],
      orElse: () => DiveMode.oc,
    );
    final waterName = r.data['water_type'] as String?;
    final water = waterName == null
        ? null
        : WaterType.values.where((w) => w.name == waterName).firstOrNull;
    final o2Percent = (r.data['contact_o2'] as num?)?.toDouble();
    final contact = o2Percent != null
        ? o2Percent / 100.0
        : (rebreatherContact && mode == DiveMode.ccr ? 1.0 : null);
    return EquipmentExposureSample(
      diveId: r.data['dive_id'] as String,
      updatedAt: (r.data['updated_at'] as num).toInt(),
      // dives.dive_date_time is epoch millis with wall-clock-as-UTC
      // semantics (see dive_filter_sql.dart); decode with isUtc: true
      // like the other dive-date mappers so the engine's
      // date.isAfter(anchor) usage comparison is not shifted by the
      // local offset around day boundaries.
      date: DateTime.fromMillisecondsSinceEpoch(
        r.data['date_ms'] as int,
        isUtc: true,
      ),
      durationSeconds: (r.data['duration_sec'] as num).toInt(),
      diveMode: mode,
      maxDepth: (r.data['max_depth'] as num?)?.toDouble(),
      minTemperature: (r.data['min_temp'] as num?)?.toDouble(),
      waterType: water,
      contactO2Fraction: contact,
    );
  }

  /// Owners per batched exposure statement. Each binds four variables, so
  /// 200 keeps a statement at 801, under the 900 the id chunks use.
  static const int _exposureOwnersPerStatement = 200;

  /// [getExposureSamplesForEquipment] for many owners at once, keyed by
  /// owner id, each owner's samples in date order. Every owner is present,
  /// an owner with no dives mapping to an empty list.
  ///
  /// The single-item query binds the owner, its parent, its install date
  /// and its loop flag as scalars. Here each owner's four values ride in a
  /// VALUES table instead, so the caller still decides them in Dart (the
  /// install date is a derived, timezone-sensitive attribute, see
  /// [EquipmentItem.parentDivesFrom]) and the SQL stops being run per item.
  /// The seven branches are the single-item query's, joined to that table.
  ///
  /// Leaves planned dives out and deliberately does NOT apply DiveStatsScope,
  /// for the single-item query's reasons: a plan has worn nothing, while an
  /// excluded dive still wore this gear, and dropping it would push a real
  /// service interval later than it should be.
  Future<Map<String, List<EquipmentExposureSample>>>
  _getExposureSamplesForOwners(
    List<
      ({
        String id,
        String? parentId,
        DateTime? installedSince,
        bool rebreatherContact,
      })
    >
    owners,
  ) async {
    final byOwner = {for (final o in owners) o.id: <EquipmentExposureSample>[]};
    final rebreatherById = {for (final o in owners) o.id: o.rebreatherContact};
    try {
      for (
        var start = 0;
        start < owners.length;
        start += _exposureOwnersPerStatement
      ) {
        final end = start + _exposureOwnersPerStatement < owners.length
            ? start + _exposureOwnersPerStatement
            : owners.length;
        final chunk = owners.sublist(start, end);
        final values = List.filled(chunk.length, '(?, ?, ?, ?)').join(', ');
        // stats-scope-exempt: gear wear is physical, not descriptive
        final rows = await _db
            .customSelect(
              '''
        WITH owners(owner_id, parent_id, installed_since, rebreather) AS (
          VALUES $values
        ),
        -- Extra tank regulators (#3375), parsed once for every owner.
        extra_regs AS ($tankExtraRegulatorRowsSql)
        SELECT je.owner_id AS owner_id,
               d.id AS dive_id,
               -- The dive and its synced series (#1769): the stamp a
               -- current summary was built from, and the fingerprint's.
               ${diveSourceStampSql()} AS updated_at,
               d.dive_date_time AS date_ms,
               $diveLengthSql AS duration_sec,
               d.dive_mode AS dive_mode,
               d.water_type AS water_type,
               COALESCE(s.max_depth, d.max_depth) AS max_depth,
               COALESCE(s.min_temperature, d.water_temp) AS min_temp,
               MAX(je.contact_o2) AS contact_o2
        FROM (
          SELECT o.owner_id, de.dive_id, NULL AS contact_o2, 0 AS via_parent
            FROM owners o
            JOIN dive_equipment de ON de.equipment_id = o.owner_id
          UNION ALL
          SELECT o.owner_id, t.dive_id, t.o2_percent, 0
            FROM owners o
            JOIN dive_tanks t ON t.equipment_id = o.owner_id
              OR t.regulator_equipment_id = o.owner_id
          UNION ALL
          SELECT o.owner_id, x.dive_id, x.o2_percent, 0
            FROM owners o
            JOIN extra_regs x ON x.regulator_id = o.owner_id
          UNION ALL
          SELECT o.owner_id, de.dive_id, t.o2_percent, 0
            FROM owners o
            JOIN dive_equipment de ON de.equipment_id = o.owner_id
            JOIN dive_tanks t ON t.dive_id = de.dive_id
              AND t.tank_role IN ('diluent', 'oxygenSupply')
            WHERE o.rebreather = 1
          UNION ALL
          SELECT o.owner_id, t.dive_id, NULL, 0
            FROM owners o
            JOIN transmitters r ON r.transmitter_equipment_id = o.owner_id
            JOIN dive_tanks t
              ON TRIM(t.transmitter_serial) = TRIM(r.transmitter_serial)
            JOIN dives rd ON rd.id = t.dive_id
            WHERE LTRIM(TRIM(r.transmitter_serial), '0') <> ''
              AND (r.diver_id IS NULL OR rd.diver_id IS NULL
                OR rd.diver_id = r.diver_id)
          UNION ALL
          -- A NULL parent matches nothing, as the single query's '' does.
          SELECT o.owner_id, de.dive_id, NULL, 1
            FROM owners o
            JOIN dive_equipment de ON de.equipment_id = o.parent_id
          UNION ALL
          SELECT o.owner_id, t.dive_id, t.o2_percent, 1
            FROM owners o
            JOIN dive_tanks t ON t.equipment_id = o.parent_id
              OR t.regulator_equipment_id = o.parent_id
          UNION ALL
          SELECT o.owner_id, x.dive_id, x.o2_percent, 1
            FROM owners o
            JOIN extra_regs x ON x.regulator_id = o.parent_id
          UNION ALL
          SELECT o.owner_id, de.dive_id, t.o2_percent, 1
            FROM owners o
            JOIN dive_equipment de ON de.equipment_id = o.parent_id
            JOIN dive_tanks t ON t.dive_id = de.dive_id
              AND t.tank_role IN ('diluent', 'oxygenSupply')
            WHERE o.rebreather = 1
        ) je
        JOIN owners o ON o.owner_id = je.owner_id
        JOIN dives d ON d.id = je.dive_id
        LEFT JOIN dive_sensor_summaries s ON s.dive_id = d.id
          AND s.source_updated_at = ${diveSourceStampSql()}
          AND s.engine_version >= ?
        WHERE d.is_planned = 0
          AND (je.via_parent = 0 OR o.installed_since IS NULL
          OR d.dive_date_time >= o.installed_since)
        GROUP BY je.owner_id, d.id
        ORDER BY je.owner_id, d.dive_date_time
      ''',
              variables: [
                for (final o in chunk) ...[
                  Variable.withString(o.id),
                  Variable(o.parentId),
                  Variable(o.installedSince?.millisecondsSinceEpoch),
                  Variable.withInt(o.rebreatherContact ? 1 : 0),
                ],
                // Only a current summary, as in the single-item query.
                Variable.withInt(DiveSensorSummaryService.version),
              ],
            )
            .get();
        for (final r in rows) {
          final ownerId = r.data['owner_id'] as String;
          byOwner[ownerId]!.add(
            _exposureSampleFromRow(
              r,
              rebreatherContact: rebreatherById[ownerId]!,
            ),
          );
        }
      }
      return byOwner;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get exposure samples for ${owners.length} owners',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// When the next part of [item]'s type went into the same slot after it,
  /// or null when none has (or when a cell carries no slot to match).
  /// Batteries carry no slot, so the next battery of the same parent is
  /// the successor.
  static DateTime? successorStart(
    EquipmentItem item,
    List<EquipmentItem> siblings,
  ) {
    final from = item.parentDivesFrom;
    if (from == null) return null;
    final slot = item.cellSlot;
    // A slot is what says which later part took this one's place. Only
    // batteries succeed without one; a slotless cell has no successor.
    if (slot == null && item.type != EquipmentType.battery) return null;
    DateTime? earliest;
    for (final s in siblings) {
      if (s.id == item.id || s.type != item.type) continue;
      if (s.cellSlot != slot) continue;
      final start = s.parentDivesFrom;
      if (start == null || !start.isAfter(from)) continue;
      if (earliest == null || start.isBefore(earliest)) earliest = start;
    }
    return earliest;
  }

  /// The regulators last paired with a cylinder preset, for prefilling the
  /// tank editor: the first and the extras (issue #3375) of the newest tank
  /// of that preset that names one still in the kit, in order. Operational,
  /// not descriptive: an excluded dive still tells us which regulators the
  /// diver hangs on that cylinder. Only regulators still in the kit, by the
  /// same test as [getActiveEquipment]: prefilling a new tank with one since
  /// retired or sold would put it back in use (#3210). A logged dive's tank
  /// comes before a plan's, which can be dated months ahead (issue #5166).
  /// When [diverId] is given, only that diver's dives, and only regulators
  /// they own or have been shared, as [getActiveEquipment] shows them: a
  /// tank already saved with another diver's regulator must not hand it on
  /// to every new tank (issue #5233).
  // stats-scope-exempt: editor prefill, not a statistic
  Future<List<String>> getLastRegulatorsForPreset(
    String presetName, {
    String? diverId,
  }) async {
    final inKit =
        '''
      e.is_active = 1 AND e.status NOT IN (?2, ?3, ?4)
        AND (?5 IS NULL OR ${VisibilityFilter.equipmentOwnerOrSharedSql('e', '?5')})
    ''';
    final kitVars = [
      Variable.withString(EquipmentStatus.retired.name),
      Variable.withString(EquipmentStatus.sold.name),
      Variable.withString(EquipmentStatus.wanted.name),
    ];
    final tank = await _db
        .customSelect(
          '''
      SELECT t.regulator_equipment_id AS reg, t.extra_regulator_ids AS extras
      FROM dive_tanks t
      JOIN dives d ON d.id = t.dive_id
      WHERE t.preset_name = ?1
        AND (?5 IS NULL OR d.diver_id = ?5)
        AND (EXISTS (SELECT 1 FROM equipment e
                     WHERE e.id = t.regulator_equipment_id AND $inKit)
          OR EXISTS (SELECT 1 FROM json_each(${tankExtraRegulatorsJson('t')}) j
                     JOIN equipment e ON e.id = j.value WHERE $inKit))
      ORDER BY d.is_planned, d.dive_date_time DESC
      LIMIT 1
    ''',
          variables: [
            Variable.withString(presetName),
            ...kitVars,
            Variable<String>(diverId),
          ],
        )
        .getSingleOrNull();
    if (tank == null) return const [];
    final named = normalizeTankRegulators(
      tank.readNullable<String>('reg'),
      decodeExtraRegulatorIds(tank.readNullable<String>('extras')),
    );
    final ids = [?named.first, ...named.extras];
    // The same variables as the tank pick, so the same in-kit test reads
    // ?2-?5; the ids follow from ?6.
    final marks = [for (var i = 0; i < ids.length; i++) '?${i + 6}'].join(', ');
    final kept = {
      for (final r
          in await _db
              .customSelect(
                'SELECT e.id FROM equipment e WHERE e.id IN ($marks) AND $inKit',
                variables: [
                  Variable.withString(presetName),
                  ...kitVars,
                  Variable<String>(diverId),
                  for (final id in ids) Variable.withString(id),
                ],
              )
              .get())
        r.read<String>('id'),
    };
    return [
      for (final id in ids)
        if (kept.contains(id)) id,
    ];
  }

  EquipmentItem _mapRowToEquipment(
    EquipmentData row, {
    List<EquipmentAttribute> attributes = const [],
  }) {
    return EquipmentItem(
      id: row.id,
      diverId: row.diverId,
      name: row.name,
      type: EquipmentType.values.firstWhere(
        (t) => t.name == row.type,
        orElse: () => EquipmentType.other,
      ),
      brand: row.brand,
      model: row.model,
      serialNumber: row.serialNumber,
      status: EquipmentStatus.values.firstWhere(
        (s) => s.name == row.status,
        orElse: () => EquipmentStatus.active,
      ),
      purchaseDate: row.purchaseDate != null
          ? DateTime.fromMillisecondsSinceEpoch(row.purchaseDate!)
          : null,
      purchasePrice: row.purchasePrice,
      purchaseCurrency: row.purchaseCurrency,
      lastServiceDate: row.lastServiceDate != null
          ? DateTime.fromMillisecondsSinceEpoch(row.lastServiceDate!)
          : null,
      serviceIntervalDays: row.serviceIntervalDays,
      notes: row.notes,
      isActive: row.isActive,
      attributes: attributes,
      customReminderEnabled: row.customReminderEnabled,
      customReminderDays: row.customReminderDays != null
          ? (jsonDecode(row.customReminderDays!) as List<dynamic>).cast<int>()
          : null,
      parentEquipmentId: row.parentEquipmentId,
      coverMediaId: row.coverMediaId,
      catalogueId: row.catalogueId,
      catalogueAnswers: EquipmentCatalogueAnswers.decode(row.catalogueAnswers),
      sellerBuddyId: row.sellerBuddyId,
      sellerDiveCenterId: row.sellerDiveCenterId,
      buyerBuddyId: row.buyerBuddyId,
      buyerDiveCenterId: row.buyerDiveCenterId,
      salePrice: row.salePrice,
      saleCurrency: row.saleCurrency,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
    );
  }

  /// Maps rows to entities with attributes hydrated in ONE batched query
  /// (list reads must not pay a per-item join).
  Future<List<EquipmentItem>> _mapRowsWithAttributes(
    List<EquipmentData> rows,
  ) async {
    final attrsById = await getAttributesForEquipmentIds(
      rows.map((r) => r.id).toList(),
    );
    return rows
        .map(
          (row) => _mapRowToEquipment(
            row,
            attributes: attrsById[row.id] ?? const [],
          ),
        )
        .toList();
  }

  EquipmentAttribute _mapAttributeRow(EquipmentAttributeRow row) =>
      EquipmentAttribute(
        id: row.id,
        equipmentId: row.equipmentId,
        key: row.attrKey,
        isCustom: row.isCustom,
        valueText: row.valueText,
        valueNum: row.valueNum,
        valueUnit: row.valueUnit,
        sortOrder: row.sortOrder,
      );

  Future<List<EquipmentAttribute>> getAttributesForEquipment(
    String equipmentId,
  ) async {
    final rows =
        await (_db.select(_db.equipmentAttributes)
              ..where((t) => t.equipmentId.equals(equipmentId))
              ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
            .get();
    return rows.map(_mapAttributeRow).toList();
  }

  Future<Map<String, List<EquipmentAttribute>>> getAttributesForEquipmentIds(
    List<String> ids,
  ) async {
    if (ids.isEmpty) return const {};
    final rows =
        await (_db.select(_db.equipmentAttributes)
              ..where((t) => t.equipmentId.isIn(ids))
              ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
            .get();
    final byEquipment = <String, List<EquipmentAttribute>>{};
    for (final row in rows) {
      byEquipment
          .putIfAbsent(row.equipmentId, () => [])
          .add(_mapAttributeRow(row));
    }
    return byEquipment;
  }

  /// Writes the desired end state of [equipmentId]'s attributes: inserts and
  /// updates changed rows, deletes (with a tombstone) rows no longer present.
  /// Curated ids are normalized to the deterministic form here so callers
  /// building attributes before the equipment id exists still converge.
  /// Writes [desired] as the item's attribute set.
  ///
  /// With [preserveSystem] (the default), a system attribute the caller did
  /// not pass (a cylinder's passport id) is kept rather than deleted: an
  /// item's sitting shows only its type's fields and may have been opened
  /// before a synced id arrived, and neither is a reason to drop the tag's
  /// identity. The passport repository passes false to release a tag.
  ///
  /// A curated attribute whose dependency the list does not meet, such as a
  /// DIN thread without a DIN connection (issue #5808), is not written, and
  /// a stored row of it is deleted like any attribute left out.
  ///
  /// Returns the attributes as they were before the write.
  Future<List<EquipmentAttribute>> saveAttributes(
    String equipmentId,
    List<EquipmentAttribute> desired, {
    bool preserveSystem = true,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;

    final normalized =
        dropUnmetDependents(desired.where((a) => a.hasContent).toList()).map((
          a,
        ) {
          if (a.isCustom) {
            return a.copyWith(
              equipmentId: equipmentId,
              id: a.id.isNotEmpty ? a.id : _uuid.v4(),
            );
          }
          return a.copyWith(
            equipmentId: equipmentId,
            id: EquipmentAttribute.curatedId(equipmentId, a.key),
            // A cylinder this large was entered on purpose, never typed as water
            // cubic feet: the stamp keeps the v368 repair, which repeats after
            // every sync apply, away from it (issue #4534).
            valueUnit: stampedCylinderVolumeUnit(
              a.key,
              a.valueNum,
              a.valueUnit,
            ),
          );
        }).toList();

    final existingRows = await (_db.select(
      _db.equipmentAttributes,
    )..where((t) => t.equipmentId.equals(equipmentId))).get();
    final existingById = {for (final r in existingRows) r.id: r};
    final desiredIds = normalized.map((a) => a.id).toSet();
    final pendingIds = <String>[];

    await _db.transaction(() async {
      for (final row in existingRows) {
        if (desiredIds.contains(row.id)) continue;
        if (preserveSystem &&
            !row.isCustom &&
            EquipmentAttributeCatalog.isSystemKey(row.attrKey)) {
          continue;
        }
        await (_db.delete(
          _db.equipmentAttributes,
        )..where((t) => t.id.equals(row.id))).go();
        await _syncRepository.logDeletion(
          entityType: 'equipmentAttributes',
          recordId: row.id,
        );
      }

      for (final attr in normalized) {
        final existing = existingById[attr.id];
        final unchanged =
            existing != null &&
            existing.attrKey == attr.key &&
            existing.valueText == attr.valueText &&
            existing.valueNum == attr.valueNum &&
            existing.valueUnit == attr.valueUnit &&
            existing.sortOrder == attr.sortOrder;
        if (unchanged) continue;

        await _db
            .into(_db.equipmentAttributes)
            .insertOnConflictUpdate(
              EquipmentAttributesCompanion(
                id: Value(attr.id),
                equipmentId: Value(equipmentId),
                attrKey: Value(attr.key),
                isCustom: Value(attr.isCustom),
                valueText: Value(attr.valueText),
                valueNum: Value(attr.valueNum),
                valueUnit: Value(attr.valueUnit),
                sortOrder: Value(attr.sortOrder),
                createdAt: Value(existing?.createdAt ?? now),
                updatedAt: Value(now),
              ),
            );
        pendingIds.add(attr.id);
      }
    });

    for (final id in pendingIds) {
      await _syncRepository.markRecordPending(
        entityType: 'equipmentAttributes',
        recordId: id,
        localUpdatedAt: now,
      );
    }
    return existingRows.map(_mapAttributeRow).toList();
  }
}
