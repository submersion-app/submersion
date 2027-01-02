import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/profile/event_depth_at_time.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/database_repair/repair_debt.dart';
import 'package:submersion/core/services/database_repair/unlinked_dives.dart';
import 'package:submersion/features/dive_log/data/services/orphaned_source_relinker.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/data/services/user_event_preservation.dart';
import 'package:submersion/core/database/database.dart' as db;
import 'package:submersion/core/database/database.dart'
    show
        AppDatabase,
        DiveComputersCompanion,
        DiveDataSourcesCompanion,
        DiveDiveTypesCompanion,
        DiveProfileEventsCompanion,
        DivesCompanion,
        DiveTanksCompanion,
        GasSwitchesCompanion,
        DiveProfileEvent;
import 'package:submersion/core/database/changed_columns.dart';
import 'package:submersion/core/database/computer_serial_identity.dart';
import 'package:submersion/core/database/dive_water_temp_fill.dart';
import 'package:submersion/core/database/imported_computer_identity.dart';
import 'package:submersion/core/database/snapshot_serial_heal.dart';
import 'package:submersion/core/matching/match_scorer.dart';
import 'package:submersion/core/profile/surfacing_pressure.dart';
import 'package:submersion/core/profile/tank_pressure_glitches.dart';
import 'package:submersion/core/services/sync/event_scope_tombstone.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/core/utils/stream_debounce.dart';
import 'package:submersion/core/utils/time_weighted_mean.dart';
import 'package:submersion/features/transmitters/data/repositories/transmitter_repository.dart';
import 'package:submersion/features/dive_computer/data/repositories/dive_computer_connection_repository.dart';
import 'package:submersion/features/dive_computer/data/services/libdc_sample_units.dart';
import 'package:submersion/features/dive_computer/domain/services/dive_computer_merge_rules.dart'
    show computerModelsCompatible, identityPartsCompatible;
import 'package:submersion/features/dive_import/data/services/imported_file_reclaimer.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_dive_counts.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_times_sql.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/safety_findings_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/data/repositories/stored_tank_matching.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_computer_links.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_source_links.dart';
import 'package:submersion/features/dive_log/domain/entities/computer_tissue_snapshot.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart'
    show GeoPoint;
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart'
    as codec;
import 'package:submersion/features/dive_log/domain/codecs/tank_pressure_series_codec.dart'
    show TankPressureSample;
import 'package:submersion/features/dive_log/domain/services/bottom_time_calculator.dart';
import 'package:submersion/features/dive_log/domain/services/dive_altitude_enricher.dart';
import 'package:submersion/features/dive_log/domain/services/tank_pressure_series.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_download_save.dart';
import 'package:submersion/features/equipment/data/services/computer_item_relabel.dart';
import 'package:submersion/features/equipment/data/services/dive_computer_gear_linker.dart';
import 'package:submersion/features/equipment/data/services/equipment_set_for_computer_linker.dart';
import 'package:submersion/features/equipment/data/services/dive_computer_gear_resolver.dart';
import 'package:submersion/features/equipment/data/services/dive_equipment_defaulter.dart';
import 'package:submersion/features/pre_dive/data/services/checklist_dive_linker.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/profile_series.dart';
import 'package:submersion/features/dive_log/data/repositories/stored_tank_serial_fill.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';
import 'package:submersion/features/equipment/data/services/dive_set_bundle_applier.dart';

/// A `dive_profile_series` row [DiveComputerRepository.findComputerDivesContainingTime]
/// found, with the anchor needed to turn an absolute time into an offset on
/// that series' own clock.
typedef ContainedSegmentCandidate = ({
  String diveId,
  String seriesId,
  DateTime effectiveStart,
});

/// The parts of a reading Replace Source clears that its re-import takes
/// over, since the source row it writes is a new one with a new id.
///
/// [seriesIds] are the series the cleared source rows owned that outlive
/// them, the diver's profile edit above all: clearing strips their source,
/// and the replacing row takes them back, so the edit stays the live profile
/// of the dive's primary source rather than one no source owns. [reconciled]
/// says a cleared row was accounted for in the dive's removed-cylinders
/// record (issue #5520), which the replacing row then is too.
typedef _ReplacedReading = ({Set<String> seriesIds, bool reconciled});

/// Repository for managing dive computers and multi-profile support.
class DiveComputerRepository {
  DiveComputerRepository({
    DiveAltitudeEnricher? altitudeEnricher,
    ImportedFileReclaimer? importedFileReclaimer,
  }) : _altitudeEnricher = altitudeEnricher ?? DiveAltitudeEnricher(),
       _importedFileReclaimer =
           importedFileReclaimer ?? ImportedFileReclaimer();

  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final ProfileSeriesRepository _profileSeries = ProfileSeriesRepository();
  final TankPressureSeriesRepository _tankSeries =
      TankPressureSeriesRepository();
  late final OrphanedSourceRelinker _relinker = OrphanedSourceRelinker(
    syncRepository: _syncRepository,
    profileSeries: _profileSeries,
    tankSeries: _tankSeries,
  );
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(DiveComputerRepository);

  /// What [clearSourceAndProfiles] cleared, by [_replacedKey], for the
  /// Replace Source re-import [importProfile] runs next on the same dive and
  /// computer, which takes it (see [_ReplacedReading]). Held here rather than
  /// passed through the caller so neither method's signature changes.
  final Map<String, _ReplacedReading> _replacedReadings = {};

  static String _replacedKey(String diveId, String computerId) =>
      '$diveId\u0000$computerId';

  /// Emits whenever the `dive_computers` registry changes so the computer
  /// pickers and the favourite/primary selectors refresh after a download
  /// registers a new computer, or a sync applies a remote rename or removal.
  ///
  /// Debounced, unlike most ticks in the app: registering a computer happens
  /// inside a download that also writes dives, profiles, tanks, and data
  /// sources, so an un-debounced tick would rebuild the pickers repeatedly
  /// mid-download instead of once on the settled state.
  ///
  /// Data sources and dives tick it too: "Dives imported" is counted from
  /// both (issue #4846), and a dive can change its computer_id without any
  /// source changing.
  Stream<void> watchComputersChanges() => _db
      .tableUpdates(
        TableUpdateQuery.allOf([
          TableUpdateQuery.onTable(_db.diveComputers),
          TableUpdateQuery.onTable(_db.diveDataSources),
          TableUpdateQuery.onTable(_db.dives),
        ]),
      )
      .debounce(DiveRepository.changeTickDebounce);

  /// The same refcounted sweep the dive-deletion cascade uses (issue #478):
  /// the row this repository deletes on the replaceSource path may be the
  /// last one naming a stored import file.
  final ImportedFileReclaimer _importedFileReclaimer;

  /// Held for the repository's lifetime so a multi-dive download shares one
  /// elevation-lookup cache: a trip's worth of dives at the same site costs a
  /// single request (and a single failure) instead of one per dive.
  final DiveAltitudeEnricher _altitudeEnricher;

  // ============================================================================
  // CRUD Operations for Dive Computers
  // ============================================================================

  /// The registrations behind Equipment item [equipmentId] (issue #3676),
  /// the most recently downloaded first. Usually one; a device registered
  /// twice shows as one item until it is merged.
  Future<List<domain.DiveComputer>> getComputersForEquipment(
    String equipmentId,
  ) async {
    final rows =
        await (_db.select(_db.diveComputers)
              ..where((t) => t.equipmentId.equals(equipmentId))
              ..orderBy([
                (t) => OrderingTerm(
                  expression: t.lastDownloadTimestamp,
                  mode: OrderingMode.desc,
                  nulls: NullsOrder.last,
                ),
                (t) => OrderingTerm.asc(t.id),
              ]))
            .get();
    return await _toComputers(rows);
  }

  /// Get all dive computers
  Future<List<domain.DiveComputer>> getAllComputers({String? diverId}) async {
    try {
      final query = _db.select(_db.diveComputers)
        ..orderBy([
          (t) => OrderingTerm.desc(t.isFavorite),
          (t) => OrderingTerm.asc(t.name.collate(Collate.noCase)),
        ]);

      if (diverId != null) {
        query.where((t) => t.diverId.equals(diverId));
      }

      final rows = await query.get();
      return await _toComputers(
        sortedByText(rows, (r) => r.name, groupOf: (r) => r.isFavorite),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get all dive computers',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get a dive computer by ID
  Future<domain.DiveComputer?> getComputerById(String id) async {
    try {
      final query = _db.select(_db.diveComputers)
        ..where((t) => t.id.equals(id));

      final row = await query.getSingleOrNull();
      return row != null ? await _toComputer(row) : null;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dive computer by id: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get the favorite (primary) dive computer
  Future<domain.DiveComputer?> getFavoriteComputer({String? diverId}) async {
    try {
      final query = _db.select(_db.diveComputers)
        ..where((t) => t.isFavorite.equals(true))
        ..limit(1);

      if (diverId != null) {
        query.where((t) => t.diverId.equals(diverId));
      }

      final row = await query.getSingleOrNull();
      return row != null ? await _toComputer(row) : null;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get favorite dive computer',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Find a dive computer by its Bluetooth address.
  ///
  /// When [diverId] is provided (non-empty), only returns a computer that
  /// belongs to that diver. The query orders by most recently updated and
  /// applies `LIMIT 1` before calling `.getSingleOrNull()`, so it does not
  /// throw when multiple records exist for the same bluetooth address.
  /// Empty/blank [diverId] is treated as null (no diver filter).
  ///
  /// Returns `null` if no matching computer exists.
  Future<domain.DiveComputer?> findByBluetoothAddress(
    String address, {
    String? diverId,
  }) async {
    try {
      final normalizedDiverId = diverId?.trim().isEmpty == true
          ? null
          : diverId;
      final query = _db.select(_db.diveComputers)
        ..where((t) => t.bluetoothAddress.equals(address))
        ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)])
        ..limit(1);

      if (normalizedDiverId != null) {
        query.where((t) => t.diverId.equals(normalizedDiverId));
      }

      final row = await query.getSingleOrNull();
      return row != null ? await _toComputer(row) : null;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to find dive computer by bluetooth address: $address',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Find a computer by its stable hardware identity.
  ///
  /// BLE identifiers are host-specific and are therefore only useful for a
  /// local connection. The serial number, together with manufacturer/model,
  /// identifies the physical computer across devices.
  ///
  /// The serial compares through the shared rule (issue #3106), so a
  /// Shearwater's hex and decimal forms are one serial. A blank manufacturer
  /// or model on either side is compatible: a file import usually registers
  /// the computer without a manufacturer, and requiring one used to give a
  /// Garmin a second record when Garmin Connect imported it after a FIT file.
  Future<domain.DiveComputer?> findByHardwareIdentity({
    String? manufacturer,
    String? model,
    required String serialNumber,
    String? diverId,
  }) async {
    try {
      final query = _db.select(_db.diveComputers)
        ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]);
      final normalizedDiverId = diverId?.trim();
      if (normalizedDiverId != null && normalizedDiverId.isNotEmpty) {
        query.where((t) => t.diverId.equals(normalizedDiverId));
      }

      // Matched in Dart (rather than pushed into the SQL filter) because a
      // stored value may carry whitespace from an older import, or the other
      // Shearwater radix.
      final rows = await query.get();
      for (final row in rows) {
        if (!identityPartsCompatible(row.manufacturer, manufacturer)) continue;
        if (!computerModelsCompatible(
          brandA: row.manufacturer,
          modelA: row.model,
          brandB: manufacturer,
          modelB: model,
        )) {
          continue;
        }
        final shearwater = shearwaterPair(
          manufacturerA: row.manufacturer,
          modelA: row.model,
          manufacturerB: manufacturer,
          modelB: model,
        );
        if (computerSerialsMatch(
          row.serialNumber,
          serialNumber,
          shearwater: shearwater,
        )) {
          return await _toComputer(row);
        }
      }
      return null;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to find dive computer by hardware identity',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<void> _adoptBoundItem(
    String computerId,
    String itemId,
    domain.DiveComputer computer,
    int now,
  ) async {
    final item = await (_db.select(
      _db.equipment,
    )..where((t) => t.id.equals(itemId))).getSingleOrNull();
    if (item == null) return;
    bool blank(String? v) => v == null || v.trim().isEmpty;
    final fill = db.EquipmentCompanion(
      serialNumber: blank(item.serialNumber) && !blank(computer.serialNumber)
          ? Value(computer.serialNumber)
          : const Value.absent(),
      brand: blank(item.brand) && !blank(computer.manufacturer)
          ? Value(computer.manufacturer)
          : const Value.absent(),
      model: blank(item.model) && !blank(computer.model)
          ? Value(computer.model)
          : const Value.absent(),
    );
    if (fill != const db.EquipmentCompanion()) {
      await (_db.update(_db.equipment)..where((t) => t.id.equals(itemId)))
          .write(fill.copyWith(updatedAt: Value(now)));
      await _syncRepository.markRecordPending(
        entityType: 'equipment',
        recordId: itemId,
        localUpdatedAt: now,
      );
    }
    if (item.name != computer.name) {
      await (_db.update(_db.diveComputers)
            ..where((t) => t.id.equals(computerId)))
          .write(DiveComputersCompanion(name: Value(item.name)));
    }
  }

  /// Create a new dive computer
  Future<domain.DiveComputer> createComputer(
    domain.DiveComputer computer,
  ) async {
    try {
      _log.info('Creating dive computer: ${computer.name}');
      final id = computer.id.isEmpty ? _uuid.v4() : computer.id;
      final now = DateTime.now().millisecondsSinceEpoch;

      // One transaction for the whole creation (issue #2439): a failure part
      // way through used to leave the registry row behind with no pending
      // mark, and a caller retrying the save would then register the same
      // computer a second time under a fresh id.
      var relinked = 0;
      final equipmentId = await _db.transaction(() async {
        await _db
            .into(_db.diveComputers)
            .insert(
              DiveComputersCompanion(
                id: Value(id),
                diverId: Value(computer.diverId),
                name: Value(computer.name),
                manufacturer: Value(computer.manufacturer),
                model: Value(computer.model),
                serialNumber: Value(computer.serialNumber),
                firmwareVersion: Value(computer.firmwareVersion),
                connectionType: Value(computer.connectionType),
                bluetoothAddress: Value(computer.bluetoothAddress),
                lastDownloadTimestamp: Value(
                  computer.lastDownload?.millisecondsSinceEpoch,
                ),
                diveCount: Value(computer.diveCount),
                isFavorite: Value(computer.isFavorite),
                autoDownloadDisabled: Value(computer.autoDownloadDisabled),
                sidemountStandIn: Value(computer.sidemountStandIn),
                standInRealSlot: Value(computer.standInRealSlot),
                standInLeftSlot: Value(computer.standInLeftSlot),
                isBackup: Value(computer.isBackup),
                notes: Value(computer.notes),
                createdAt: Value(now),
                updatedAt: Value(now),
              ),
            );

        // Resolve the gear twin here, where a registry row is genuinely
        // inserted (v175). Since #3676 a computer always has its item: the
        // device gear heal also mints one for a computer left without, on
        // the same id chain. Pass the resolved id: the caller's may have
        // been empty and minted just above.
        final twinId = await DiveComputerGearResolver().resolveGearTwin(
          computer.copyWith(id: id),
        );
        if (twinId != null) {
          await _db.customStatement(
            'UPDATE dive_computers SET equipment_id = ? WHERE id = ?',
            [twinId, id],
          );
        } else {
          // The computer is saved without its item, and only the data
          // repairs mint one later (issue #6053).
          await RepairDebt.leaveToNextOpen(_db);
        }
        // Bound to an item the diver added by hand ("Connect and download",
        // issue #3676): the item is the one entry, so the computer takes its
        // name, and the item gains what it lacked of the device's identity.
        if (twinId != null && twinId == computer.equipmentId) {
          await _adoptBoundItem(id, twinId, computer, now);
        }

        // Marked pending ONCE, after the optional equipment_id write, so the
        // row carries a single HLC representing its final state. Marking on
        // either side of that update would spend two clock ticks on one
        // logical creation. Unconditional: a computer whose twin failed to
        // resolve is still a registered computer and still has to sync.
        await _syncRepository.markRecordPending(
          entityType: 'diveComputers',
          recordId: id,
          localUpdatedAt: now,
        );

        // If a computer with this hardware identity was deleted earlier, its
        // dives kept provenance snapshots; give them their link back.
        relinked = await _relinkOrphanedRows(id);
        return twinId;
      });
      // The relink's raw statements reach no watcher on their own.
      if (relinked > 0) _notifyRelinked();
      SyncEventBus.notifyLocalChange();

      _log.info('Created dive computer with id: $id');
      return computer.copyWith(
        id: id,
        equipmentId: equipmentId,
        createdAt: DateTime.fromMillisecondsSinceEpoch(now),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(now),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to create dive computer',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Update an existing dive computer. For a download, [downloadStart] is
  /// the computer as the download loaded it, so a column written while it
  /// ran is kept (see [diveComputerSaveColumns]).
  Future<void> updateComputer(
    domain.DiveComputer computer, {
    domain.DiveComputer? downloadStart,
  }) async {
    try {
      _log.info('Updating dive computer: ${computer.id}');
      final now = DateTime.now().millisecondsSinceEpoch;
      // One transaction (issue #5877): a relabel that reached the computer
      // but not its gear item would never be carried later, since every
      // later save already reads the new model as the stored one.
      final stored = await _db.transaction(() async {
        final row = await (_db.select(
          _db.diveComputers,
        )..where((t) => t.id.equals(computer.id))).getSingleOrNull();
        final columns = diveComputerSaveColumns(
          computer: computer,
          stored: row,
          downloadStart: downloadStart,
          now: now,
        );
        await (_db.update(
          _db.diveComputers,
        )..where((t) => t.id.equals(computer.id))).write(columns);
        await _syncRepository.markRecordPending(
          entityType: 'diveComputers',
          recordId: computer.id,
          localUpdatedAt: now,
        );
        // A download that relabeled the computer to the model it reports
        // relabels the gear item the app seeded with it.
        if (row != null) {
          await carryRelabelToItemAndDevices(
            _db,
            stored: row,
            saved: columns,
            now: now,
            stage: (entityType, id) => _syncRepository.markRecordPending(
              entityType: entityType,
              recordId: id,
              localUpdatedAt: now,
            ),
          );
        }
        return row;
      });
      SyncEventBus.notifyLocalChange();
      await _healSnapshotSerials(computer.id);
      // A serial given now, by hand or by a download that learned it, can
      // match sources a deleted entry for this hardware left behind
      // (issue #4465). Only a save that changes what sources are matched on
      // relinks: the save after every download leaves it as it was, and
      // Data tools covers the rest.
      if (stored != null &&
          _identityChanged(stored, computer) &&
          await _relinkOrphanedRows(computer.id) > 0) {
        _notifyRelinked();
        SyncEventBus.notifyLocalChange();
      }

      _log.info('Updated dive computer: ${computer.id}');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update dive computer: ${computer.id}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Whether saving [computer] over [stored] changes the hardware identity a
  /// downloaded source is matched on, by more than spelling.
  static bool _identityChanged(
    db.DiveComputer stored,
    domain.DiveComputer computer,
  ) {
    bool differs(String? a, String? b) =>
        normalizeComputerIdentityPart(a) != normalizeComputerIdentityPart(b);
    return differs(stored.manufacturer, computer.manufacturer) ||
        differs(stored.model, computer.model) ||
        differs(stored.serialNumber, computer.serialNumber);
  }

  /// Brings the serial copies on [computerId]'s downloaded sources and dives
  /// in line with the serial its record now holds (issue #4368): a download
  /// learns the serial only when it completes, so a computer's first
  /// download saved its copies empty. Local-only, like the data repair
  /// that does the same for the whole library. Best-effort: the computer is
  /// already saved, and a failure is left to the next open.
  Future<void> _healSnapshotSerials(
    String computerId, {
    bool includeDives = true,
  }) async {
    try {
      if (await healDownloadedSnapshotSerials(
            _db,
            computerId: computerId,
            includeDives: includeDives,
          ) >
          0) {
        _notifyRelinked();
      }
    } catch (e, stackTrace) {
      _log.warning(
        'Failed to update serial copies for dive computer: $computerId',
        error: e,
        stackTrace: stackTrace,
      );
      await RepairDebt.leaveToNextOpen(_db);
    }
  }

  /// Delete a dive computer
  ///
  /// Every dive referencing the computer keeps a `dive_data_sources` text
  /// snapshot (model + serial) of the device that produced it, backfilled
  /// here when missing, so the provenance record survives the delete and
  /// [_relinkOrphanedRows] can restore the links if the same hardware is
  /// added again. FK references in `dives`, `dive_profile_series`, and
  /// `dive_data_sources` are then nulled out so the delete is not blocked by
  /// foreign key constraints; the dive/profile/data-source rows themselves
  /// are preserved.
  Future<void> deleteComputer(String id) async {
    try {
      _log.info('Deleting dive computer: $id');

      final row = await (_db.select(
        _db.diveComputers,
      )..where((t) => t.id.equals(id))).getSingleOrNull();
      if (row != null) {
        await _backfillProvenanceSnapshots(
          _mapRowToComputer(row, diveCount: row.diveCount),
        );
        // A source saved before the computer knew its serial still has an
        // empty serial copy unless a heal has run since. Fill it while the
        // link still says which computer it is, or nothing would identify
        // the unit once the link is gone (issue #4465). The detach below
        // restamps and stages these rows, so the serial syncs with it. The
        // dives' copies are left as they are: the detach does not stage the
        // dives, so a serial filled there would stay on this device.
        // Best-effort like every other serial heal: it must not block the
        // delete.
        await _healSnapshotSerials(id, includeDives: false);
        // An Apple Watch recording carries only the link to its computer.
        // Give it the name while the link is there, or the active energy it
        // brought could not be told from energy left behind by another (see
        // DepartingWatchEnergy).
        if (_mapRowToComputer(row, diveCount: row.diveCount).isAppleWatch) {
          // child-clock: the detach below stamps and stages every source
          // linked to this computer, these among them.
          await (_db.update(_db.diveDataSources)..where(
                (t) => t.computerId.equals(id) & t.computerModel.isNull(),
              ))
              .write(
                const DiveDataSourcesCompanion(
                  computerModel: Value(domain.DiveComputer.appleWatchModel),
                ),
              );
        }
      }

      // Clear the series first: their FK is ON DELETE SET NULL, so the
      // dive_computers delete that follows would null series.computer_id via
      // the cascade without restamping hlc, and peers would never learn of
      // the change.
      await _profileSeries.clearComputer(id);
      await _tankSeries.clearComputer(id);
      // The tanks too: dive_tanks.computer_id is ON DELETE SET NULL as well,
      // and the caches' source stamp only sees a tank change through the
      // clock staging it stamps.
      await clearTankComputerLinks(
        _db,
        _syncRepository,
        (t) => t.computerId.equals(id),
        now: DateTime.now().millisecondsSinceEpoch,
      );

      // Clear FK references that would block the delete. dives.computer_id
      // has no ON DELETE action, so leaving it set fails the delete with
      // SqliteException(787) on any computer that a dive references (#823).
      final detachedDiveIds =
          await (_db.selectOnly(_db.dives)
                ..addColumns([_db.dives.id])
                ..where(_db.dives.computerId.equals(id)))
              .map((r) => r.read(_db.dives.id)!)
              .get();
      await _db.customStatement(
        'UPDATE dives SET computer_id = NULL WHERE computer_id = ?',
        [id],
      );
      // Restamped with the clear and staged, like the tanks above: the
      // export only carries a child that is marked or whose dive is, and
      // without the mark peers kept the deleted computer (#2644).
      final detachedSourceIds =
          await (_db.selectOnly(_db.diveDataSources)
                ..addColumns([_db.diveDataSources.id])
                ..where(_db.diveDataSources.computerId.equals(id)))
              .map((r) => r.read(_db.diveDataSources.id)!)
              .get();
      await _db.customStatement(
        'UPDATE dive_data_sources SET computer_id = NULL, hlc = ? '
        'WHERE computer_id = ?',
        [await _syncRepository.issueRowClock(), id],
      );
      final detachedAt = DateTime.now().millisecondsSinceEpoch;
      for (final sourceId in detachedSourceIds) {
        await _syncRepository.markRecordPending(
          entityType: 'diveDataSources',
          recordId: sourceId,
          localUpdatedAt: detachedAt,
        );
      }
      // Another computer that recorded one of them takes its place.
      await leaveUnlinkedDivesToNextOpen(_db, detachedDiveIds);
      // The v183 rung drops dive_profiles only once its rows have actually
      // moved into the series table, so a device whose pack threw still
      // carries it, and its computer_id FK has no ON DELETE action either.
      // Same #823 failure as dives.computer_id, so clear it the same way.
      // tank_pressure_profiles needs no equivalent: its FK is SET NULL.
      if (await _legacyProfilesTableExists()) {
        await _db.customStatement(
          'UPDATE dive_profiles SET computer_id = NULL WHERE computer_id = ?',
          [id],
        );
      }

      // Tombstoned before the computer goes: the FK cascade would delete
      // the connections with no tombstone, and a peer would keep them
      // (issue #3106).
      await DiveComputerConnectionRepository().deleteForComputer(id);
      // Its channel-only transmitter keys go with it; a serial key stays
      // (issue #3676).
      await TransmitterRepository().detachFromDeletedComputer(id);

      await (_db.delete(_db.diveComputers)..where((t) => t.id.equals(id))).go();
      await _syncRepository.logDeletion(
        entityType: 'diveComputers',
        recordId: id,
      );
      SyncEventBus.notifyLocalChange();
      _log.info('Deleted dive computer: $id');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete dive computer: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Whether the pre-v183 row-per-sample `dive_profiles` table is still in
  /// this database. Every current build reads samples from the series
  /// tables, so a hit here means the v183 pack could not finish and the
  /// table was deliberately kept for a later retry.
  Future<bool> _legacyProfilesTableExists() async {
    final rows = await _db
        .customSelect(
          "SELECT 1 FROM sqlite_master WHERE type = 'table' "
          "AND name = 'dive_profiles'",
        )
        .get();
    return rows.isNotEmpty;
  }

  /// Insert a `dive_data_sources` snapshot for every dive that references
  /// [computer] but has no data source row for it (dives imported before
  /// provenance rows existed). The snapshot's text columns are what the UI
  /// shows and what relinking matches on once the computer row is gone.
  Future<void> _backfillProvenanceSnapshots(
    domain.DiveComputer computer,
  ) async {
    final orphanDives = await _db
        .customSelect(
          'SELECT d.id AS dive_id, '
          'NOT EXISTS(SELECT 1 FROM dive_data_sources p '
          'WHERE p.dive_id = d.id AND p.is_primary = 1) AS needs_primary '
          'FROM dives d WHERE d.computer_id = ? AND NOT EXISTS('
          'SELECT 1 FROM dive_data_sources s WHERE s.dive_id = d.id '
          'AND s.computer_id = ?)',
          variables: [Variable(computer.id), Variable(computer.id)],
          readsFrom: {_db.dives, _db.diveDataSources},
        )
        .get();
    if (orphanDives.isEmpty) return;

    final now = DateTime.now();
    for (final row in orphanDives) {
      await _db
          .into(_db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion.insert(
              id: _uuid.v4(),
              diveId: row.read<String>('dive_id'),
              isPrimary: Value(row.read<int>('needs_primary') == 1),
              computerModel: Value(computer.fullName),
              computerSerial: Value(computer.serialNumber),
              sourceFormat: const Value('dive_computer'),
              importedAt: now,
              createdAt: now,
            ),
          );
    }
    _log.info(
      'Backfilled ${orphanDives.length} provenance snapshot(s) '
      'for computer ${computer.id}',
    );
  }

  /// Give the downloaded sources a deleted computer left behind back to
  /// [computerId] when they came from the same hardware (issue #4465), with
  /// their dives and profiles; see [OrphanedSourceRelinker]. Runs when a
  /// computer is created or saved, since either can complete the identity a
  /// source is matched on. Best-effort: a relink failure must never fail the
  /// save, and rolls back only its own writes (inside the creation's
  /// transaction, drift nests this one as a savepoint). Returns how many
  /// sources it linked.
  Future<int> _relinkOrphanedRows(String computerId) async {
    try {
      final linked = await _db.transaction(
        () => _relinker.relink(computerId: computerId),
      );
      if (linked > 0) {
        _log.info('Relinked $linked data source(s) to computer $computerId');
      }
      return linked;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to relink orphaned rows to computer $computerId',
        error: e,
        stackTrace: stackTrace,
      );
      return 0;
    }
  }

  /// Settings > Data tools > Relink data sources (issue #4465): give every
  /// downloaded source with no computer link the registered computer it came
  /// from, where that can be told, and return how many were linked. Unlike
  /// the relink on a computer save, this one reports a failure.
  Future<int> relinkOrphanedSources() async {
    try {
      final linked = await _db.transaction(_relinker.relink);
      if (linked > 0) {
        _notifyRelinked();
        SyncEventBus.notifyLocalChange();
      }
      _log.info('Relinked $linked orphaned data source(s)');
      return linked;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to relink orphaned data sources',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Wakes the dive and data source watchers after a relink or a serial
  /// heal, whose raw statements drift cannot attribute to a table on its
  /// own.
  void _notifyRelinked() => _db.notifyUpdates({
    TableUpdate.onTable(_db.diveDataSources, kind: UpdateKind.update),
    TableUpdate.onTable(_db.dives, kind: UpdateKind.update),
    // The relink also puts the computer's item on the dives (issue #4846).
    TableUpdate.onTable(_db.diveEquipment, kind: UpdateKind.update),
  });

  /// Set one computer's sidemount stand-in setting (issue #5484), leaving
  /// every other column as it is. The picks are written whether it is on or
  /// off, so turning it on again starts from them.
  Future<void> setSidemountStandIn(
    String id, {
    required bool enabled,
    required int realSlot,
    required int leftSlot,
  }) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(
        _db.diveComputers,
      )..where((t) => t.id.equals(id))).write(
        DiveComputersCompanion(
          sidemountStandIn: Value(enabled),
          standInRealSlot: Value(realSlot),
          standInLeftSlot: Value(leftSlot),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'diveComputers',
        recordId: id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set the sidemount stand-in setting of dive computer: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Set or clear one computer's opt-out from auto-download (issue #3361),
  /// leaving every other column as it is.
  Future<void> setAutoDownloadDisabled(String id, bool disabled) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(
        _db.diveComputers,
      )..where((t) => t.id.equals(id))).write(
        DiveComputersCompanion(
          autoDownloadDisabled: Value(disabled),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'diveComputers',
        recordId: id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set the auto-download opt-out of dive computer: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Set or clear one computer's backup mark (issue #6410), leaving every
  /// other column as it is.
  Future<void> setBackup(String id, bool isBackup) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(
        _db.diveComputers,
      )..where((t) => t.id.equals(id))).write(
        DiveComputersCompanion(
          isBackup: Value(isBackup),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'diveComputers',
        recordId: id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set the backup mark of dive computer: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Set a computer as the favorite (clears other favorites first for the same diver)
  Future<void> setFavoriteComputer(String id, {String? diverId}) async {
    try {
      _log.info('Setting favorite computer: $id');
      final now = DateTime.now().millisecondsSinceEpoch;

      // Clear all favorites for this diver (or all if no diverId)
      if (diverId != null) {
        await (_db.update(
          _db.diveComputers,
        )..where((t) => t.diverId.equals(diverId))).write(
          DiveComputersCompanion(
            isFavorite: const Value(false),
            updatedAt: Value(now),
          ),
        );
      } else {
        await (_db.update(_db.diveComputers)).write(
          DiveComputersCompanion(
            isFavorite: const Value(false),
            updatedAt: Value(now),
          ),
        );
      }

      // Set the new favorite
      await (_db.update(
        _db.diveComputers,
      )..where((t) => t.id.equals(id))).write(
        DiveComputersCompanion(
          isFavorite: const Value(true),
          updatedAt: Value(now),
        ),
      );

      final updated = await _db.select(_db.diveComputers).get();
      for (final row in updated) {
        await _syncRepository.markRecordPending(
          entityType: 'diveComputers',
          recordId: row.id,
          localUpdatedAt: now,
        );
      }
      SyncEventBus.notifyLocalChange();

      _log.info('Set favorite computer: $id');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set favorite computer: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Increment dive count for a computer
  Future<void> incrementDiveCount(String id, {int by = 1}) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.customStatement(
        '''
        UPDATE dive_computers
        SET dive_count = dive_count + ?,
            updated_at = ?
        WHERE id = ?
      ''',
        [by, now, id],
      );
      await _syncRepository.markRecordPending(
        entityType: 'diveComputers',
        recordId: id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to increment dive count for: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Update last download timestamp
  Future<void> updateLastDownload(String id) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(
        _db.diveComputers,
      )..where((t) => t.id.equals(id))).write(
        DiveComputersCompanion(
          lastDownloadTimestamp: Value(now),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'diveComputers',
        recordId: id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update last download for: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Update the last dive fingerprint after a successful import.
  ///
  /// This fingerprint is passed to libdivecomputer on the next download
  /// to enable incremental downloads (only new dives).
  Future<void> updateLastFingerprint(String id, String fingerprint) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(
        _db.diveComputers,
      )..where((t) => t.id.equals(id))).write(
        DiveComputersCompanion(
          lastDiveFingerprint: Value(fingerprint),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'diveComputers',
        recordId: id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update last fingerprint for: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Multi-Profile Operations
  // ============================================================================

  /// Get all computer IDs that have profiles for a given dive
  Future<List<String>> getComputerIdsForDive(String diveId) async {
    try {
      // Identity columns only: they live unencoded on the row, so there is
      // nothing to inflate here. Decoding the blobs also dropped a computer
      // whose samples would not decode, which this question is not about.
      final identities = await _profileSeries.getIdentitiesForDive(diveId);
      return {
        for (final s in identities)
          if (s.computerId != null) s.computerId!,
      }.toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get computer ids for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get computers with profiles for a given dive
  Future<List<domain.DiveComputer>> getComputersForDive(String diveId) async {
    try {
      final computerIds = await getComputerIdsForDive(diveId);
      if (computerIds.isEmpty) return [];

      final query = _db.select(_db.diveComputers)
        ..where((t) => t.id.isIn(computerIds));

      final rows = await query.get();
      return await _toComputers(rows);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get computers for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The dive_data_sources row for one download: provenance, summary
  /// numbers, the raw blob and its fingerprint. Shared by the new-dive and
  /// existing-dive branches of [importProfile] so both leave a row the
  /// re-download pass can find.
  DiveDataSourcesCompanion _downloadSourceCompanion({
    required String diveId,
    required String computerId,
    required bool isPrimary,
    required domain.DiveComputer? computer,
    required DateTime profileStartTime,
    required int durationSeconds,
    required double? maxDepth,
    required double? effectiveAvgDepth,
    required double? minWaterTemp,
    required double? cns,
    required double? otu,
    required int? surfaceIntervalSeconds,
    required int now,
    required double? entryLatitude,
    required double? entryLongitude,
    required double? exitLatitude,
    required double? exitLongitude,
    required String? decoAlgorithm,
    required int? gfLow,
    required int? gfHigh,
    required Uint8List? rawData,
    required Uint8List? rawFingerprint,
    required String? descriptorVendor,
    required String? descriptorProduct,
    required int? descriptorModel,
    required String? libdivecomputerVersion,
  }) {
    final nowDt = DateTime.fromMillisecondsSinceEpoch(now);
    return DiveDataSourcesCompanion.insert(
      id: _uuid.v4(),
      diveId: diveId,
      computerId: Value(computerId),
      isPrimary: Value(isPrimary),
      computerModel: Value(computer?.fullName),
      computerSerial: Value(computer?.serialNumber),
      sourceFormat: const Value('dive_computer'),
      maxDepth: Value(maxDepth),
      avgDepth: Value(effectiveAvgDepth),
      // What the computer measured: the runtime. Bottom time is derived from a
      // profile and never stored in its place, even when the source reports
      // one; that lands on the dive row only (issues #1798, #2421).
      duration: Value(durationSeconds),
      waterTemp: Value(minWaterTemp),
      entryLatitude: Value(entryLatitude),
      entryLongitude: Value(entryLongitude),
      exitLatitude: Value(exitLatitude),
      exitLongitude: Value(exitLongitude),
      entryTime: Value(profileStartTime),
      exitTime: Value(profileStartTime.add(Duration(seconds: durationSeconds))),
      cns: Value(cns),
      otu: Value(otu),
      surfaceInterval: Value(surfaceIntervalSeconds),
      decoAlgorithm: Value(decoAlgorithm),
      gradientFactorLow: Value(gfLow),
      gradientFactorHigh: Value(gfHigh),
      rawData: Value(rawData),
      rawFingerprint: Value(rawFingerprint),
      descriptorVendor: Value(descriptorVendor),
      descriptorProduct: Value(descriptorProduct),
      descriptorModel: Value(descriptorModel),
      libdivecomputerVersion: Value(libdivecomputerVersion),
      lastParsedAt: Value(rawData != null ? DateTime.now() : null),
      importedAt: nowDt,
      createdAt: nowDt,
    );
  }

  /// The id of the dive_data_sources row on [diveId] that describes
  /// [computerId], or null when the dive has no source row for that computer
  /// yet.
  ///
  /// Used to stamp the series row's `sourceId` at insert time (issue #1149).
  Future<String?> _dataSourceIdFor(String diveId, String computerId) async =>
      (await _dataSourceFor(diveId, computerId))?.id;

  /// The dive_data_sources row on [diveId] that describes [computerId].
  /// Primary first so a dive that somehow carries two rows for one computer
  /// resolves to the one the rest of the app treats as canonical.
  Future<db.DiveDataSourcesData?> _dataSourceFor(
    String diveId,
    String computerId,
  ) =>
      (_db.select(_db.diveDataSources)
            ..where(
              (t) => t.diveId.equals(diveId) & t.computerId.equals(computerId),
            )
            ..orderBy([
              (t) => OrderingTerm.desc(t.isPrimary),
              (t) => OrderingTerm.asc(t.createdAt),
            ])
            ..limit(1))
          .getSingleOrNull();

  /// Whether [diveId]'s row holds a computer tissue snapshot.
  Future<bool> _hasStoredTissue(String diveId) async {
    final row =
        await (_db.selectOnly(_db.dives)
              ..addColumns([_db.dives.computerTissueJson])
              ..where(_db.dives.id.equals(diveId)))
            .getSingleOrNull();
    return row?.read(_db.dives.computerTissueJson) != null;
  }

  /// Whether any reading of [diveId] holds the primary role: a primary
  /// source row or a primary profile series, other than [exceptSeries].
  Future<bool> _hasPrimaryReading(
    String diveId, {
    Set<String> exceptSeries = const {},
  }) async {
    final source =
        await (_db.selectOnly(_db.diveDataSources)
              ..addColumns([_db.diveDataSources.id])
              ..where(
                _db.diveDataSources.diveId.equals(diveId) &
                    _db.diveDataSources.isPrimary.equals(true),
              )
              ..limit(1))
            .getSingleOrNull();
    if (source != null) return true;
    final series =
        await (_db.selectOnly(_db.diveProfileSeries)
              ..addColumns([_db.diveProfileSeries.id])
              ..where(
                _db.diveProfileSeries.diveId.equals(diveId) &
                    _db.diveProfileSeries.isPrimary.equals(true) &
                    _db.diveProfileSeries.id.isNotIn(exceptSeries),
              )
              ..limit(1))
            .getSingleOrNull();
    return series != null;
  }

  // ============================================================================
  // Profile Import and Matching
  // ============================================================================

  /// Find a dive that matches a profile's timestamp within a tolerance window.
  /// Used during import to associate profiles with existing dives.
  ///
  /// [profileStartTime] - The start time of the profile being imported
  /// [toleranceMinutes] - Time window for matching (default 5 minutes)
  /// [durationSeconds] - Expected duration to help with matching
  /// [maxDepth] - Maximum depth to help with matching
  Future<String?> findMatchingDive({
    required DateTime profileStartTime,
    int toleranceMinutes = 5,
    int? durationSeconds,
    double? maxDepth,
  }) async {
    try {
      final match = await findMatchingDiveWithScore(
        profileStartTime: profileStartTime,
        toleranceMinutes: toleranceMinutes,
        durationSeconds: durationSeconds,
        maxDepth: maxDepth,
      );
      return match?.diveId;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to find matching dive for profile',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// Find a dive that matches with detailed scoring information.
  /// Returns a [DiveMatchResult] with the match details, or null if no match.
  Future<DiveMatchResult?> findMatchingDiveWithScore({
    required DateTime profileStartTime,
    int toleranceMinutes = 5,
    int? durationSeconds,
    double? maxDepth,
    String? diverId,
  }) async {
    try {
      final startMs = profileStartTime.millisecondsSinceEpoch;
      final toleranceMs = toleranceMinutes * 60 * 1000;

      // Normalize blank diverId to null so an empty string doesn't scope
      // the SQL filter to `diver_id = ''` and prevent real matches.
      final normalizedDiverId = diverId?.trim().isEmpty == true
          ? null
          : diverId;

      final result = await _db
          .customSelect(
            diveMatchCandidatesSql(scopedToDiver: normalizedDiverId != null),
            variables: [
              Variable(startMs),
              Variable(startMs - toleranceMs),
              Variable(startMs + toleranceMs),
              if (normalizedDiverId != null) Variable(normalizedDiverId),
            ],
          )
          .get();

      if (result.isEmpty) return null;

      // Weighted scorer for downloads: time 40%, depth 35%, duration 25%.
      // Time is scored in milliseconds over the SQL tolerance window, depth in
      // absolute meters (0-5 m), duration in seconds (0-10 min). Missing depth
      // or duration scores 1.0 (a `full: 0` band on a 0 value). No time gate:
      // the SQL pre-filter already bounds candidates to the tolerance window.
      final scorer = MatchScorer(
        timeWeight: 0.40,
        depthWeight: 0.35,
        durationWeight: 0.25,
        timeFull: 0,
        timeZero: toleranceMs.toDouble(),
        depthFull: 0,
        depthZero: 5.0,
        durationFull: 0,
        durationZero: 600,
      );

      // Score each candidate and find the best match
      DiveMatchResult? bestMatch;
      double bestScore = 0.0;

      for (final row in result) {
        final diveId = row.data['id'] as String;
        final timeDiff = row.data['time_diff'] as int;
        final diveDuration = row.data['total_seconds'] as int?;
        final diveMaxDepth = row.data['max_depth'] as double?;

        final durationDiff = (durationSeconds != null && diveDuration != null)
            ? (diveDuration - durationSeconds).abs()
            : null;
        final depthDiff = (maxDepth != null && diveMaxDepth != null)
            ? (diveMaxDepth - maxDepth).abs()
            : null;

        final score = scorer.score(
          timeValue: timeDiff.toDouble(),
          depthValue: depthDiff ?? 0.0,
          durationValue: durationDiff?.toDouble() ?? 0.0,
        );

        if (score > bestScore) {
          bestScore = score;
          bestMatch = DiveMatchResult(
            diveId: diveId,
            score: score,
            timeDifferenceMs: timeDiff,
            durationDifferenceSeconds: durationDiff,
            depthDifferenceMeters: depthDiff,
          );
        }
      }

      // Only return a match if score meets minimum threshold
      if (bestMatch != null && bestMatch.score >= 0.5) {
        return bestMatch;
      }

      return null;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to find matching dive with score',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// Existing `dive_profile_series` rows on [computerId] whose OWN recorded
  /// window (that series' first/last sample, not the dive's declared
  /// runtime) contains [time].
  ///
  /// Answers "did this computer already record something at this instant",
  /// for the case [findMatchingDiveWithScore]'s whole-dive time/depth/
  /// duration comparison cannot: a dive computer that splits one physical
  /// dive into two native log entries on a brief surface pause. If the
  /// first entry was later merged (in this app or another) into a longer
  /// dive, that merged dive's declared start no longer sits within
  /// [findMatchingDiveWithScore]'s tolerance window of the second entry's
  /// own start -- but the merged dive's profile still spans it, which this
  /// checks directly. Ordered most-recent-first; capped at 5 since this
  /// backs a per-candidate profile-curve comparison the caller does next.
  ///
  /// [computerId] is matched via `COALESCE(dps.computer_id, ds.computer_id,
  /// d.computer_id)`: a native download stamps it on the series row
  /// directly, but a file-imported dive's series can carry a null
  /// `computer_id` of its own, with the identity living instead on its
  /// `dive_data_sources` row (or, failing that, the dive row).
  ///
  /// Returns the matching series id alongside the dive id -- not just the
  /// dive -- because a consolidated or edited dive can hold more than one
  /// series, and only the specific one that satisfied this window check is
  /// safe to compare a curve against; the dive's merged, all-sources profile
  /// is not (it can mix in samples from a different computer entirely, or
  /// omit this exact series if a later edit superseded it). The candidate's
  /// [ContainedSegmentCandidate.effectiveStart] is the anchor the caller
  /// needs to turn its own dive's absolute start time into an offset on that
  /// series' own clock.
  Future<List<ContainedSegmentCandidate>> findComputerDivesContainingTime({
    required String computerId,
    required DateTime time,
    String? diverId,
  }) async {
    try {
      final timeMs = time.millisecondsSinceEpoch;
      final normalizedDiverId = diverId?.trim().isEmpty == true
          ? null
          : diverId;
      final diverClause = normalizedDiverId != null ? 'AND d.diver_id = ?' : '';
      final diverVars = normalizedDiverId != null
          ? [Variable(normalizedDiverId)]
          : <Variable>[];

      final result = await _db
          .customSelect(
            '''
        SELECT d.id AS dive_id, dps.id AS series_id,
          COALESCE(d.entry_time, d.dive_date_time) as effective_start
        FROM dives d
        JOIN dive_profile_series dps ON dps.dive_id = d.id
        LEFT JOIN dive_data_sources ds ON ds.id = dps.source_id
        WHERE COALESCE(dps.computer_id, ds.computer_id, d.computer_id) = ?
          AND d.is_planned = 0
          AND (COALESCE(d.entry_time, d.dive_date_time) + dps.start_timestamp * 1000) <= ?
          AND (COALESCE(d.entry_time, d.dive_date_time) + dps.end_timestamp * 1000) >= ?
          $diverClause
        ORDER BY effective_start DESC
        LIMIT 5
      ''',
            variables: [
              Variable(computerId),
              Variable(timeMs),
              Variable(timeMs),
              ...diverVars,
            ],
          )
          .get();

      return [
        for (final row in result)
          (
            diveId: row.data['dive_id'] as String,
            seriesId: row.data['series_id'] as String,
            effectiveStart: DateTime.fromMillisecondsSinceEpoch(
              row.data['effective_start'] as int,
            ),
          ),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to find computer dives containing time: $computerId',
        error: e,
        stackTrace: stackTrace,
      );
      return [];
    }
  }

  /// The specific profile series [findComputerDivesContainingTime] matched,
  /// so the caller compares against that series' own samples rather than
  /// the dive's merged, all-sources profile.
  Future<ProfileSeries?> getProfileSeriesById(String seriesId) =>
      _profileSeries.getSeriesById(seriesId);

  /// Get dive IDs that were imported from a specific computer.
  Future<List<String>> getDiveIdsForComputer(
    String computerId, {
    int? limit,
  }) async {
    try {
      final query =
          '''
        SELECT DISTINCT d.id, d.dive_date_time
        FROM dives d
        INNER JOIN dive_profile_series dp ON d.id = dp.dive_id
        WHERE dp.computer_id = ?
        ORDER BY d.dive_date_time DESC
        ${limit != null ? 'LIMIT $limit' : ''}
      ''';

      final result = await _db
          .customSelect(query, variables: [Variable(computerId)])
          .get();

      return result.map((row) => row.data['id'] as String).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dive ids for computer: $computerId',
        error: e,
        stackTrace: stackTrace,
      );
      return [];
    }
  }

  /// Remove existing profiles, derived rows, and data source for a
  /// dive+computer pair.
  ///
  /// Used by the replaceSource path so that a subsequent [importProfile] call
  /// inserts fresh data instead of short-circuiting. Also clears the derived
  /// rows importProfile re-creates (events, gas switches, tank pressure
  /// series). On a dive another source also recorded, only this computer's
  /// rows go, so its re-import leaves the other readings intact (#2582). A
  /// dive this computer alone recorded is cleared whole, which also takes
  /// the rows a database from before their computer column left unowned.
  ///
  /// Returns whether the cleared reading was the dive's primary, the role
  /// its re-import takes back.
  Future<bool> clearSourceAndProfiles({
    required String diveId,
    required String computerId,
  }) async {
    final sources = await (_db.select(
      _db.diveDataSources,
    )..where((t) => t.diveId.equals(diveId))).get();
    // Its primary series counts too: a Replace Source of the primary before
    // #2582 left that series primary and demoted the source row.
    final wasPrimary =
        sources.any((s) => s.computerId == computerId && s.isPrimary) ||
        await (_db.selectOnly(_db.diveProfileSeries)
                  ..addColumns([_db.diveProfileSeries.id])
                  ..where(
                    _db.diveProfileSeries.diveId.equals(diveId) &
                        _db.diveProfileSeries.computerId.equals(computerId) &
                        _db.diveProfileSeries.isPrimary.equals(true),
                  )
                  ..limit(1))
                .getSingleOrNull() !=
            null;
    // Another computer's series counts too: a profile attached before #2002
    // left that computer no source row.
    final sharedDive =
        sources.any((s) => s.computerId != computerId) ||
        await (_db.selectOnly(_db.diveProfileSeries)
                  ..addColumns([_db.diveProfileSeries.id])
                  ..where(
                    _db.diveProfileSeries.diveId.equals(diveId) &
                        _db.diveProfileSeries.computerId.isNotNull() &
                        _db.diveProfileSeries.computerId
                            .equals(computerId)
                            .not(),
                  )
                  ..limit(1))
                .getSingleOrNull() !=
            null;

    // The cleared events' tombstones (#1926), written in the delete's
    // transaction: one scope for this computer's events, and one per row of
    // another computer or none, never a dive-wide scope, which would also
    // take a computer a peer combined into the dive before the two synced.
    // importProfile stamps the fresh events after this, so their clocks are
    // newer and peers keep them. The diver's own events stay (#4109).
    await _db.transaction(
      () => deleteReplacedEvents(
        db: _db,
        sync: _syncRepository,
        diveId: diveId,
        computerId: computerId,
        onlyComputer: sharedDive,
      ),
    );
    if (sharedDive) {
      await _tankSeries.deleteOwnedByComputer(diveId, computerId);
    } else {
      await _tankSeries.deleteForDive(diveId);
    }
    // Tombstoned one by one: a peer's import only upserts switches, so one
    // removed here without a tombstone stayed there beside its replacement.
    final doomedSwitches =
        await (_db.select(_db.gasSwitches)..where(
              (t) =>
                  t.diveId.equals(diveId) &
                  (sharedDive
                      ? t.computerId.equals(computerId)
                      : const Constant(true)),
            ))
            .map((s) => s.id)
            .get();
    // One transaction, so a failure cannot leave a switch gone with no
    // tombstone for peers.
    if (doomedSwitches.isNotEmpty) {
      await _db.transaction(() async {
        await (_db.delete(
          _db.gasSwitches,
        )..where((t) => t.id.isIn(doomedSwitches))).go();
        for (final id in doomedSwitches) {
          await _syncRepository.logDeletion(
            entityType: 'gasSwitches',
            recordId: id,
          );
        }
      });
    }
    // Delete profile points for this computer+dive
    await _profileSeries.deleteByComputer(diveId, computerId);
    // Whatever series survive that (deleteByComputer never matches the
    // null-computer series a manual edit writes) must give up their
    // source_id explicitly before the row they point at goes: the FK is ON
    // DELETE SET NULL, so the cascade would strip their attribution with no
    // updated_at bump, no hlc restamp and nothing pending, leaving this
    // device to resolve their owner differently from every peer forever (see
    // ProfileSeriesRepository.clearSource). One transaction with the delete,
    // so a failure between them cannot publish series that gave up an
    // attribution the source row still claims.
    await _db.transaction(() async {
      final doomed =
          await (_db.select(_db.diveDataSources)..where(
                (t) =>
                    t.diveId.equals(diveId) & t.computerId.equals(computerId),
              ))
              .get();
      // What the replacing reading takes over from the rows going here (see
      // [_ReplacedReading]): read before clearSource strips the series.
      final doomedIds = [for (final s in doomed) s.id];
      if (doomedIds.isNotEmpty) {
        final record = await RemovedCylinders.read(_db, diveId);
        _replacedReadings[_replacedKey(diveId, computerId)] = (
          seriesIds: {
            for (final id
                in await (_db.selectOnly(_db.diveProfileSeries)
                      ..addColumns([_db.diveProfileSeries.id])
                      ..where(_db.diveProfileSeries.sourceId.isIn(doomedIds)))
                    .map((r) => r.read(_db.diveProfileSeries.id)!)
                    .get())
              id,
          },
          reconciled: doomedIds.any(record.isReconciled),
        );
      }
      for (final source in doomed) {
        await _profileSeries.clearSource(source.id);
      }
      // The tanks' twin of that (v251, issue #2716): the tank rows stay,
      // and the replacing reading claims them again.
      await clearTankSourceLinks(
        _db,
        _syncRepository,
        (t) => t.sourceId.isIn([for (final s in doomed) s.id]),
        now: DateTime.now().millisecondsSinceEpoch,
      );
      // Delete the data source row for this computer+dive
      await _db.customStatement(
        'DELETE FROM dive_data_sources WHERE dive_id = ? AND computer_id = ?',
        [diveId, computerId],
      );
      // Tombstoned, as every other row cleared here is: a peer's import only
      // upserts source rows, so without one the replaced row stayed there
      // beside its replacement, a second source of this computer.
      for (final id in doomedIds) {
        await _syncRepository.logDeletion(
          entityType: 'diveDataSources',
          recordId: id,
        );
      }
    });
    // A row deleted above can have been the last reference to a stored import
    // file (issue #478). Swept after the transaction commits, so a failure
    // leaks a row rather than stranding a surviving source row on bytes that
    // are gone.
    await _importedFileReclaimer.reclaimOrphans();
    return wasPrimary;
  }

  /// Import a profile and associate it with a dive (creating one if needed).
  ///
  /// Returns the dive ID the profile was associated with.
  Future<String> importProfile({
    required String computerId,
    required DateTime profileStartTime,
    required List<ProfilePointData> points,
    required int durationSeconds,
    double? maxDepth,
    double? avgDepth,
    bool isPrimary = false,
    String? diverId,
    List<TankData>? tanks,
    String? decoAlgorithm,
    DiveMode diveMode = DiveMode.oc,
    int? gfLow,
    int? gfHigh,
    int? decoConservatism,
    // CCR/SCR diluent gas mix (issue #1879), derived from the resolved tank
    // list's Diluent cylinder by the caller. Null when the download had none
    // (OC dive, or a CCR dive whose transmitter naming did not resolve to a
    // role). Only ever written for a brand-new dive row below; a dive
    // matched to an existing row keeps whatever diluent it already has, the
    // same way every other field in that branch is left untouched.
    double? diluentO2,
    double? diluentHe,
    // Tissue state the computer reported for the dive as a whole; stored
    // verbatim. On an update the dive's primary reading replaces the stored
    // snapshot, null included; a secondary one only fills a dive with none.
    ComputerTissueSnapshot? computerTissue,
    List<EventData>? events,
    List<GasSwitchData>? gasSwitches,
    int? diveNumber,
    bool forceNew = false,
    Uint8List? rawData,
    Uint8List? rawFingerprint,
    String? descriptorVendor,
    String? descriptorProduct,
    int? descriptorModel,
    String? libdivecomputerVersion,
    double? entryLatitude,
    double? entryLongitude,
    double? exitLatitude,
    double? exitLongitude,
    // Minimum water temperature the computer reported for the dive as a
    // whole. Some computers (the Cressi Leonardo among them) log it only in
    // the dive header and never as a sample, so it cannot be recovered from
    // the profile points.
    double? minTemperature,
    // Atmospheric pressure in bar the computer measured at the surface
    // (issue #4208), already checked against the plausible window. A new
    // dive takes it; see the update branch for an existing one.
    double? surfacePressure,
    // A dive summary the source reported itself rather than one derived from
    // the profile (Garmin's FIT dive_summary, issue #1798). Like the diluent
    // above, the dive row only takes them when it is brand new; the
    // download's own data source row takes them either way, except the
    // bottom time: that row keeps the measured runtime (issue #2421). The
    // start CNS has no column on the source row, so only a new dive keeps it
    // (issue #2555).
    int? bottomTimeSeconds,
    int? surfaceIntervalSeconds,
    WaterType? waterType,
    double? cnsStart,
    double? cnsEnd,
    double? otu,
    // Attach to this dive instead of matching by time (issue #2002). A
    // planned dive being filled may share its minute with a sibling in
    // another profile, so the time match could land on the wrong row. A
    // replace-source re-import names its dive too (with [addMissingTanks]),
    // as the dive it cleared may have moved since; that dive is a matched
    // one, not a plan this download fills.
    String? targetDiveId,
    // On an existing dive, insert a row for each parsed tank whose index no
    // stored tank holds, so its pressure series has somewhere to land, unless
    // the diver removed that cylinder (issue #5520). Set by a replace-source
    // re-import, whose fresh parse can report a cylinder the stored reading
    // never had (a sidemount pair's second transmitter, #2517). Off for a
    // second computer matched onto the dive, whose tanks are the cylinders
    // already stored rather than new ones.
    bool addMissingTanks = false,
    // The trip whose dates cover the dive (issue #3022), resolved by the
    // caller. Like the diluent above, only a brand-new dive row takes it: a
    // dive matched to an existing row keeps the trip the diver gave it, or
    // left it out of.
    String? tripId,
    // The diver's "Tank pressure at surfacing" setting: a cylinder whose end
    // pressure is derived from its own series below takes the reading at
    // surfacing rather than whatever the computer logged on the surface
    // afterwards, such as a closed valve's 0 bar (issue #5000).
    bool trimTankPressureAtSurfacing = true,
  }) async {
    try {
      _log.info('Importing profile from computer $computerId');
      final now = DateTime.now().millisecondsSinceEpoch;

      // Try to find an existing dive (skip matching when forceNew is true)
      final matchedDiveId = forceNew
          ? null
          : (targetDiveId ??
                await findMatchingDive(
                  profileStartTime: profileStartTime,
                  durationSeconds: durationSeconds,
                ));

      final diveId = matchedDiveId ?? _uuid.v4();
      final isNewDive = matchedDiveId == null;
      // The set the defaulter chose for a new dive, and the sets linked to
      // this computer. Their weights and cylinders wait until the
      // computer's own tanks are written.
      String? defaultSetId;
      var computerSetIds = const <String>[];

      if (isNewDive) {
        // Create a new dive for this profile
        _log.info('No matching dive found, creating new dive');

        // Max CNS across the profile samples. Both the dive row and the
        // provenance row below are filled from it, so ReparseService (which
        // derives the same value from stored raw_data) stays in agreement.
        // Scoped to this branch because both consumers live here; a profile
        // that matches an existing dive must not pay the traversal.
        final sampleCns = points.map((p) => p.cns).whereType<double>().toList();
        final maxCns = sampleCns.isNotEmpty
            ? sampleCns.reduce((a, b) => a > b ? a : b)
            : null;

        // Calculate exit time from entry time + duration
        final entryTimeMs = profileStartTime.millisecondsSinceEpoch;
        final exitTimeMs = entryTimeMs + (durationSeconds * 1000);

        // Look up computer details to store on the dive record
        final computer = await getComputerById(computerId);

        // Use provided avgDepth, or calculate from profile points
        final effectiveAvgDepth = avgDepth ?? _meanDepthOf(points);

        // durationSeconds from the dive computer is total runtime,
        // not bottom time. A bottom time the source reported wins (#1798);
        // otherwise calculate it from the profile, bounded by that runtime
        // so it cannot come out longer than the dive (issue #1642).
        final effectiveBottomTimeSeconds =
            BottomTimeCalculator.secondsForRecordedDive(
              reportedSeconds: bottomTimeSeconds,
              samples: [
                for (final point in points)
                  (timestamp: point.timestamp, depth: point.depth),
              ],
              totalDurationSeconds: durationSeconds,
            );

        // The source's own end-of-dive CNS wins over the highest sample.
        final effectiveCnsEnd = cnsEnd ?? maxCns;

        // Downloaded profiles carry no dive type (#1513: no longer inferred
        // from deco indicators either), so every dive lands on the built-in
        // 'recreational' type.
        const diveTypeId = 'recreational';

        await _db
            .into(_db.dives)
            .insert(
              DivesCompanion(
                id: Value(diveId),
                diverId: Value(diverId),
                diveNumber: Value(diveNumber),
                diveDateTime: Value(entryTimeMs),
                entryTime: Value(entryTimeMs),
                exitTime: Value(exitTimeMs),
                bottomTime: Value(effectiveBottomTimeSeconds),
                runtime: Value(durationSeconds),
                maxDepth: Value(maxDepth),
                avgDepth: Value(effectiveAvgDepth),
                // NOT NULL with a default of 0, which stands when the
                // source reports no start CNS.
                cnsStart: cnsStart == null
                    ? const Value.absent()
                    : Value(cnsStart),
                cnsEnd: Value(effectiveCnsEnd),
                otu: Value(otu),
                surfaceIntervalSeconds: Value(surfaceIntervalSeconds),
                waterType: Value(waterType?.name),
                // Populated so DiveConsolidationService (Task 5) can attribute
                // consolidated children and enforce its same-computer guard;
                // without this the dives row's own computerId stayed null
                // even though every child row (profiles, tanks, data source)
                // already carried it.
                computerId: Value(computerId),
                diveComputerModel: Value(computer?.fullName),
                diveComputerSerial: Value(computer?.serialNumber),
                diveComputerFirmware: Value(computer?.firmwareVersion),
                gradientFactorLow: Value(gfLow),
                gradientFactorHigh: Value(gfHigh),
                decoAlgorithm: Value(decoAlgorithm),
                decoConservatism: Value(decoConservatism),
                computerTissueJson: Value(computerTissue?.encode()),
                diveMode: Value(diveMode.code),
                // Only set when the caller resolved a Diluent cylinder,
                // never a fabricated default -- an OC dive or a CCR dive
                // whose transmitter naming didn't resolve to a role stays
                // without one, exactly as if no diluent had been entered.
                diluentO2: diluentO2 != null
                    ? Value(diluentO2)
                    : const Value.absent(),
                diluentHe: diluentO2 != null
                    ? Value(diluentHe ?? 0.0)
                    : const Value.absent(),
                diveType: const Value(diveTypeId),
                tripId: Value(tripId),
                createdAt: Value(now),
                updatedAt: Value(now),
                entryLatitude: Value(entryLatitude),
                entryLongitude: Value(entryLongitude),
                exitLatitude: Value(exitLatitude),
                exitLongitude: Value(exitLongitude),
                surfacePressure: Value(surfacePressure),
              ),
            );

        final diveTypeRowId = _uuid.v4();
        await _db
            .into(_db.diveDiveTypes)
            .insert(
              DiveDiveTypesCompanion(
                id: Value(diveTypeRowId),
                diveId: Value(diveId),
                diveTypeId: const Value(diveTypeId),
                createdAt: Value(now),
              ),
            );
        await _syncRepository.markRecordPending(
          entityType: 'diveDiveTypes',
          recordId: diveTypeRowId,
          localUpdatedAt: now,
        );

        await _syncRepository.markRecordPending(
          entityType: 'dives',
          recordId: diveId,
          localUpdatedAt: now,
        );

        // Auto-apply the diver's default / geofenced equipment set to this
        // freshly downloaded dive (only when it has no equipment yet). Entry
        // and exit GPS fixes drive geofence matching.
        final defaultPoints = <GeoPoint>[
          if (entryLatitude != null && entryLongitude != null)
            GeoPoint(entryLatitude, entryLongitude),
          if (exitLatitude != null && exitLongitude != null)
            GeoPoint(exitLatitude, exitLongitude),
        ];
        defaultSetId = await DiveEquipmentDefaulter().applyDefaultSetIfEmpty(
          diveId: diveId,
          diverId: diverId,
          divePoints: defaultPoints,
        );

        // After the defaulter, never before: the defaulter bails on a dive
        // that already has equipment, so linking first would suppress the
        // diver's default and geofenced sets.
        await DiveComputerGearLinker().linkComputerGearForDive(diveId: diveId);

        // Apply every equipment set that lists this computer as a member
        // (issue #1020), e.g. a CCR rig set that bundles the controller with
        // drysuit and tec fins. Additive, independent of the defaulter above.
        computerSetIds = await EquipmentSetForComputerLinker().linkComputerSets(
          diveId: diveId,
        );

        // Auto-link a pre-dive checklist session started shortly before
        // this dive's entry time.
        await ChecklistDiveLinker().autoLinkForDive(
          diveId: diveId,
          diverId: diverId,
          diveStart: wallClockUtcFromMillis(entryTimeMs),
        );

        // Fill altitude from the entry/exit GPS fixes (best-effort). Awaited
        // rather than fire-and-forget so the write cannot outlive the download
        // and race a database close; the shared cache keeps the cost bounded.
        await _altitudeEnricher.applyForDownloadedDive(
          diveId: diveId,
          points: defaultPoints,
        );

        // Create a data source record for provenance tracking.
        // Derive water temp from profile samples when the computer reported no
        // top-level value (e.g. Shearwater); maxCns is derived at the top of
        // this branch. The header value wins where there is one, and a missing
        // header value never blanks a temperature the samples do carry, which
        // is the same order re-parse applies (ReparseService._minWaterTemp).
        final sampleTemps = points
            .map((p) => p.temperature)
            .whereType<double>()
            .toList();
        final minWaterTemp =
            minTemperature ??
            (sampleTemps.isNotEmpty
                ? sampleTemps.reduce((a, b) => a < b ? a : b)
                : null);

        await _db
            .into(_db.diveDataSources)
            .insert(
              _downloadSourceCompanion(
                diveId: diveId,
                computerId: computerId,
                isPrimary: true,
                computer: computer,
                profileStartTime: profileStartTime,
                durationSeconds: durationSeconds,
                maxDepth: maxDepth,
                effectiveAvgDepth: effectiveAvgDepth,
                minWaterTemp: minWaterTemp,
                cns: effectiveCnsEnd,
                otu: otu,
                surfaceIntervalSeconds: surfaceIntervalSeconds,
                now: now,
                entryLatitude: entryLatitude,
                entryLongitude: entryLongitude,
                exitLatitude: exitLatitude,
                exitLongitude: exitLongitude,
                decoAlgorithm: decoAlgorithm,
                gfLow: gfLow,
                gfHigh: gfHigh,
                rawData: rawData,
                rawFingerprint: rawFingerprint,
                descriptorVendor: descriptorVendor,
                descriptorProduct: descriptorProduct,
                descriptorModel: descriptorModel,
                libdivecomputerVersion: libdivecomputerVersion,
              ),
            );

        isPrimary = true; // First profile is always primary
      }

      // What a Replace Source of this computer just cleared on this dive,
      // taken here whatever follows so it never outlives this import. Only
      // the Replace Source re-import itself uses it (it names the dive and
      // adds the computer's missing cylinders): a note left by a clear whose
      // re-import failed never reaches a later, unrelated download.
      final note = _replacedReadings.remove(_replacedKey(diveId, computerId));
      final replaced = targetDiveId == diveId && addMissingTanks ? note : null;
      final carriedSeries = replaced?.seriesIds ?? const <String>{};

      // The re-download guard: this computer already contributed a series.
      if (await _profileSeries.hasSeriesForComputer(diveId, computerId)) {
        _log.info('Profile from this computer already exists for dive $diveId');
        return diveId;
      }

      // If this dive has no series yet, make this one primary
      final hadSeries = await _profileSeries.hasAnySeries(diveId);
      // One role for this reading's series and its source row (#2582). The
      // source row says which it is when it survives, even on a dive with no
      // series yet (a summary-only row); otherwise the reading is primary on
      // a dive with nothing yet, and elsewhere the caller's request holds
      // only while no other reading has the role, so a dive never carries
      // two primaries.
      final ownSource = isNewDive
          ? null
          : await _dataSourceFor(diveId, computerId);
      if (ownSource != null) {
        isPrimary = ownSource.isPrimary;
      } else if (!hadSeries) {
        isPrimary = true;
      } else if (!isNewDive) {
        // The series the replaced reading owned that outlive it are this
        // reading's again below, so a live edit among them holds no role
        // apart from it.
        isPrimary =
            isPrimary &&
            !await _hasPrimaryReading(diveId, exceptSeries: carriedSeries);
      }
      // A live edit this reading takes back stays the dive's live profile:
      // its source row takes the primary role the replaced one held, and its
      // fresh recording lands beneath the edit, as a re-parse lands it
      // (ReparseService's beneathEdit), so the dive has one live profile.
      final beneathEdit =
          isPrimary &&
          carriedSeries.isNotEmpty &&
          await (_db.selectOnly(_db.diveProfileSeries)
                    ..addColumns([_db.diveProfileSeries.id])
                    ..where(
                      _db.diveProfileSeries.id.isIn(carriedSeries) &
                          _db.diveProfileSeries.isPrimary.equals(true),
                    )
                    ..limit(1))
                  .getSingleOrNull() !=
              null;

      // A profile attached to an existing dive used to leave no
      // dive_data_sources row, so its fingerprint was invisible to the
      // re-download pass and the series had no owning source (issue #2002).
      // Primary when the dive had nothing yet, or when it takes back the
      // role a replaced reading held (#2582); a secondary otherwise.
      //
      // Whether this reading took the primary role from another source's
      // row, whose tissue snapshot it then must not clear (#2556).
      var displacedPrimary = false;
      if (!isNewDive && ownSource == null) {
        // A dive can already hold a summary-only source row and no series:
        // a UDDF import writes one for every dive it creates. The download
        // is about to become this dive's profile, so it takes the primary
        // flag and any older primary loses it. Readers resolve "the"
        // primary with LIMIT 1, so two primaries would be ambiguous.
        if (isPrimary) {
          final demoted =
              await (_db.update(_db.diveDataSources)..where(
                    (t) => t.diveId.equals(diveId) & t.isPrimary.equals(true),
                  ))
                  .write(
                    DiveDataSourcesCompanion(
                      isPrimary: const Value(false),
                      // A fresh clock, so a peer's older copy cannot make
                      // it the primary again (#2644).
                      hlc: Value(await _syncRepository.issueRowClock()),
                    ),
                  );
          displacedPrimary = demoted > 0;
        }
        final existingSampleTemps = points
            .map((p) => p.temperature)
            .whereType<double>()
            .toList();
        final existingSampleCns = points
            .map((p) => p.cns)
            .whereType<double>()
            .toList();
        await _db
            .into(_db.diveDataSources)
            .insert(
              _downloadSourceCompanion(
                diveId: diveId,
                computerId: computerId,
                isPrimary: isPrimary,
                computer: await getComputerById(computerId),
                profileStartTime: profileStartTime,
                durationSeconds: durationSeconds,
                maxDepth: maxDepth,
                effectiveAvgDepth: avgDepth ?? _meanDepthOf(points),
                minWaterTemp:
                    minTemperature ??
                    (existingSampleTemps.isNotEmpty
                        ? existingSampleTemps.reduce((a, b) => a < b ? a : b)
                        : null),
                cns:
                    cnsEnd ??
                    (existingSampleCns.isNotEmpty
                        ? existingSampleCns.reduce((a, b) => a > b ? a : b)
                        : null),
                otu: otu,
                surfaceIntervalSeconds: surfaceIntervalSeconds,
                now: now,
                entryLatitude: entryLatitude,
                entryLongitude: entryLongitude,
                exitLatitude: exitLatitude,
                exitLongitude: exitLongitude,
                decoAlgorithm: decoAlgorithm,
                gfLow: gfLow,
                gfHigh: gfHigh,
                rawData: rawData,
                rawFingerprint: rawFingerprint,
                descriptorVendor: descriptorVendor,
                descriptorProduct: descriptorProduct,
                descriptorModel: descriptorModel,
                libdivecomputerVersion: libdivecomputerVersion,
              ),
            );
      }

      // Attribute the samples to the dive_data_sources row that describes
      // this computer's reading (issue #1149), so a later primary swap
      // promotes them by identity instead of re-deriving ownership from
      // computerId. Null when no source row exists yet; consumers fall back
      // to the pre-v154 computerId convention.
      final ownerSourceId = await _dataSourceIdFor(diveId, computerId);
      if (replaced != null && ownerSourceId != null) {
        // The replaced source's surviving series name the row that replaces
        // it, as they named the row it replaced, each restamped so peers
        // learn (see [_ReplacedReading]).
        if (carriedSeries.isNotEmpty) {
          await _db.transaction(() async {
            await (_db.update(
              _db.diveProfileSeries,
            )..where((t) => t.id.isIn(carriedSeries))).write(
              db.DiveProfileSeriesCompanion(
                sourceId: Value(ownerSourceId),
                updatedAt: Value(now),
              ),
            );
            for (final id in carriedSeries) {
              await _syncRepository.markRecordPending(
                entityType: ProfileSeriesRepository.entityType,
                recordId: id,
                localUpdatedAt: now,
              );
            }
          });
        }
        // A cleared row that was accounted for leaves its replacement
        // accounted for too: this import writes every cylinder the reading
        // holds that the diver has not removed, as a new dive does below.
        if (replaced.reconciled) {
          await recordSourceAccounted(
            _db,
            _syncRepository,
            diveId: diveId,
            sourceId: ownerSourceId,
            now: now,
          );
        }
      }
      // A new dive holds every cylinder this computer read, so a re-parse
      // adds one a parser fix finds (issue #5520).
      if (isNewDive && ownerSourceId != null) {
        await recordSourceAccounted(
          _db,
          _syncRepository,
          diveId: diveId,
          sourceId: ownerSourceId,
          now: DateTime.now().millisecondsSinceEpoch,
        );
      }

      if (points.isNotEmpty) {
        await _profileSeries.insertSeries(
          diveId: diveId,
          computerId: computerId,
          sourceId: ownerSourceId,
          isPrimary: isPrimary && !beneathEdit,
          // A download is a computer import whether or not the dive already
          // had a series, matching how the v257 backfill classifies it.
          revisionKind: 'computer_import',
          isEdit: false,
          samples: [for (final point in points) _sampleFromPointData(point)],
        );
      }

      // Profile data changed (new source added or re-imported): drop any
      // stored safety review so it recomputes against the new profile.
      // No-op for a brand-new dive.
      await SafetyFindingsRepository.clearReviewForDive(
        _db,
        _syncRepository,
        diveId,
      );

      // Map to track tank index → tank ID for pressure data
      final tankIdsByIndex = <int, String>{};
      // Map gas mix (o2%, he%) → tank ID, so gas switches can be linked to the
      // cylinder that actually holds the gas even when the stored tank order
      // does not match the parsed cylinder index (e.g. a replace-source
      // re-download that keeps pre-existing, possibly user-edited, tanks).
      // A mix held by several cylinders (a sidemount pair, doubles) keeps the
      // first of them: a switch to that gas is to the primary cylinder, not
      // to whichever of its partners happened to be listed last.
      final tankIdByGas = <(double, double), String>{};
      // Parsed indices whose cylinder this computer's own reading was
      // matched to by source index, or that this import inserted: a switch
      // to one of them goes to that cylinder, whatever its mix, since the
      // computer named the transmitter. A sidemount pair on one gas, or a
      // stand-in mix the stored row no longer holds, cannot be told apart
      // by mix (issue #5484).
      final slotMatched = <int>{};
      // Parsed indices of the tanks this import inserted, whose start and end
      // pressures may still need deriving from their own series.
      final insertedTankIndices = <int>{};

      // Batch insert for performance. A row is shown at its parsed index
      // unless [firstOrder] gives the order to number the batch from.
      Future<void> insertTanks(List<TankData> toInsert, {int? firstOrder}) =>
          _db.batch((batch) {
            for (final (i, tank) in toInsert.indexed) {
              final tankId = _uuid.v4();
              tankIdsByIndex[tank.index] = tankId;
              tankIdByGas.putIfAbsent((
                tank.o2Percent,
                tank.hePercent,
              ), () => tankId);
              insertedTankIndices.add(tank.index);

              batch.insert(
                _db.diveTanks,
                DiveTanksCompanion(
                  id: Value(tankId),
                  diveId: Value(diveId),
                  computerId: Value(computerId),
                  // The reading the tank came from (v251, issue #2716), as
                  // for the samples above.
                  sourceId: Value(ownerSourceId),
                  volume: Value(tank.volumeLiters),
                  workingPressure: Value.absentIfNull(tank.workingPressure),
                  tankMaterial: Value.absentIfNull(tank.material),
                  presetName: Value.absentIfNull(tank.presetName),
                  startPressure: Value(tank.startPressure),
                  endPressure: Value(tank.endPressure),
                  o2Percent: Value(tank.o2Percent),
                  hePercent: Value(tank.hePercent),
                  tankOrder: Value(
                    firstOrder == null ? tank.index : firstOrder + i,
                  ),
                  tankRole: Value(tank.role ?? 'backGas'),
                  roleSource: Value(tank.roleSource),
                  transmitterSerial: Value(tank.transmitterSerial),
                  equipmentId: Value.absentIfNull(tank.equipmentId),
                  tankName: Value.absentIfNull(tank.tankName),
                  // The parsed index this row's computer data comes from
                  // (issue #1314); re-parse keys on it.
                  sourceTankIndex: Value(tank.index),
                ),
              );
              _log.info(
                'Created tank ${tank.index}: '
                'O2=${tank.o2Percent}%, start=${tank.startPressure} bar, '
                'end=${tank.endPressure} bar',
              );
            }
          });

      if (isNewDive && tanks != null && tanks.isNotEmpty) {
        _log.info('Importing ${tanks.length} tanks for dive $diveId');
        await insertTanks(tanks);
      } else if (!isNewDive) {
        // For existing dives, fetch tank IDs
        final existingTanks =
            await (_db.select(_db.diveTanks)
                  ..where((t) => t.diveId.equals(diveId))
                  ..orderBy([(t) => OrderingTerm.asc(t.tankOrder)]))
                .get();
        if (addMissingTanks && tanks != null && tanks.isNotEmpty) {
          // This computer's own reading again, so its rows are found the way
          // a re-parse finds them: by source index, which a diver's
          // reassignment moves, before falling back to the stored order.
          // A cylinder the diver added is never this reading's cylinder at
          // its list position: a gas the first download omitted gets a row
          // of its own, as a re-parse gives it (isDiverAddedTank).
          final candidates = [
            for (final t in existingTanks)
              if (!isDiverAddedTank(
                t,
                existingTanks,
                computerId: computerId,
                sourceAccounted: replaced?.reconciled ?? false,
              ))
                t,
          ];
          final matches = pairFileTanksByPressure(
            matchStoredTanks(candidates, [
              for (final tank in tanks) tank.index,
            ], computerId: computerId),
            candidates,
            [
              for (final tank in tanks)
                (index: tank.index, startPressure: tank.startPressure),
            ],
            computerId: computerId,
          );
          final serialNow = DateTime.now().millisecondsSinceEpoch;
          for (final MapEntry(key: index, value: row) in matches.entries) {
            tankIdsByIndex[index] = row.id;
            slotMatched.add(index);
            // A cylinder a file import left without its transmitter takes
            // this reading's, once the start pressures agree (#4388).
            final reading = tanks.firstWhere((t) => t.index == index);
            final serial = serialToFill(
              row,
              readingSerial: reading.transmitterSerial,
              readingStartPressure: reading.startPressure,
            );
            if (serial != null) {
              await writeStoredTankSerial(
                _db,
                _syncRepository,
                row.id,
                serial,
                now: serialNow,
              );
            }
          }
          // A cylinder the diver removed is not added back, as a re-parse
          // does not add it (issue #5520): its entry names this computer's
          // index, which a re-download reads again.
          final removed = (await RemovedCylinders.read(_db, diveId)).removed;
          bool wasRemoved(TankData tank) => removed.any(
            (c) => c.isParsedTank(computerId: computerId, index: tank.index),
          );
          // A gas with no row of its own may be one a combine folded into
          // another computer's cylinder, which records this computer as
          // sharing it: the reading goes there, not to a second copy of
          // the cylinder (issue #5799). The cylinders still on the dive are
          // matched first, through every rule, so a removed one never takes
          // a shared row one of them fits; alone, a removed one still pairs,
          // as the diver may have removed the duplicate this bug left.
          final unmatched = [
            for (final tank in tanks)
              if (!matches.containsKey(tank.index)) tank,
          ];
          Map<int, db.DiveTank> matchShared(
            Iterable<TankData> group,
            Iterable<db.DiveTank> taken,
          ) => matchSharedTanks(
            existingTanks,
            [
              for (final tank in group)
                (
                  index: tank.index,
                  o2Percent: tank.o2Percent,
                  hePercent: tank.hePercent,
                  role: tank.role,
                  transmitterSerial: tank.transmitterSerial,
                  startPressure: tank.startPressure,
                  endPressure: tank.endPressure,
                ),
            ],
            computerId: computerId,
            taken: {for (final row in taken) row.id},
            readingSerials: [for (final tank in tanks) tank.transmitterSerial],
          );
          final keptMatches = matchShared(
            unmatched.where((t) => !wasRemoved(t)),
            matches.values,
          );
          final sharedMatches = {
            ...keptMatches,
            ...matchShared(unmatched.where(wasRemoved), [
              ...matches.values,
              ...keptMatches.values,
            ]),
          };
          for (final MapEntry(key: index, value: row)
              in sharedMatches.entries) {
            tankIdsByIndex[index] = row.id;
            slotMatched.add(index);
          }
          // Its gas switches go to its own cylinders and those it shares
          // only: on a dive other computers recorded too, a stored cylinder
          // of the same mix can be one of theirs alone (#2582).
          final claimed = {
            for (final row in matches.values) row.id,
            for (final row in sharedMatches.values) row.id,
          };
          for (final tank in existingTanks) {
            if (!claimed.contains(tank.id)) continue;
            tankIdByGas.putIfAbsent((
              tank.o2Percent,
              tank.hePercent,
            ), () => tank.id);
          }
          final missing = [
            for (final tank in tanks)
              if (!tankIdsByIndex.containsKey(tank.index) && !wasRemoved(tank))
                tank,
          ];
          if (missing.isNotEmpty) {
            _log.info('Adding ${missing.length} new tanks to dive $diveId');
            // Shown after every stored row: the parsed index can already be
            // a stored row's order once the diver has reassigned cylinders,
            // and sourceTankIndex keeps the routing either way.
            final lastOrder = existingTanks
                .map((t) => t.tankOrder)
                .fold(-1, math.max);
            await insertTanks(missing, firstOrder: lastOrder + 1);
            slotMatched.addAll(missing.map((t) => t.index));
          }
        } else {
          // A row that names this computer's index takes that index (a
          // planned dive's fill records it, issue #2002): the plan's order
          // is the diver's, so the computer's cylinder 1 can sit at order 0
          // with its unused cylinder 0 appended after it. Such a row takes
          // nothing by its order, or the index at its order would reach the
          // wrong cylinder. Every other row keeps the order match.
          final indexedRows = <String>{};
          for (final tank in existingTanks) {
            final index = tank.sourceTankIndex;
            if (tank.computerId != computerId || index == null) continue;
            indexedRows.add(tank.id);
            if (index < 0 || tankIdsByIndex.containsKey(index)) continue;
            tankIdsByIndex[index] = tank.id;
            slotMatched.add(index);
          }
          for (final tank in existingTanks) {
            tankIdByGas.putIfAbsent((
              tank.o2Percent,
              tank.hePercent,
            ), () => tank.id);
            if (indexedRows.contains(tank.id) ||
                slotMatched.contains(tank.tankOrder)) {
              continue;
            }
            tankIdsByIndex[tank.tankOrder] = tank.id;
          }
        }
        // A replaced source gave up its tanks (clearSourceAndProfiles); the
        // fresh reading claims those it unambiguously owns (v251, #2716).
        await attributeTankSources(
          _db,
          _syncRepository,
          diveId,
          now: DateTime.now().millisecondsSinceEpoch,
        );
      }

      // What the sets on a new dive carry besides gear (issue #4525). After
      // the computer's own tanks are written, so the merge sees them: it
      // fills their gaps and adds no cylinder beside them.
      if (isNewDive) {
        await DiveSetBundleApplier().applyTagged(
          diveId: diveId,
          leadSetId: defaultSetId,
          alsoSetIds: computerSetIds,
          retagAbsorbed: true,
        );
      }

      // Insert per-tank pressure time-series data: one series insert per
      // tank, each marked pending and stamped with an hlc by the repository.
      if (tankIdsByIndex.isNotEmpty) {
        // Group pressure readings by tank index. A sample can carry a reading
        // per air-integrated transmitter (issue #1223), so this walks
        // tankPressures rather than the single pressure/tankIndex pair.
        final pressuresByTank = groupPressuresByTank([
          for (final point in points)
            (
              timeSeconds: point.timestamp,
              pressureBar: point.pressure,
              tankIndex: point.tankIndex,
              tankPressuresBar: point.tankPressures,
            ),
        ]);

        // Insert one series per tank; each series is marked pending and
        // stamped with an hlc by the repository.
        final insertEntries = pressuresByTank.entries
            .where((entry) => tankIdsByIndex.containsKey(entry.key))
            .toList();
        // One transaction for the pressure set: a multi-transmitter download
        // whose second tank cannot be written must not leave the first
        // committed and pending, publishing half a dive's pressures to peers
        // as if they were all of them.
        await _db.transaction(() async {
          for (final entry in insertEntries) {
            if (entry.value.isEmpty) continue;
            await _tankSeries.insertSeries(
              diveId: diveId,
              tankId: tankIdsByIndex[entry.key]!,
              computerId: computerId,
              sourceId: ownerSourceId,
              samples: [
                for (final point in entry.value)
                  TankPressureSample(
                    timestamp: point.timestamp,
                    pressure: point.pressure,
                  ),
              ],
            );
          }
        });
        for (final entry in insertEntries) {
          _log.info(
            'Imported ${entry.value.length} pressure points for tank ${entry.key}',
          );
        }

        // Backfill start/end pressure from profile data when the dive computer
        // didn't provide explicit tank pressure values but did provide
        // time-series readings (e.g. via AI transmitters). Only for the
        // tanks this import inserted: a stored tank's pressures are the
        // diver's to keep.
        if (tanks != null) {
          // Where the dive ended, read once for every tank's surfacing rule.
          final depths = [
            for (final p in points) (t: p.timestamp, depth: p.depth),
          ];
          for (final entry in insertEntries) {
            final tankIndex = entry.key;
            final pressurePoints = entry.value;
            if (pressurePoints.isEmpty) continue;
            if (!insertedTankIndices.contains(tankIndex)) continue;

            final tank = tanks.firstWhere((t) => t.index == tankIndex);
            if (tank.startPressure == null || tank.endPressure == null) {
              // Signal dropouts at either end of the series must not become
              // the recorded pressure (#2441), nor a valve closed on the
              // surface after the dive (#5000).
              final readings = [
                for (final p in pressurePoints)
                  (t: p.timestamp, bar: p.pressure),
              ];
              final endpoints = trimTankPressureAtSurfacing
                  ? seriesEndpointsAtSurfacing(readings, depths: depths)
                  : cleanSeriesEndpoints(readings);
              if (endpoints == null) continue;
              final tankId = tankIdsByIndex[tankIndex]!;
              await (_db.update(
                _db.diveTanks,
              )..where((t) => t.id.equals(tankId))).write(
                DiveTanksCompanion(
                  startPressure: tank.startPressure == null
                      ? Value(endpoints.start)
                      : const Value.absent(),
                  endPressure: tank.endPressure == null
                      ? Value(endpoints.end)
                      : const Value.absent(),
                  // The tank was inserted with no clock; without one, any
                  // peer's stamped copy is newer and could clear these
                  // pressures (#2644).
                  hlc: Value(await _syncRepository.issueRowClock()),
                ),
              );
              _log.info(
                'Derived tank $tankIndex pressures from profile: '
                'start=${endpoints.start.toStringAsFixed(1)} bar, '
                'end=${endpoints.end.toStringAsFixed(1)} bar',
              );
            }
          }
        }
      }

      // Batch insert gas switches. The gas-usage timeline is driven solely by
      // the gas_switches table. A switch is linked to the cylinder holding the
      // gas it switched to. A new dive's tanks were just created from this
      // same parse, so the switch's own cylinder index names its tank, even
      // where several cylinders share the mix (a sidemount pair, #2517). An
      // existing dive's stored tank order can differ from the parsed index
      // (replace-source re-downloads keep pre-existing, possibly user-edited,
      // tanks), so it goes by the row this reading was matched to by source
      // index, and by gas mix only where there is none (issue #5484).
      // Switches that match no cylinder are dropped rather than risk a
      // wrong-tank link.
      if (gasSwitches != null && gasSwitches.isNotEmpty) {
        final gasByIndex = {
          if (tanks != null)
            for (final t in tanks) t.index: (t.o2Percent, t.hePercent),
        };
        // An existing dive can already hold this switch unattributed, which
        // applies it to every computer: one the v258 backfill could not
        // place (a cylinder another computer's was merged into), which a
        // Replace Source leaves standing (#2582). Another computer's own
        // switch at the same moment does not count.
        final heldSwitches = isNewDive
            ? const <(String, int)>{}
            : {
                for (final s
                    in await (_db.select(_db.gasSwitches)..where(
                          (t) =>
                              t.diveId.equals(diveId) & t.computerId.isNull(),
                        ))
                        .get())
                  (s.tankId, s.timestamp),
              };
        var inserted = 0;
        await _db.batch((batch) {
          for (final sw in gasSwitches) {
            final gas = gasByIndex[sw.toTankIndex];
            // An existing dive links by the slot this reading was matched
            // to, else by mix.
            final bySlot = slotMatched.contains(sw.toTankIndex)
                ? tankIdsByIndex[sw.toTankIndex]
                : null;
            final tankId = isNewDive
                ? tankIdsByIndex[sw.toTankIndex]
                : bySlot ?? (gas != null ? tankIdByGas[gas] : null);
            if (tankId == null) continue;
            if (heldSwitches.contains((tankId, sw.timestamp))) continue;
            inserted++;
            batch.insert(
              _db.gasSwitches,
              GasSwitchesCompanion(
                id: Value(_uuid.v4()),
                diveId: Value(diveId),
                timestamp: Value(sw.timestamp),
                tankId: Value(tankId),
                depth: Value(sw.depth),
                computerId: Value(computerId),
                createdAt: Value(now),
              ),
            );
          }
        });
        _log.info('Imported $inserted gas switches for dive $diveId');
      }

      // Batch insert dive events
      if (events != null && events.isNotEmpty) {
        // Stamped, as every other event writer is: a peer judges an event
        // with no clock by its creation time against a scope tombstone's
        // delete time (#1926), and those two come from different devices'
        // wall clocks. One clock for the batch, issued after any scope this
        // import logged, so the fresh events are newer than it.
        final eventClock = await _syncRepository.issueRowClock();
        await _db.batch((batch) {
          for (final event in events) {
            final eventType = _mapEventTypeString(
              event.type,
              flags: event.flags,
            );
            if (eventType == null) continue;

            // Find depth at event time from profile points
            final depthAtEvent = eventDepthAtTime(
              points,
              event.timestamp,
              time: (p) => p.timestamp,
              depth: (p) => p.depth,
            );

            batch.insert(
              _db.diveProfileEvents,
              DiveProfileEventsCompanion(
                id: Value(_uuid.v4()),
                diveId: Value(diveId),
                computerId: Value(computerId),
                timestamp: Value(event.timestamp),
                eventType: Value(eventType),
                severity: Value(_eventSeverity(eventType)),
                source: const Value('imported'), // native DC events are imports
                depth: Value(depthAtEvent),
                value: Value(event.value?.toDouble()),
                createdAt: Value(now),
                hlc: Value(eventClock),
              ),
            );
          }
        });
        _log.info('Imported events for dive $diveId');
      }

      // The dive takes the water temperature its source rows measured when it
      // holds none, so the query field, the dive table and the agent read it
      // as the detail page does (issue #4333). Before the stamp below, so a
      // matched dive syncs the filled value. Raw SQL, which Drift's streams
      // do not see, and a new dive has no later write that would tell them.
      final waterTempFilled =
          await fillDiveWaterTempsFromSources(_db, diveIds: [diveId]) > 0;
      if (waterTempFilled) {
        _db.notifyUpdates({TableUpdate.onTable(_db.dives)});
      }

      if (!isNewDive) {
        final stored = await (_db.select(
          _db.dives,
        )..where((t) => t.id.equals(diveId))).getSingle();
        // The primary reading owns the snapshot, so its re-import writes what
        // it carries, none included: a snapshot the parser no longer emits
        // must not outlive it (issue #2556). A reading that just took the
        // role from another source, which stored the snapshot, replaces it
        // only with one of its own. A secondary reading never replaces one;
        // it only fills a dive that has none.
        final writesTissue = isPrimary
            ? !displacedPrimary || computerTissue != null
            : computerTissue != null && !await _hasStoredTissue(diveId);
        // The deco settings follow the same owner: the primary reading writes
        // what it reports, none included, and one that just took the role
        // from the source that stored them leaves them alone when it reports
        // none rather than blanking them. A secondary reading never replaces
        // them, as a re-parse of one never writes them; it only fills a dive
        // that has none. They go as one set either way: gradient factors
        // from one computer beside another's algorithm describe a
        // configuration no computer ran.
        final reportsDecoSettings =
            gfLow != null ||
            gfHigh != null ||
            decoAlgorithm != null ||
            decoConservatism != null;
        final writesDecoSettings = isPrimary
            ? !displacedPrimary || reportsDecoSettings
            : reportsDecoSettings &&
                  stored.gradientFactorLow == null &&
                  stored.gradientFactorHigh == null &&
                  stored.decoAlgorithm == null &&
                  stored.decoConservatism == null;
        Value<T?> reported<T>(T? value) =>
            writesDecoSettings ? Value(value) : const Value.absent();
        // A named target is a dive this download is the record of (the
        // planned-dive fill, #2002), so it takes the computer's O2 exposure
        // the way a new dive does. A dive matched by time keeps its own: the
        // download's values go to its source row only (#1798, #2555).
        // A replace-source re-import names its dive only so a moved dive is
        // still found, and is a matched dive's reading.
        final fillsTarget = targetDiveId != null && !addMissingTanks;
        Value<double> exposure(double? value) =>
            fillsTarget && value != null ? Value(value) : const Value.absent();
        // A reading that just took the primary role from a summary-only
        // source (a file import's row, or a download's row with no series)
        // writes the surface pressure it measured over whatever the dive
        // holds, a value typed or fetched since the import included, the way
        // the deco settings above follow the reading that reports them. Any
        // other reading only fills a dive that has none (issue #4208).
        final surfacePressureWrite = surfacePressure == null
            ? null
            : displacedPrimary
            ? Variable(surfacePressure)
            : coalesce([_db.dives.surfacePressure, Variable(surfacePressure)]);
        final diveUpdate = DivesCompanion(
          updatedAt: Value(now),
          gradientFactorLow: reported(gfLow),
          gradientFactorHigh: reported(gfHigh),
          decoAlgorithm: reported(decoAlgorithm),
          decoConservatism: reported(decoConservatism),
          computerTissueJson: writesTissue
              ? Value(computerTissue?.encode())
              : const Value.absent(),
          cnsStart: exposure(cnsStart),
          cnsEnd: exposure(cnsEnd),
          otu: exposure(otu),
        );
        // A deco setting the diver set by hand stays, as a re-parse keeps it
        // (issue #4909).
        final guarded = keepHandSetFields(diveUpdate, stored).companion;
        // The row is written and stamped only when a value on it changes
        // (issue #5529): a fresh stamp on a row left as it was makes this
        // copy beat an edit another device has not synced yet. The surface
        // pressure is an SQL expression, so its change is read from the row.
        final surfacePressureChanges =
            surfacePressure != null &&
            (displacedPrimary
                ? stored.surfacePressure != surfacePressure
                : stored.surfacePressure == null);
        final diveChanged =
            surfacePressureChanges ||
            changedColumns(
              guarded,
              stored,
              ignore: const {'updated_at'},
            ).isNotEmpty;
        if (diveChanged) {
          // One write: the companion's columns, plus the surface pressure as
          // an expression, since a fill reads the stored value in SQL.
          await (_db.update(
            _db.dives,
          )..where((t) => t.id.equals(diveId))).write(
            RawValuesInsertable({
              ...guarded.toColumns(false),
              _db.dives.surfacePressure.name: ?surfacePressureWrite,
            }),
          );
        }
        // The water temperature filled above is a change too, which the
        // stamp publishes.
        if (diveChanged || waterTempFilled) {
          await _syncRepository.markRecordPending(
            entityType: 'dives',
            recordId: diveId,
            localUpdatedAt: now,
          );
        }

        // The replaceSource path clears this dive's data source on the way in
        // and importProfile re-creates it above, so the linker can see this
        // computer again by here. The creation-seam trio does not run for an
        // existing dive, but the computer did log it. Idempotent through
        // insertOnConflictUpdate.
        await DiveComputerGearLinker().linkComputerGearForDive(diveId: diveId);
        // Apply every equipment set that lists this computer as a member
        // (issue #1020). Additive, independent of the defaulter above.
        final landed = await EquipmentSetForComputerLinker().linkComputerSets(
          diveId: diveId,
        );
        // Their weights and cylinders too, where the dive has none (issue
        // #4525). Only the sets that land with this reading: the sets the
        // dive already carried are its history, and re-applying one would
        // add lead the diver never logged to a dive made long ago.
        await DiveSetBundleApplier().apply(diveId: diveId, setIds: landed);
      }

      // Note: Computer stats (incrementDiveCount, updateLastDownload) are
      // updated by the higher-level import workflow in DiveImportService/
      // DownloadNotifier, which correctly counts only actually imported dives

      SyncEventBus.notifyLocalChange();
      _log.info('Imported ${points.length} profile points for dive $diveId');
      return diveId;
    } catch (e, stackTrace) {
      _log.error('Failed to import profile', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// Attribute a dive to a computer, with explicit intent.
  ///
  /// `Dive.computerId` is a read-only projection: the insert/update
  /// companions deliberately omit the column so saving a dive never rewrites
  /// attribution. Setting it therefore needs a deliberate write, which is
  /// what the download, consolidation, split, and reparse paths do; file
  /// import (#1288) joins them through here.
  ///
  /// Marks the dive pending so the restored link syncs, matching
  /// [_relinkOrphanedRows].
  Future<void> attributeDiveToComputer({
    required String diveId,
    required String computerId,
  }) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.customStatement(
        'UPDATE dives SET computer_id = ?, updated_at = ? WHERE id = ?',
        [computerId, now, diveId],
      );
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: diveId,
        localUpdatedAt: now,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to attribute dive $diveId to computer $computerId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Register the dive computer a file import names, reusing an existing row
  /// when one already stands for the same physical device (#1288).
  ///
  /// File imports only ever wrote the `dive_computer_model`/`_serial`
  /// display snapshots onto each dive, so a logbook built entirely from
  /// files showed a computer on every dive and still reported "No dive
  /// computers registered" in the filter, which reads `dive_computers`.
  ///
  /// The match key is weaker than the download path's, because a file offers
  /// less to go on:
  ///
  /// - With a serial, match on the serial alone (scoped to the diver), the
  ///   same strong key [findOrCreateComputer] uses. A file's model spelling
  ///   must not defeat it.
  /// - Without one, match a row that also has no serial and whose model, or
  ///   whose manufacturer + model, normalizes to the same string. Matching
  ///   the full name too is what lets a file's `'Shearwater Perdix'` find a
  ///   downloaded row stored as manufacturer `'Shearwater'`, model
  ///   `'Perdix'`.
  ///
  /// A serial-bearing row is deliberately never adopted by a serial-less
  /// import: two units of one model are common, and collapsing them would
  /// misattribute dives with no way to undo it.
  ///
  /// Returns null when the file names no model, which is the signal to leave
  /// the dive unattributed rather than register a placeholder device.
  Future<domain.DiveComputer?> findOrRegisterImportedComputer({
    required String model,
    String? manufacturer,
    String? serialNumber,
    String? firmwareVersion,
    String? diverId,
  }) async {
    try {
      final normalizedModel = normalizeComputerIdentityPart(model);
      if (normalizedModel.isEmpty) return null;

      // Most recently updated first, ties broken on id: matchImportedComputer
      // takes the first candidate that matches, so an unstable order would let
      // two devices attribute the same dives to different rows. Mirrors the
      // backfill's `ORDER BY updated_at DESC, id`.
      final query = _db.select(_db.diveComputers)
        ..orderBy([
          (t) => OrderingTerm.desc(t.updatedAt),
          (t) => OrderingTerm.asc(t.id),
        ]);
      final normalizedDiverId = diverId?.trim();
      if (normalizedDiverId != null && normalizedDiverId.isNotEmpty) {
        query.where((t) => t.diverId.equals(normalizedDiverId));
      }

      // Matched in Dart, like findByHardwareIdentity: a stored serial or
      // model may itself carry whitespace from an older import, so trimming
      // only the input would miss that row. The rule itself lives in
      // [matchImportedComputer] because the data repair has to apply
      // exactly the same one.
      final rows = await query.get();
      final match = matchImportedComputer(
        model: model,
        manufacturer: manufacturer,
        serialNumber: serialNumber,
        diverId: diverId,
        candidates: rows.map(
          (row) => ImportedComputerCandidate(
            id: row.id,
            diverId: row.diverId,
            manufacturer: row.manufacturer,
            model: row.model,
            serialNumber: row.serialNumber,
          ),
        ),
      );
      if (match != null) {
        return await _toComputer(rows.firstWhere((r) => r.id == match.id));
      }

      // Deterministic, so the import and the data repair agree and a
      // synced fleet converges on one row per device.
      final id = importedDiveComputerId(
        model: model,
        serialNumber: serialNumber,
        diverId: diverId,
      );

      // The identity match above reads the row's CURRENT text while the id is
      // derived from the FILE's text, so renaming a registered computer makes
      // them disagree: the match misses and the id still collides. Adopt the
      // row holding it rather than letting the insert throw and abort the
      // import.
      final byDerivedId = await (_db.select(
        _db.diveComputers,
      )..where((t) => t.id.equals(id))).getSingleOrNull();
      if (byDerivedId != null) return await _toComputer(byDerivedId);

      final trimmedModel = model.trim();
      final trimmedManufacturer = manufacturer?.trim();
      final now = DateTime.now();
      return await createComputer(
        domain.DiveComputer(
          id: id,
          diverId: diverId,
          name: trimmedManufacturer != null && trimmedManufacturer.isNotEmpty
              ? '$trimmedManufacturer $trimmedModel'
              : trimmedModel,
          manufacturer: trimmedManufacturer?.isNotEmpty ?? false
              ? trimmedManufacturer
              : null,
          model: trimmedModel,
          serialNumber: serialNumber?.trim().isNotEmpty ?? false
              ? serialNumber!.trim()
              : null,
          firmwareVersion: firmwareVersion?.trim().isNotEmpty ?? false
              ? firmwareVersion!.trim()
              : null,
          createdAt: now,
          updatedAt: now,
        ),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to register imported dive computer',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Find or create a dive computer by serial number and model
  Future<domain.DiveComputer> findOrCreateComputer({
    required String serialNumber,
    String? diverId,
    String? manufacturer,
    String? model,
    String? connectionType,
  }) async {
    try {
      // Try to find existing computer for this diver
      final query = _db.select(_db.diveComputers)
        ..where((t) => t.serialNumber.equals(serialNumber));

      if (diverId != null) {
        query.where((t) => t.diverId.equals(diverId));
      }

      final existing = await query.getSingleOrNull();
      if (existing != null) {
        return await _toComputer(existing);
      }

      // Create new computer
      final now = DateTime.now();
      final name = model != null
          ? (manufacturer != null ? '$manufacturer $model' : model)
          : 'Dive Computer';

      final computer = domain.DiveComputer(
        id: _uuid.v4(),
        diverId: diverId,
        name: name,
        manufacturer: manufacturer,
        model: model,
        serialNumber: serialNumber,
        connectionType: connectionType,
        createdAt: now,
        updatedAt: now,
      );

      return await createComputer(computer);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to find or create computer',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Profile Event Operations
  // ============================================================================

  /// Get all events for a dive
  Future<List<DiveProfileEvent>> getEventsForDive(String diveId) async {
    try {
      final query = _db.select(_db.diveProfileEvents)
        ..where((t) => t.diveId.equals(diveId))
        ..orderBy([(t) => OrderingTerm.asc(t.timestamp)]);

      return await query.get();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get events for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// [getEventsForDive] for many dives at once, keyed by dive id; a dive
  /// without events is absent.
  ///
  /// One statement per [kSeriesIdChunkSize] ids instead of one per dive, so
  /// the full UDDF export costs the same for any logbook size (issue #1867).
  /// Each dive keeps the per-dive read's timestamp order.
  Future<Map<String, List<DiveProfileEvent>>> getEventsForDives(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return {};
    try {
      final byDive = <String, List<DiveProfileEvent>>{};
      for (final chunk in seriesIdChunks(diveIds)) {
        final rows =
            await (_db.select(_db.diveProfileEvents)
                  ..where((t) => t.diveId.isIn(chunk))
                  ..orderBy([(t) => OrderingTerm.asc(t.timestamp)]))
                .get();
        for (final row in rows) {
          byDive.putIfAbsent(row.diveId, () => []).add(row);
        }
      }
      return byDive;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get events for ${diveIds.length} dives',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Add an event to a dive profile
  Future<void> addProfileEvent({
    required String diveId,
    required int timestamp,
    required String eventType,
    String severity = 'info',
    String? description,
    double? depth,
    double? value,
    String? tankId,
  }) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final eventId = _uuid.v4();
      await _db
          .into(_db.diveProfileEvents)
          .insert(
            DiveProfileEventsCompanion(
              id: Value(eventId),
              diveId: Value(diveId),
              timestamp: Value(timestamp),
              eventType: Value(eventType),
              severity: Value(severity),
              source: const Value('user'), // manual UI-added event
              description: Value(description),
              depth: Value(depth),
              value: Value(value),
              tankId: Value(tankId),
              createdAt: Value(now),
            ),
          );
      await _syncRepository.markRecordPending(
        entityType: 'diveProfileEvents',
        recordId: eventId,
        localUpdatedAt: now,
      );
      await (_db.update(_db.dives)..where((t) => t.id.equals(diveId))).write(
        DivesCompanion(updatedAt: Value(now)),
      );
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: diveId,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to add profile event',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Delete all events for a dive
  Future<void> clearEventsForDive(String diveId) async {
    try {
      final deleted = await (_db.delete(
        _db.diveProfileEvents,
      )..where((t) => t.diveId.equals(diveId))).go();
      // One tombstone for the dive's events, not one per event (#1926).
      if (deleted > 0) {
        await _syncRepository.logScopedDeletion(
          EventScopeTombstone(diveId: diveId),
        );
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(_db.dives)..where((t) => t.id.equals(diveId))).write(
        DivesCompanion(updatedAt: Value(now)),
      );
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: diveId,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to clear events for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // ============================================================================
  // Mapping Helpers
  // ============================================================================

  /// [row] as a domain computer whose `diveCount` is counted from the dives
  /// it recorded (see [diveComputerDiveCounts]).
  Future<domain.DiveComputer> _toComputer(db.DiveComputer row) async =>
      (await _toComputers([row])).single;

  /// [rows] in order, each with its counted `diveCount`, in one query.
  Future<List<domain.DiveComputer>> _toComputers(
    List<db.DiveComputer> rows,
  ) async {
    final counts = await diveComputerDiveCounts(_db, [
      for (final r in rows) r.id,
    ]);
    return [
      for (final r in rows) _mapRowToComputer(r, diveCount: counts[r.id] ?? 0),
    ];
  }

  domain.DiveComputer _mapRowToComputer(
    db.DiveComputer row, {
    required int diveCount,
  }) {
    return domain.DiveComputer(
      id: row.id,
      diverId: row.diverId,
      name: row.name,
      manufacturer: row.manufacturer,
      model: row.model,
      serialNumber: row.serialNumber,
      firmwareVersion: row.firmwareVersion,
      connectionType: row.connectionType,
      bluetoothAddress: row.bluetoothAddress,
      lastDiveFingerprint: row.lastDiveFingerprint,
      lastDownload: row.lastDownloadTimestamp != null
          ? DateTime.fromMillisecondsSinceEpoch(row.lastDownloadTimestamp!)
          : null,
      diveCount: diveCount,
      isFavorite: row.isFavorite,
      autoDownloadDisabled: row.autoDownloadDisabled,
      sidemountStandIn: row.sidemountStandIn,
      standInRealSlot: row.standInRealSlot,
      standInLeftSlot: row.standInLeftSlot,
      isBackup: row.isBackup,
      notes: row.notes,
      equipmentId: row.equipmentId,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
    );
  }

  /// Maps a parsed profile point to the codec's sample type. Per-sample
  /// pressure is not carried here; it lives in the tank series.
  static codec.ProfileSample _sampleFromPointData(ProfilePointData p) =>
      codec.ProfileSample(
        timestamp: p.timestamp,
        depth: p.depth,
        temperature: p.temperature,
        heartRate: p.heartRate,
        heading: p.heading,
        setpoint: p.setpoint,
        ppO2: p.ppO2,
        cns: p.cns,
        ndl: p.ndl,
        ceiling: p.ceiling,
        ascentRate: p.ascentRate,
        rbt: p.rbt,
        decoType: p.decoType,
        tts: p.tts,
        o2Sensor1: p.o2Sensor1,
        o2Sensor2: p.o2Sensor2,
        o2Sensor3: p.o2Sensor3,
        o2Sensor4: p.o2Sensor4,
        o2Sensor5: p.o2Sensor5,
        o2Sensor6: p.o2Sensor6,
        o2SensorMv1: p.o2SensorMv1,
        o2SensorMv2: p.o2SensorMv2,
        o2SensorMv3: p.o2SensorMv3,
        o2SensorMv4: p.o2SensorMv4,
        o2SensorMv5: p.o2SensorMv5,
        o2SensorMv6: p.o2SensorMv6,
        gf99: p.gf99,
        n2Load: p.n2Load,
        aveloBuoyancy: p.aveloBuoyancy,
        aveloGasRemaining: p.aveloGasRemaining,
        computerRmv: p.computerRmv,
        trim: p.trim,
      );

  /// Map libdivecomputer event type strings to ProfileEventType enum names.
  ///
  /// Only maps to values that exist in [ProfileEventType]. Returns null for
  /// unknown event types that should be skipped.
  String? _mapEventTypeString(String type, {int? flags}) {
    switch (type) {
      case 'safetystop':
      case 'safetystop_voluntary':
      case 'safetystop_mandatory':
        return 'safetyStopStart';
      case 'deco':
      case 'deepstop':
        // libdivecomputer reports the two ends of a stop as one event type
        // with SAMPLE_FLAGS_BEGIN (1) or SAMPLE_FLAGS_END (2); an event with
        // neither is a bare marker and reads as the start.
        return flags == kLibdcSampleFlagsEnd ? 'decoStopEnd' : 'decoStopStart';
      case 'violation':
        return 'decoViolation';
      case 'gaschange':
      case 'gaschange2':
        return 'gasSwitch';
      case 'bookmark':
        return 'bookmark';
      case 'ascent':
        return 'ascentRateWarning';
      case 'ceiling':
      case 'ceiling_safetystop':
        // Ceiling violation = ascending above deco ceiling
        return 'decoViolation';
      case 'PO2':
        return 'ppO2High';
      case 'rbt':
      case 'airtime':
        // Remaining bottom time (Uwatec) and air time (Suunto) alarms both
        // mean the gas supply is running short at the current rate.
        return 'lowGas';
      // The Suunto Cloud parser (suunto_cloud_event_map) names these
      // ProfileEventType values directly -- no libdivecomputer equivalent.
      case 'cnsWarning':
      case 'cnsCritical':
      case 'missedStop':
      case 'ppO2Low':
      case 'lowNoDecoTime':
      case 'decompressionDive':
        return type;
      default:
        return null;
    }
  }

  /// Determine severity for a mapped event type.
  ///
  /// Uses the default severity from [ProfileEventType] where possible.
  String _eventSeverity(String eventType) {
    switch (eventType) {
      case 'decoViolation':
      case 'ppO2High':
      case 'ppO2Low':
      case 'cnsCritical':
      case 'missedStop':
        return 'alert';
      case 'ascentRateWarning':
      case 'lowGas':
      case 'cnsWarning':
      case 'lowNoDecoTime':
        return 'warning';
      case 'safetyStopStart':
      case 'decoStopStart':
      case 'gasSwitch':
      case 'bookmark':
      default:
        return 'info';
    }
  }

  /// Time-weighted mean depth of [points], or null without any.
  double? _meanDepthOf(List<ProfilePointData> points) =>
      timeWeightedMean(points, time: (p) => p.timestamp, value: (p) => p.depth);
}

/// Data class for importing profile points
class ProfilePointData {
  final int timestamp;
  final double depth;
  final double? pressure;
  final double? temperature;
  final int? heartRate;

  /// Compass heading in degrees (0-359); null when not reported.
  final double? heading;

  /// Tank index for pressure (0-based), used for multi-tank pressure tracking
  final int? tankIndex;

  /// Every tank's pressure in bar at this sample, indexed by tank index, with
  /// null where that tank reported nothing. A dive computer reports one
  /// pressure per air-integrated transmitter, so a single sample can carry
  /// several; [pressure]/[tankIndex] hold only the last of them (issue #1223).
  /// Null for sources that report at most one pressure per sample.
  final List<double?>? tankPressures;

  /// CCR setpoint in bar
  final double? setpoint;

  /// Partial pressure O2 in bar
  final double? ppO2;

  /// CNS percentage 0-100
  final double? cns;

  /// No-deco limit in seconds
  final int? ndl;

  /// Deco ceiling in meters
  final double? ceiling;

  /// Ascent rate in m/min
  final double? ascentRate;

  /// Remaining bottom time in seconds
  final int? rbt;

  /// Deco type: 0=NDL, 1=safety, 2=deco, 3=deep
  final int? decoType;

  /// NDL seconds or deco stop time remaining
  final int? decoTime;

  /// Deco stop depth in meters
  final double? decoDepth;

  /// Time to surface in seconds
  final int? tts;

  /// Individual CCR O2 cell ppO2 readings in bar (sensor 1..6)
  final double? o2Sensor1;
  final double? o2Sensor2;
  final double? o2Sensor3;
  final double? o2Sensor4;
  final double? o2Sensor5;
  final double? o2Sensor6;

  /// Raw O2 cell output in millivolts (sensor 1..6), reported even when the
  /// matching ppO2 is absent for want of a trusted calibration (issue #810)
  final int? o2SensorMv1;
  final int? o2SensorMv2;
  final int? o2SensorMv3;
  final int? o2SensorMv4;
  final int? o2SensorMv5;
  final int? o2SensorMv6;

  /// Computer-reported GF99, whole percent. libdivecomputer never reports
  /// it; file importers may.
  final int? gf99;

  /// Computer-reported aggregate N2 tissue loading, whole percent.
  final int? n2Load;

  /// Shearwater Avelo mode (issue #4664): buoyancy in kilograms (negative is
  /// heavy), Hydrotank gas remaining in percent, the computer's RMV in L/min.
  final double? aveloBuoyancy;
  final int? aveloGasRemaining;
  final double? computerRmv;

  /// The computer's own pitch in degrees, positive head up (issue #5098).
  final double? trim;

  const ProfilePointData({
    required this.timestamp,
    required this.depth,
    this.pressure,
    this.temperature,
    this.heartRate,
    this.heading,
    this.tankIndex,
    this.tankPressures,
    this.setpoint,
    this.ppO2,
    this.cns,
    this.ndl,
    this.ceiling,
    this.ascentRate,
    this.rbt,
    this.decoType,
    this.decoTime,
    this.decoDepth,
    this.tts,
    this.o2Sensor1,
    this.o2Sensor2,
    this.o2Sensor3,
    this.o2Sensor4,
    this.o2Sensor5,
    this.o2Sensor6,
    this.o2SensorMv1,
    this.o2SensorMv2,
    this.o2SensorMv3,
    this.o2SensorMv4,
    this.o2SensorMv5,
    this.o2SensorMv6,
    this.gf99,
    this.n2Load,
    this.aveloBuoyancy,
    this.aveloGasRemaining,
    this.computerRmv,
    this.trim,
  });
}

/// Data class for importing dive events from dive computers
class EventData {
  /// Time offset from dive start in seconds
  final int timestamp;

  /// Event type string from libdivecomputer
  final String type;

  /// Event flags (if available)
  final int? flags;

  /// Event value (if available)
  final int? value;

  const EventData({
    required this.timestamp,
    required this.type,
    this.flags,
    this.value,
  });
}

/// Data class for importing tank information
class TankData {
  final int index;
  final double o2Percent;
  final double hePercent;
  final double? startPressure;
  final double? endPressure;
  final double? volumeLiters;

  /// Rated working pressure in bar, when known (from the default tank preset;
  /// computers do not report it).
  final double? workingPressure;

  /// Cylinder material (a `TankMaterial` name), when known.
  final String? material;

  /// The tank preset the physical attributes came from, when they did.
  final String? presetName;

  /// Inferred cylinder role (a [TankRole] name), or null for the default.
  final String? role;

  /// Where [role] came from (a [TankRoleSource] name), or null when it is
  /// the computer's own data, the app's heuristic or the registry's choice.
  final String? roleSource;

  /// Serial of the air-integration transmitter the computer read this tank
  /// from, or null when it reported none.
  final String? transmitterSerial;

  /// Gear cylinder the transmitter registry linked this tank to, if any.
  final String? equipmentId;

  /// Display name from the transmitter registry's label, if any.
  final String? tankName;

  /// False when [o2Percent]/[hePercent] are the resolver's default rather
  /// than a mix the computer recorded (see `DownloadedTank.mixRecorded`).
  final bool mixRecorded;

  /// An open-circuit gas no transmitter read and the diver never breathed
  /// (see `DownloadedTank.unusedOcGas`, issue #3668).
  final bool unusedOcGas;

  const TankData({
    required this.index,
    required this.o2Percent,
    this.hePercent = 0.0,
    this.startPressure,
    this.endPressure,
    this.volumeLiters,
    this.workingPressure,
    this.material,
    this.presetName,
    this.role,
    this.roleSource,
    this.transmitterSerial,
    this.equipmentId,
    this.tankName,
    this.mixRecorded = true,
    this.unusedOcGas = false,
  });

  TankData copyWith({
    int? index,
    double? o2Percent,
    double? hePercent,
    double? startPressure,
    double? endPressure,
    double? volumeLiters,
    double? workingPressure,
    String? material,
    String? presetName,
    String? role,
    String? roleSource,
    bool clearRoleSource = false,
    String? transmitterSerial,
    String? equipmentId,
    String? tankName,
    bool? mixRecorded,
    bool? unusedOcGas,
  }) => TankData(
    index: index ?? this.index,
    o2Percent: o2Percent ?? this.o2Percent,
    hePercent: hePercent ?? this.hePercent,
    startPressure: startPressure ?? this.startPressure,
    endPressure: endPressure ?? this.endPressure,
    volumeLiters: volumeLiters ?? this.volumeLiters,
    workingPressure: workingPressure ?? this.workingPressure,
    material: material ?? this.material,
    presetName: presetName ?? this.presetName,
    role: role ?? this.role,
    roleSource: clearRoleSource ? null : (roleSource ?? this.roleSource),
    transmitterSerial: transmitterSerial ?? this.transmitterSerial,
    equipmentId: equipmentId ?? this.equipmentId,
    tankName: tankName ?? this.tankName,
    mixRecorded: mixRecorded ?? this.mixRecorded,
    unusedOcGas: unusedOcGas ?? this.unusedOcGas,
  );
}

/// Data class for importing a gas switch (a change to the cylinder at [toTankIndex]).
class GasSwitchData {
  /// Time offset from dive start in seconds
  final int timestamp;

  /// Depth at the switch in meters
  final double depth;

  /// Index of the cylinder switched to (matches [TankData.index])
  final int toTankIndex;

  const GasSwitchData({
    required this.timestamp,
    required this.depth,
    required this.toTankIndex,
  });
}

/// Result of duplicate dive matching with scoring.
class DiveMatchResult {
  /// ID of the matching dive
  final String diveId;

  /// Match score from 0.0 to 1.0
  final double score;

  /// Time difference in milliseconds
  final int timeDifferenceMs;

  /// Duration difference in seconds (if compared)
  final int? durationDifferenceSeconds;

  /// Depth difference in meters (if compared)
  final double? depthDifferenceMeters;

  const DiveMatchResult({
    required this.diveId,
    required this.score,
    required this.timeDifferenceMs,
    this.durationDifferenceSeconds,
    this.depthDifferenceMeters,
  });

  /// Whether this is a high-confidence match (score >= 0.8)
  bool get isHighConfidence => score >= 0.8;
}
