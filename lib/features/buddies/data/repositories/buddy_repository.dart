import 'package:collection/collection.dart';
import 'package:drift/drift.dart';
import 'package:meta/meta.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_stats_scope.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/text/fuzzy_match.dart' show foldForSearch;
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart'
    as domain;
import 'package:submersion/features/buddies/domain/entities/buddy_with_dive_count.dart';
import 'package:submersion/features/buddies/domain/entities/legacy_buddy_conversion.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_card_columns.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_country_columns.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_affiliation_merge.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_conversion_repository.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_merge_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as dive_domain;
import 'package:submersion/features/dive_roles/data/repositories/dive_role_link_repository.dart';
import 'package:submersion/features/dive_roles/data/repositories/dive_role_repository.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/domain/services/dive_role_set.dart';
import 'package:submersion/features/certification_agencies/data/repositories/custom_certification_repository.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certifications/data/repositories/certification_repository.dart';
import 'package:submersion/features/certifications/domain/certification_primary.dart';
import 'package:submersion/features/certifications/domain/certification_title.dart';
import 'package:submersion/features/documents/data/repositories/document_repository.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_location_buddy_links.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_seller_links.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_seller.dart';
import 'package:submersion/features/media/data/repositories/media_people_repository.dart';

// Re-export merge types so callers can import from buddy_repository.dart
export 'package:submersion/features/buddies/data/repositories/buddy_merge_repository.dart'
    show
        BuddyMergeResult,
        BuddyMergeSnapshot,
        DiveBuddySnapshot,
        CertificationInstructorSnapshot;
// Re-exported so existing importers of BuddyWithDiveCount keep compiling
// after the class moved to the domain layer.
export 'package:submersion/features/buddies/domain/entities/buddy_with_dive_count.dart';

class BuddyRepository {
  AppDatabase get _db => DatabaseService.instance.database;

  /// {buddyId: number of the given dives that include the buddy}. A buddy can
  /// hold several dive_buddies rows on one dive (only the row id is unique),
  /// so this counts distinct dives (issue #3895).
  Future<Map<String, int>> buddyCountsForDives(List<String> diveIds) async {
    if (diveIds.isEmpty) return {};
    final j = _db.diveBuddies;
    final countExpr = j.diveId.count(distinct: true);
    final rows =
        await (_db.selectOnly(j)
              ..addColumns([j.buddyId, countExpr])
              ..where(j.diveId.isIn(diveIds))
              ..groupBy([j.buddyId]))
            .get();
    return {for (final r in rows) r.read(j.buddyId)!: r.read(countExpr)!};
  }

  /// {buddyId: the role set every one of [diveIds] that links the buddy
  /// agrees on}. Buddies whose sets disagree are omitted, so a caller
  /// filling in missing links can reuse a unanimous set without flattening a
  /// deliberate mix (issue #1221).
  Future<Map<String, List<String>>> unanimousBuddyRolesForDives(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return {};
    final sets = await _roleLinks.buddyRoleIdsForDives(diveIds);
    final seen = <String, List<String>>{};
    final mixed = <String>{};
    for (final perDive in sets.values) {
      for (final entry in perDive.entries) {
        final held = seen[entry.key];
        if (held == null) {
          seen[entry.key] = entry.value;
        } else if (!const ListEquality<String>().equals(held, entry.value)) {
          mixed.add(entry.key);
        }
      }
    }
    return {
      for (final e in seen.entries)
        if (!mixed.contains(e.key)) e.key: e.value,
    };
  }

  final SyncRepository _syncRepository = SyncRepository();
  final DiveRoleLinkRepository _roleLinks = DiveRoleLinkRepository();
  final CertificationRepository _certRepo = CertificationRepository();
  final CustomCertificationRepository _customCertRepo =
      CustomCertificationRepository();
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(BuddyRepository);

  /// Emits whenever the `buddies` table changes so list providers can
  /// refresh after a sync or any other write.
  Stream<void> watchBuddiesChanges() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.buddies));

  /// Emits whenever a buddy as the hydrated reads return it may change: its
  /// `buddies` row, a `certifications` row its primary certification is
  /// derived from, or a custom agency or level that ranks and titles it (see
  /// [_withPrimaryCerts]). A buddy's save writes its certifications after
  /// the buddy row, so a reader that follows only [watchBuddiesChanges]
  /// reloads too early and keeps the old level (issue #4496). Readers that
  /// use only the buddy rows stay on [watchBuddiesChanges].
  Stream<void> watchHydratedBuddiesChanges() => _db.tableUpdates(
    TableUpdateQuery.allOf([
      TableUpdateQuery.onTable(_db.buddies),
      ..._primaryCertificationTables,
    ]),
  );

  /// [watchHydratedBuddiesChanges] without the `buddies` table, for a reader
  /// that already follows `buddies` through another stream (a debounced one,
  /// which an undebounced `buddies` tick here would defeat).
  Stream<void> watchPrimaryCertificationChanges() =>
      _db.tableUpdates(TableUpdateQuery.allOf(_primaryCertificationTables));

  /// The tables [_withPrimaryCerts] derives a buddy's primary cert from.
  List<TableUpdateQuery> get _primaryCertificationTables => [
    TableUpdateQuery.onTable(_db.certifications),
    TableUpdateQuery.onTable(_db.customCertificationAgencies),
    TableUpdateQuery.onTable(_db.customCertificationLevels),
  ];

  /// Get all buddies ordered by name
  Future<List<domain.Buddy>> getAllBuddies({String? diverId}) async {
    try {
      final query = _db.select(_db.buddies)
        ..orderBy([(t) => OrderingTerm.asc(t.name.collate(Collate.noCase))]);

      if (diverId != null) {
        query.where((t) => t.diverId.equals(diverId));
      }

      final rows = await query.get();
      return await _withPrimaryCerts(
        sortedByText(rows, (r) => r.name).map(_mapRowToBuddy).toList(),
      );
    } catch (e, stackTrace) {
      _log.error('Failed to get all buddies', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// Get buddy by ID
  Future<domain.Buddy?> getBuddyById(String id) async {
    try {
      final query = _db.select(_db.buddies)..where((t) => t.id.equals(id));

      final row = await query.getSingleOrNull();
      if (row == null) return null;
      return (await _withPrimaryCerts([_mapRowToBuddy(row)])).first;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get buddy by id: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Search buddies by name, name suffix, email, phone or country
  Future<List<domain.Buddy>> searchBuddies(
    String query, {
    String? diverId,
  }) async {
    final searchTerm = '%${foldForSearch(query)}%';
    final diverFilter = diverId != null ? 'AND diver_id = ?' : '';
    final variables = [
      Variable.withString(searchTerm),
      Variable.withString(searchTerm),
      Variable.withString(searchTerm),
      Variable.withString(searchTerm),
      Variable.withString(searchTerm),
      if (diverId != null) Variable.withString(diverId),
    ];

    final results = await _db.customSelect('''
      SELECT * FROM buddies
      WHERE (search_fold(name) LIKE ?
         OR search_fold(name_suffix) LIKE ?
         OR search_fold(email) LIKE ?
         OR phone LIKE ?
         OR search_fold(country) LIKE ?)
      $diverFilter
      ORDER BY name COLLATE NOCASE ASC
    ''', variables: variables).get();

    final buddies = sortedByText(results, (r) => r.data['name'] as String).map((
      row,
    ) {
      return _mapRowToBuddy(_db.buddies.map(row.data));
    }).toList();
    return _withPrimaryCerts(buddies);
  }

  /// The distinct countries written on buddies (issue #4457), for the
  /// Country field's suggestions; [diverId] narrows them to that diver's
  /// people. Reads only the one column, not whole buddies.
  Future<List<String>> getUsedCountries({String? diverId}) async {
    try {
      final rows = await _db
          .customSelect(
            'SELECT DISTINCT country FROM buddies '
            "WHERE country IS NOT NULL AND TRIM(country) != ''"
            '${diverId == null ? '' : ' AND diver_id = ?'}',
            variables: [if (diverId != null) Variable.withString(diverId)],
          )
          .get();
      return [for (final row in rows) row.read<String>('country')];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to read buddy countries',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Create a new buddy
  Future<domain.Buddy> createBuddy(domain.Buddy buddy) async {
    try {
      _log.info('Creating buddy: ${buddy.name}');
      final id = buddy.id.isEmpty ? _uuid.v4() : buddy.id;
      final now = DateTime.now();

      final country = BuddyCountryColumns.of(
        country: buddy.country,
        code: buddy.countryCode,
      );
      final suffix = domain.Buddy.normalizeNameSuffix(buddy.nameSuffix);
      await _db
          .into(_db.buddies)
          .insert(
            BuddyCardColumns.of(buddy).copyWith(
              id: Value(id),
              country: country.country,
              countryCode: country.countryCode,
              diverId: Value(buddy.diverId),
              linkedDiverId: Value(buddy.linkedDiverId),
              name: Value(buddy.name),
              nameSuffix: Value(suffix),
              email: Value(buddy.email),
              phone: Value(buddy.phone),
              photoPath: Value(buddy.photoPath),
              photo: Value(buddy.photo),
              notes: Value(buddy.notes),
              isFavorite: Value(buddy.isFavorite),
              excludedFromRankings: Value(buddy.excludedFromRankings),
              createdAt: Value(now.millisecondsSinceEpoch),
              updatedAt: Value(now.millisecondsSinceEpoch),
            ),
          );

      await _syncRepository.markRecordPending(
        entityType: 'buddies',
        recordId: id,
        localUpdatedAt: now.millisecondsSinceEpoch,
      );
      SyncEventBus.notifyLocalChange();

      _log.info('Created buddy with id: $id');
      return buddy.copyWith(
        id: id,
        nameSuffix: suffix,
        clearNameSuffix: suffix == null,
        country: country.country.value,
        countryCode: country.countryCode.value,
        clearCountry: country.country.value == null,
        createdAt: now,
        updatedAt: now,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to create buddy: ${buddy.name}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Find an existing buddy by exact name (case-insensitive) or create a new one
  /// Used during import to convert legacy plaintext buddy names to proper entities
  ///
  /// With [diverId], only that diver's people and unowned ones match, the
  /// diver's own first, and a new person is created for that diver. People
  /// are diver-scoped, so an import into one profile must not link another
  /// profile's namesake (#1806).
  Future<domain.Buddy> findOrCreateByName(
    String name, {
    String? notes,
    String? diverId,
  }) async {
    return (await resolveByName(name, notes: notes, diverId: diverId)).buddy;
  }

  /// [findOrCreateByName], also saying whether the person is new, so an
  /// import can report what it added rather than what it linked (#3871).
  Future<({domain.Buddy buddy, bool created})> resolveByName(
    String name, {
    String? notes,
    String? diverId,
  }) async {
    try {
      final trimmedName = name.trim();
      if (trimmedName.isEmpty) {
        throw ArgumentError('Buddy name cannot be empty');
      }

      // Search for exact match (case-insensitive)
      final scope = diverId == null
          ? ''
          : 'AND (diver_id = ? OR diver_id IS NULL) ORDER BY diver_id IS NULL';
      final results = await _db
          .customSelect(
            '''
        SELECT * FROM buddies
        WHERE unicode_lower(name) = unicode_lower(?) $scope
        LIMIT 1
      ''',
            variables: [
              Variable.withString(trimmedName),
              if (diverId != null) Variable.withString(diverId),
            ],
          )
          .get();

      if (results.isNotEmpty) {
        final row = results.first;
        _log.info('Found existing buddy: $trimmedName');
        final found = _mapRowToBuddy(_db.buddies.map(row.data));
        final hydrated = (await _withPrimaryCerts([found])).first;
        return (buddy: hydrated, created: false);
      }

      // Create new buddy
      _log.info('Creating new buddy from import: $trimmedName');
      final newBuddy = domain.Buddy(
        id: _uuid.v4(),
        diverId: diverId,
        name: trimmedName,
        notes: notes ?? 'Imported from dive log',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      return (buddy: await createBuddy(newBuddy), created: true);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to find or create buddy: $name',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Update an existing buddy
  Future<void> updateBuddy(domain.Buddy buddy) async {
    try {
      _log.info('Updating buddy: ${buddy.id}');
      final now = DateTime.now().millisecondsSinceEpoch;
      final stored = await (_db.select(
        _db.buddies,
      )..where((t) => t.id.equals(buddy.id))).getSingleOrNull();
      final country = BuddyCountryColumns.of(
        country: buddy.country,
        code: buddy.countryCode,
        before: stored == null
            ? null
            : (country: stored.country, code: stored.countryCode),
      );

      await (_db.update(
        _db.buddies,
      )..where((t) => t.id.equals(buddy.id))).write(
        BuddyCardColumns.of(buddy).copyWith(
          country: country.country,
          countryCode: country.countryCode,
          diverId: Value(buddy.diverId),
          linkedDiverId: Value(buddy.linkedDiverId),
          name: Value(buddy.name),
          nameSuffix: Value(domain.Buddy.normalizeNameSuffix(buddy.nameSuffix)),
          email: Value(buddy.email),
          phone: Value(buddy.phone),
          photoPath: Value(buddy.photoPath),
          photo: Value(buddy.photo),
          notes: Value(buddy.notes),
          isFavorite: Value(buddy.isFavorite),
          excludedFromRankings: Value(buddy.excludedFromRankings),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'buddies',
        recordId: buddy.id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
      _log.info('Updated buddy: ${buddy.id}');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update buddy: ${buddy.id}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Writes only the columns present on [partial], so a null clears a column
  /// and a column left out keeps its value, which [updateBuddy] cannot do
  /// from an entity. An all-absent companion is not a touch: no stamp, no
  /// pending mark.
  Future<void> updateFields(String id, BuddiesCompanion partial) async {
    if (partial.toColumns(false).isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await (_db.update(_db.buddies)..where((t) => t.id.equals(id))).write(
      BuddyCountryColumns.withDerivedCode(
        partial,
      ).copyWith(updatedAt: Value(now)),
    );
    await _syncRepository.markRecordPending(
      entityType: 'buddies',
      recordId: id,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();
  }

  /// Delete a buddy
  Future<void> deleteBuddy(String id) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.deletedRecord,
    body: () => _deleteBuddyInner(id),
  );

  Future<void> _deleteBuddyInner(String id) async {
    try {
      _log.info('Deleting buddy: $id');
      // Atomic (issue #553 review): tombstone the buddy's certs, delete the
      // buddy, and tombstone the buddy in one transaction. FK cascade deletes
      // the cert rows but writes no deletion_log entry, so they must be
      // tombstoned explicitly or they resurrect on the next sync.
      await _db.transaction(() async {
        // Delete + tombstone cert rows inline (no per-cert notifyLocalChange):
        // deleteCertification() emits an event per cert, which would fire
        // observers mid-transaction. We tombstone here (the FK cascade writes
        // no deletion_log) and emit a single notify after commit instead.
        final certs = await _certRepo.getCertificationMetadataByBuddy(id);
        // The buddy's documents and their certifications' documents go
        // with them, tombstoned (issue #2613).
        final documents = DocumentRepository();
        await documents.deleteForOwners(DocumentOwnerKind.certification, [
          for (final cert in certs) cert.id,
        ]);
        await documents.deleteForOwner(DocumentOwnerKind.buddy, id);
        for (final cert in certs) {
          await (_db.delete(
            _db.certifications,
          )..where((t) => t.id.equals(cert.id))).go();
          await _syncRepository.logDeletion(
            entityType: 'certifications',
            recordId: cert.id,
          );
        }
        // Their people tags too, tombstoned (issue #1745): the cascade
        // would remove them without a word to other devices.
        await MediaPeopleRepository().deleteForBuddies([id]);
        // Their gear places stay, without the link (issue #3790).
        await clearEquipmentLocationBuddyLinks(_db, _syncRepository, [
          id,
        ], now: DateTime.now().millisecondsSinceEpoch);
        // Gear they sold or bought keeps their name (issues #5140, #6254).
        for (final role in GearContactRole.values) {
          await clearEquipmentSellerBuddyLinks(
            _db,
            _syncRepository,
            [id],
            now: DateTime.now().millisecondsSinceEpoch,
            role: role,
          );
        }
        // Their group memberships and tag links (issue #5814), tombstoned:
        // the cascade would remove them without a word to other devices.
        await tombstoneBuddyAffiliations(_db, _syncRepository, [id]);
        // Dive buddies will be automatically deleted due to CASCADE
        await (_db.delete(_db.buddies)..where((t) => t.id.equals(id))).go();
        await _syncRepository.logDeletion(entityType: 'buddies', recordId: id);
      });
      SyncEventBus.notifyLocalChange();
      _log.info('Deleted buddy: $id');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete buddy: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get buddies for a specific dive
  // stats-scope-exempt: reads the dive's diver only to scope role lookup
  Future<List<domain.BuddyWithRole>> getBuddiesForDive(String diveId) async {
    final results = await _db
        .customSelect(
          '''
      SELECT b.*, db.role, d.diver_id AS dive_diver_id
      FROM buddies b
      INNER JOIN dive_buddies db ON b.id = db.buddy_id
      LEFT JOIN dives d ON d.id = db.dive_id
      WHERE db.dive_id = ?
      ORDER BY b.name COLLATE NOCASE ASC
    ''',
          variables: [Variable.withString(diveId)],
        )
        .get();

    // Resolve role ids against dive_roles, scoped to the dive's diver (see
    // resolveDiveRole).
    final roleRows = await _db.select(_db.diveRoles).get();
    final rolesById = {for (final r in roleRows) r.id: mapDiveRoleRow(r)};
    final roleSets =
        (await _roleLinks.buddyRoleIdsForDives([diveId]))[diveId] ?? const {};

    // A buddy linked to the dive twice is still one person on it (#3895).
    final seen = <String>{};
    final people = results
        .where((row) => seen.add(row.data['id'] as String))
        .toList();
    final list = sortedByText(people, (r) => r.data['name'] as String).map((
      row,
    ) {
      final buddy = _mapRowToBuddy(_db.buddies.map(row.data));
      final roleIds =
          roleSets[buddy.id] ??
          DiveRoleSet.resolveBuddy(
            scalar: row.data['role'] as String?,
            junction: const [],
          );
      return domain.BuddyWithRole(
        buddy: buddy,
        roles: [
          for (final id in roleIds)
            resolveDiveRole(
              rolesById,
              id,
              diveDiverId: row.data['dive_diver_id'] as String?,
            ),
        ],
      );
    }).toList();
    final filled = await _withPrimaryCerts(list.map((w) => w.buddy).toList());
    final byId = {for (final b in filled) b.id: b};
    return [
      for (final w in list)
        domain.BuddyWithRole(buddy: byId[w.buddy.id]!, roles: w.roles),
    ];
  }

  /// Lean batch load of buddies for many dives at once, for list/table views.
  ///
  /// Returns a map keyed by dive id (dives with no buddies are simply absent).
  /// Unlike [getBuddiesForDive] this skips the primary-certification hydration
  /// ([_withPrimaryCerts]) because list/table views only render names and
  /// roles, keeping it to four queries total (the junction join, dive_roles
  /// and the two role-set reads) regardless of how many dives are passed.
  /// Uses the same `isIn(diveIds)` batching as the other related-data loads in
  /// [DiveRepository.getAllDives]. A person on several dives is one record,
  /// so their photo bytes are held once however long the result is kept.
  Future<Map<String, List<domain.BuddyWithRole>>> getBuddiesForDives(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return {};

    final joinRows =
        await (_db.select(_db.buddies).join([
                innerJoin(
                  _db.diveBuddies,
                  _db.diveBuddies.buddyId.equalsExp(_db.buddies.id),
                ),
                leftOuterJoin(
                  _db.dives,
                  _db.dives.id.equalsExp(_db.diveBuddies.diveId),
                  useColumns: false,
                ),
              ])
              ..addColumns([_db.dives.diverId])
              ..where(_db.diveBuddies.diveId.isIn(diveIds))
              ..orderBy([
                OrderingTerm.asc(_db.buddies.name.collate(Collate.noCase)),
              ]))
            .get();

    // Resolve role ids against dive_roles once, scoped to each dive's diver
    // (see resolveDiveRole).
    final roleRows = await _db.select(_db.diveRoles).get();
    final rolesById = {for (final r in roleRows) r.id: mapDiveRoleRow(r)};
    final roleSets = await _roleLinks.buddyRoleIdsForDives(diveIds);

    final byDive = <String, List<domain.BuddyWithRole>>{};
    final people = <String, domain.Buddy>{};
    final seen = <(String, String)>{};
    for (final jr in sortedByText(
      joinRows,
      (jr) => jr.readTable(_db.buddies).name,
    )) {
      final b = jr.readTable(_db.buddies);
      final link = jr.readTable(_db.diveBuddies);
      // A buddy linked to a dive twice is still one person on it (#3895).
      if (!seen.add((link.diveId, link.buddyId))) continue;
      final buddy = people.putIfAbsent(b.id, () => _mapRowToBuddy(b));
      final roleIds =
          roleSets[link.diveId]?[link.buddyId] ??
          DiveRoleSet.resolveBuddy(scalar: link.role, junction: const []);
      final roles = [
        for (final id in roleIds)
          resolveDiveRole(
            rolesById,
            id,
            diveDiverId: jr.read(_db.dives.diverId),
          ),
      ];
      byDive
          .putIfAbsent(link.diveId, () => [])
          .add(domain.BuddyWithRole(buddy: buddy, roles: roles));
    }
    return byDive;
  }

  /// [getBuddiesForDives] for a selection of any size, with an entry for
  /// every dive: one with no buddies maps to an empty list rather than being
  /// absent. The ids are bound in runs of [chunkSize], since a selection has
  /// no upper bound and each id is one SQL variable. A person stays one record
  /// across the runs, as within [getBuddiesForDives].
  Future<Map<String, List<domain.BuddyWithRole>>> getBuddiesForDivesInChunks(
    List<String> diveIds, {
    @visibleForTesting int chunkSize = kSeriesIdChunkSize,
  }) async {
    final ids = diveIds.toSet().toList();
    final byDive = <String, List<domain.BuddyWithRole>>{
      for (final id in ids) id: const [],
    };
    final people = <String, domain.Buddy>{};
    for (final chunk in seriesIdChunks(ids, size: chunkSize)) {
      final loaded = await getBuddiesForDives(chunk);
      for (final entry in loaded.entries) {
        byDive[entry.key] = [
          for (final row in entry.value)
            domain.BuddyWithRole(
              buddy: people.putIfAbsent(row.buddy.id, () => row.buddy),
              roles: row.roles,
            ),
        ];
      }
    }
    return byDive;
  }

  /// [dives] with [dive_domain.Dive.buddies] loaded from the `dive_buddies`
  /// junction, through [getBuddiesForDivesInChunks].
  ///
  /// For dives read through `getDiveById` or `getDivesByIds`, which leave the
  /// junction unloaded (`getAllDives` and `getDivesByIdsWithoutSamples` hydrate
  /// it), when the caller shows or exports the people on them (#3039).
  Future<List<dive_domain.Dive>> withBuddies(
    List<dive_domain.Dive> dives, {
    @visibleForTesting int chunkSize = kSeriesIdChunkSize,
  }) async {
    final byDive = await getBuddiesForDivesInChunks(
      dives.map((d) => d.id).toList(),
      chunkSize: chunkSize,
    );
    return [for (final dive in dives) dive.copyWith(buddies: byDive[dive.id]!)];
  }

  /// [getBuddiesForDives] plus each person's derived primary certification,
  /// for readers that show or export it (the dives only UDDF export writes
  /// it into every `<buddy>` declaration).
  ///
  /// One extra query over the lean load, however many dives and people:
  /// each distinct person is hydrated once through [_withPrimaryCerts], and
  /// a person on several dives gets the same hydrated record on each.
  Future<Map<String, List<domain.BuddyWithRole>>>
  getBuddiesForDivesWithCertifications(List<String> diveIds) async {
    final byDive = await getBuddiesForDives(diveIds);
    final people = <String, domain.Buddy>{
      for (final rows in byDive.values)
        for (final row in rows) row.buddy.id: row.buddy,
    };
    final hydrated = {
      for (final b in await _withPrimaryCerts(people.values.toList())) b.id: b,
    };
    return {
      for (final entry in byDive.entries)
        entry.key: [
          for (final row in entry.value)
            domain.BuddyWithRole(
              buddy: hydrated[row.buddy.id]!,
              roles: row.roles,
            ),
        ],
    };
  }

  /// Makes [buddies] the dive's buddies. Each person's roles are written to
  /// `dive_buddy_roles` (issue #1221); a buddy who left the dive loses their
  /// role rows. Only what changed is written (see [_writeDiveBuddies]).
  Future<void> setBuddiesForDive(
    String diveId,
    List<domain.BuddyWithRole> buddies,
  ) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (await _writeDiveBuddies(diveId, buddies, now)) {
      await _bumpDive(diveId, now);
    }
    SyncEventBus.notifyLocalChange();
  }

  /// Makes [buddies] the buddies of [diveId], writing only what changed
  /// (issue #4477): a buddy who stays keeps their link row; a dropped buddy's
  /// links are deleted; an added buddy gets a link under a fresh id. Rewriting
  /// every link left a revert restoring old rows beside their replacements.
  /// A buddy linked twice (#3895) is left with one link, as the full rewrite
  /// left them, and a buddy listed twice in [buddies] takes their first entry.
  /// A kept link's primary role is brought in line by [_writeRoleSets].
  ///
  /// Returns whether any link or role row changed, so the caller bumps the
  /// dive.
  Future<bool> _writeDiveBuddies(
    String diveId,
    List<domain.BuddyWithRole> buddies,
    int now,
  ) async {
    final existing = await (_db.select(
      _db.diveBuddies,
    )..where((t) => t.diveId.equals(diveId))).get();
    final wanted = <String, domain.BuddyWithRole>{};
    for (final bwr in buddies) {
      wanted.putIfAbsent(bwr.buddy.id, () => bwr);
    }

    final kept = <String>{};
    var changed = false;
    for (final row in existing) {
      if (wanted.containsKey(row.buddyId) && kept.add(row.buddyId)) continue;
      await (_db.delete(
        _db.diveBuddies,
      )..where((t) => t.id.equals(row.id))).go();
      await _syncRepository.logDeletion(
        entityType: 'diveBuddies',
        recordId: row.id,
      );
      changed = true;
    }

    final added = [
      for (final bwr in wanted.values)
        if (!kept.contains(bwr.buddy.id)) bwr,
    ];
    await _insertLinks(diveId, added, now);
    final rolesChanged = await _writeRoleSets(
      diveId,
      existing,
      wanted.values.toList(),
      now,
    );
    return changed || added.isNotEmpty || rolesChanged;
  }

  /// One fresh `dive_buddies` row per entry of [buddies], carrying the
  /// entry's primary role.
  Future<void> _insertLinks(
    String diveId,
    List<domain.BuddyWithRole> buddies,
    int now,
  ) async {
    for (final bwr in buddies) {
      final id = _uuid.v4();
      await _db
          .into(_db.diveBuddies)
          .insert(
            DiveBuddiesCompanion(
              id: Value(id),
              diveId: Value(diveId),
              buddyId: Value(bwr.buddy.id),
              role: Value(DiveRoleSet.normalizeBuddy(bwr.roleIds).first),
              createdAt: Value(now),
            ),
          );
      await _syncRepository.markRecordPending(
        entityType: 'diveBuddies',
        recordId: id,
        localUpdatedAt: now,
      );
    }
  }

  /// Once a dive's links are in place: drops the role rows of everyone in
  /// [previous] who is not in [buddies], and writes each entry's set, which
  /// also sets a kept link's primary role. Returns whether any row was
  /// written.
  Future<bool> _writeRoleSets(
    String diveId,
    List<DiveBuddy> previous,
    List<domain.BuddyWithRole> buddies,
    int now,
  ) async {
    final kept = {for (final b in buddies) b.buddy.id};
    var changed = await _roleLinks.deleteBuddyRoles(diveId, {
      for (final row in previous)
        if (!kept.contains(row.buddyId)) row.buddyId,
    });
    for (final bwr in buddies) {
      final wrote = await _roleLinks.writeBuddyRoles(
        diveId,
        bwr.buddy.id,
        bwr.roleIds,
        now: now,
      );
      changed = changed || wrote;
    }
    return changed;
  }

  /// Add a buddy to a dive in one role. [roleId] is a dive_roles id (see
  /// [DiveRole]); [addBuddyToDiveWithRoles] takes several.
  Future<void> addBuddyToDive(String diveId, String buddyId, String roleId) =>
      addBuddyToDiveWithRoles(diveId, buddyId, [roleId]);

  /// Add a buddy to a dive holding [roleIds] (issue #1221), or replace the
  /// roles of a buddy already on it. An empty list means Buddy.
  Future<void> addBuddyToDiveWithRoles(
    String diveId,
    String buddyId,
    List<String> roleIds,
  ) async {
    final now = DateTime.now().millisecondsSinceEpoch;

    // A list, because a buddy can hold several links to a dive (#3895).
    final existing = await (_db.select(
      _db.diveBuddies,
    )..where((t) => t.diveId.equals(diveId) & t.buddyId.equals(buddyId))).get();

    if (existing.isEmpty) {
      final id = _uuid.v4();
      await _db
          .into(_db.diveBuddies)
          .insert(
            DiveBuddiesCompanion(
              id: Value(id),
              diveId: Value(diveId),
              buddyId: Value(buddyId),
              role: Value(DiveRoleSet.normalizeBuddy(roleIds).first),
              createdAt: Value(now),
            ),
          );
      await _syncRepository.markRecordPending(
        entityType: 'diveBuddies',
        recordId: id,
        localUpdatedAt: now,
      );
    }
    // Sets the link's primary role too, marking it pending when it changes.
    await _roleLinks.writeBuddyRoles(diveId, buddyId, roleIds, now: now);
    await (_db.update(_db.dives)..where((t) => t.id.equals(diveId))).write(
      DivesCompanion(updatedAt: Value(now)),
    );
    await _syncRepository.markRecordPending(
      entityType: 'dives',
      recordId: diveId,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();
  }

  /// Remove a buddy from a dive, with their role rows.
  Future<void> removeBuddyFromDive(String diveId, String buddyId) async {
    await _roleLinks.deleteBuddyRoles(diveId, [buddyId]);
    final existing = await (_db.select(
      _db.diveBuddies,
    )..where((t) => t.diveId.equals(diveId) & t.buddyId.equals(buddyId))).get();
    await (_db.delete(
      _db.diveBuddies,
    )..where((t) => t.diveId.equals(diveId) & t.buddyId.equals(buddyId))).go();
    for (final row in existing) {
      await _syncRepository.logDeletion(
        entityType: 'diveBuddies',
        recordId: row.id,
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
  }

  Future<void> _bumpDive(String diveId, int now) async {
    await (_db.update(_db.dives)..where((t) => t.id.equals(diveId))).write(
      DivesCompanion(updatedAt: Value(now)),
    );
    await _syncRepository.markRecordPending(
      entityType: 'dives',
      recordId: diveId,
      localUpdatedAt: now,
    );
  }

  /// Add each buddy (with roles) to every dive. Upserts the roles if already
  /// linked, unless [overwriteRole] is false: a membership-only add must
  /// leave the roles each existing link already carries untouched (#893).
  /// No notify/transaction: BulkDiveEditService owns those.
  Future<void> bulkAddBuddies(
    List<String> diveIds,
    List<domain.BuddyWithRole> buddies, {
    bool overwriteRole = true,
  }) async {
    if (diveIds.isEmpty || buddies.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final diveId in diveIds) {
      for (final bwr in buddies) {
        final existing =
            await (_db.select(_db.diveBuddies)..where(
                  (t) =>
                      t.diveId.equals(diveId) & t.buddyId.equals(bwr.buddy.id),
                ))
                .get();
        if (existing.isNotEmpty && !overwriteRole) continue;
        if (existing.isEmpty) await _insertLinks(diveId, [bwr], now);
        await _roleLinks.writeBuddyRoles(
          diveId,
          bwr.buddy.id,
          bwr.roleIds,
          now: now,
        );
      }
      await _bumpDive(diveId, now);
    }
  }

  /// Rewrite the roles on the links each dive ALREADY has for [buddies],
  /// inserting nothing. The role-only counterpart to [bulkAddBuddies]: a dive
  /// the buddy is missing from stays missing, so changing someone's roles
  /// across a mixed selection cannot quietly add them to the rest (#1220).
  ///
  /// No notify/transaction; the caller wraps this like every other bulk op.
  Future<void> bulkUpdateBuddyRoles(
    List<String> diveIds,
    List<domain.BuddyWithRole> buddies,
  ) async {
    if (diveIds.isEmpty || buddies.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final touched = <String>{};
    for (final bwr in buddies) {
      final existing =
          await (_db.select(_db.diveBuddies)..where(
                (t) => t.diveId.isIn(diveIds) & t.buddyId.equals(bwr.buddy.id),
              ))
              .get();
      for (final row in existing) {
        // Marks the link pending, on its own clock, when its primary role
        // changes (#2644).
        await _roleLinks.writeBuddyRoles(
          row.diveId,
          bwr.buddy.id,
          bwr.roleIds,
          now: now,
        );
        touched.add(row.diveId);
      }
    }
    for (final diveId in touched) {
      await _bumpDive(diveId, now);
    }
  }

  /// Remove each buddy id from every dive, with their role rows. No
  /// notify/transaction.
  Future<void> bulkRemoveBuddies(
    List<String> diveIds,
    List<String> buddyIds,
  ) async {
    if (diveIds.isEmpty || buddyIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await _roleLinks.deleteBuddyRolesOnDives(diveIds, buddyIds);
    final existing = await (_db.select(
      _db.diveBuddies,
    )..where((t) => t.diveId.isIn(diveIds) & t.buddyId.isIn(buddyIds))).get();
    await (_db.delete(
      _db.diveBuddies,
    )..where((t) => t.diveId.isIn(diveIds) & t.buddyId.isIn(buddyIds))).go();
    for (final row in existing) {
      await _syncRepository.logDeletion(
        entityType: 'diveBuddies',
        recordId: row.id,
      );
    }
    for (final diveId in diveIds) {
      await _bumpDive(diveId, now);
    }
  }

  /// Replace each dive's buddy set with exactly [buddies], roles included,
  /// writing only what changed (see [_writeDiveBuddies]). No
  /// notify/transaction.
  Future<void> bulkReplaceBuddies(
    List<String> diveIds,
    List<domain.BuddyWithRole> buddies,
  ) async {
    if (diveIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final diveId in diveIds) {
      if (await _writeDiveBuddies(diveId, buddies, now)) {
        await _bumpDive(diveId, now);
      }
    }
  }

  /// Get all buddies with their dive counts in a single efficient query.
  ///
  /// [query] optionally filters by name/email/phone (case-insensitive), for
  /// the "Add buddy" picker's search box, which needs dive counts too so it
  /// can sort search results the same way as the unfiltered list.
  ///
  /// [ids] narrows every read to those buddies (Global Search's few rows,
  /// issue #4247), so a handful costs no more than a handful.
  Future<List<BuddyWithDiveCount>> getAllBuddiesWithDiveCount({
    String? diverId,
    String? query,
    List<String>? ids,
  }) async {
    if (ids != null && ids.isEmpty) return const [];
    try {
      final idList = ids == null
          ? null
          : '(${List.filled(ids.length, '?').join(', ')})';
      final conditions = <String>[
        if (diverId != null) 'b.diver_id = ?',
        if (idList != null) 'b.id IN $idList',
        if (query != null && query.isNotEmpty)
          '(search_fold(b.name) LIKE ? OR search_fold(b.name_suffix) LIKE ? '
              'OR search_fold(b.email) LIKE ? '
              'OR b.phone LIKE ? OR search_fold(b.country) LIKE ?)',
      ];
      final where = conditions.isEmpty
          ? ''
          : 'WHERE ${conditions.join(' AND ')}';
      final searchTerm = query != null && query.isNotEmpty
          ? '%${foldForSearch(query)}%'
          : null;
      final idVariables = [...?ids?.map(Variable.withString)];
      final variables = [
        // The dive-count subquery's narrowing comes first in the statement.
        ...idVariables,
        if (diverId != null) Variable.withString(diverId),
        ...idVariables,
        if (searchTerm != null) ...[
          Variable.withString(searchTerm),
          Variable.withString(searchTerm),
          Variable.withString(searchTerm),
          Variable.withString(searchTerm),
          Variable.withString(searchTerm),
        ],
      ];

      final results = await _db.customSelect('''
        SELECT b.*, COALESCE(dc.dive_count, 0) AS dive_count, dc.last_dive
        FROM buddies b
        LEFT JOIN (
          SELECT db.buddy_id,
                 COUNT(DISTINCT db.dive_id) AS dive_count,
                 MAX(d.dive_date_time) AS last_dive
          FROM dive_buddies db
          INNER JOIN dives d ON d.id = db.dive_id
                            ${DiveStatsScope.and(alias: 'd')}
          ${idList == null ? '' : 'WHERE db.buddy_id IN $idList'}
          GROUP BY db.buddy_id
        ) dc ON b.id = dc.buddy_id
        $where
        ORDER BY b.name COLLATE NOCASE ASC
      ''', variables: variables).get();

      // How often each buddy held each role, every role of every dive
      // counted (several per dive since #1221). The per-buddy winner is
      // picked in Dart by usualRoleFor.
      final roleCountsByBuddy = <String, Map<String, int>>{};
      for (final perDive in (await _roleLinks.allBuddyRoleIds(
        buddyIds: ids,
      )).values) {
        for (final entry in perDive.entries) {
          final counts = roleCountsByBuddy.putIfAbsent(entry.key, () => {});
          for (final roleId in entry.value) {
            counts.update(roleId, (n) => n + 1, ifAbsent: () => 1);
          }
        }
      }

      final list = sortedByText(results, (r) => r.data['name'] as String).map((
        row,
      ) {
        final buddy = _mapRowToBuddy(_db.buddies.map(row.data));
        final lastDive = row.data['last_dive'] as int?;
        return BuddyWithDiveCount(
          buddy: buddy,
          diveCount: row.data['dive_count'] as int,
          lastDiveAt: lastDive == null
              ? null
              : wallClockUtcFromMillis(lastDive),
          usualRoleId: usualRoleFor(roleCountsByBuddy[buddy.id] ?? const {}),
        );
      }).toList();
      final filled = await _withPrimaryCerts(list.map((w) => w.buddy).toList());
      final byId = {for (final b in filled) b.id: b};
      return [
        for (final w in list)
          BuddyWithDiveCount(
            buddy: byId[w.buddy.id]!,
            diveCount: w.diveCount,
            lastDiveAt: w.lastDiveAt,
            usualRoleId: w.usualRoleId,
          ),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get buddies with dive counts',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Set favorite status for a buddy
  Future<void> setFavorite(String buddyId, bool isFavorite) async {
    try {
      _log.info('Setting favorite=$isFavorite for buddy: $buddyId');
      final now = DateTime.now().millisecondsSinceEpoch;
      final updated =
          await (_db.update(
            _db.buddies,
          )..where((t) => t.id.equals(buddyId))).write(
            BuddiesCompanion(
              isFavorite: Value(isFavorite),
              updatedAt: Value(now),
            ),
          );
      // A stale or deleted buddyId updates nothing; marking it pending would
      // leave a sync record pointing at a row that does not exist.
      if (updated == 0) {
        _log.info('No buddy matched id, skipping favorite update: $buddyId');
        return;
      }
      await _syncRepository.markRecordPending(
        entityType: 'buddies',
        recordId: buddyId,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
      _log.info('Set favorite=$isFavorite for buddy: $buddyId');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set favorite for buddy: $buddyId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Sets the favourite of every buddy in [buddyIds], as one bulk edit
  /// (issue #6081). A buddy that already has it, or is gone, is not written
  /// or marked pending.
  Future<void> setFavorites(List<String> buddyIds, bool isFavorite) =>
      ChangeLogScope.bulk(
        DatabaseService.instance.databaseOrNull,
        label: ChangeLogLabels.bulkEdit,
        body: () => _setFavoritesInner(buddyIds, isFavorite),
      );

  Future<void> _setFavoritesInner(
    List<String> buddyIds,
    bool isFavorite,
  ) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final changed = await _db.transaction(() async {
        final changed = <String>[];
        for (final chunk in seriesIdChunks(buddyIds)) {
          final rows =
              await (_db.update(_db.buddies)..where(
                    (t) =>
                        t.id.isIn(chunk) &
                        t.isFavorite.equals(isFavorite).not(),
                  ))
                  .writeReturning(
                    BuddiesCompanion(
                      isFavorite: Value(isFavorite),
                      updatedAt: Value(now),
                    ),
                  );
          changed.addAll(rows.map((row) => row.id));
        }
        await _syncRepository.markRecordsPending(
          entityType: 'buddies',
          recordIds: changed,
          localUpdatedAt: now,
        );
        return changed;
      });
      if (changed.isNotEmpty) SyncEventBus.notifyLocalChange();
      _log.info('Set favorite=$isFavorite for ${changed.length} buddies');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set favorite for ${buddyIds.length} buddies',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get dive count for a buddy, as shown on the buddy card and detail
  /// header. Honours [DiveStatsScope], so a dive the diver excluded from
  /// statistics does not inflate "N dives with this buddy".
  Future<int> getDiveCountForBuddy(String buddyId) async {
    final result = await _db
        .customSelect(
          '''
      SELECT COUNT(DISTINCT db.dive_id) as count
      FROM dive_buddies db
      INNER JOIN dives d ON d.id = db.dive_id
      WHERE db.buddy_id = ?${DiveStatsScope.and(alias: 'd')}
    ''',
          variables: [Variable.withString(buddyId)],
        )
        .getSingle();

    return result.data['count'] as int? ?? 0;
  }

  /// Get dives shared with a buddy, newest dive first.
  ///
  /// Ordered by the dive's own timestamp rather than by when the
  /// `dive_buddies` link row was written, so callers that truncate the result
  /// (the detail page previews the first five) get the newest dives and not an
  /// arbitrary slice of the import order. The sort key mirrors
  /// `DiveRepository.getAllDives` so the preview agrees with the dive list,
  /// with a final tiebreak on id so dives that tie on both keys keep a stable
  /// order instead of an arbitrary one: the caller truncates this list, so an
  /// unstable tail would change *which* dives the preview shows, not merely
  /// their order.
  /// The join also drops links whose dive row no longer exists, and DISTINCT
  /// lists a dive once when the buddy holds several links to it (#3895).
  // stats-scope-exempt: drives the buddy's displayed dive list, like the logbook
  Future<List<String>> getDiveIdsForBuddy(String buddyId) async {
    final results = await _db
        .customSelect(
          '''
      SELECT DISTINCT db.dive_id
      FROM dive_buddies db
      INNER JOIN dives d ON d.id = db.dive_id
      WHERE db.buddy_id = ?
      ORDER BY COALESCE(d.entry_time, d.dive_date_time) DESC,
               d.dive_number DESC,
               d.id
    ''',
          variables: [Variable.withString(buddyId)],
        )
        .get();

    return results.map((row) => row.data['dive_id'] as String).toList();
  }

  /// Get buddy statistics
  Future<BuddyStats> getBuddyStats(String buddyId) async {
    // Get dive count
    final diveCount = await getDiveCountForBuddy(buddyId);

    // Get first and last dive dates
    final datesResult = await _db
        .customSelect(
          '''
      SELECT
        MIN(d.dive_date_time) as first_dive,
        MAX(d.dive_date_time) as last_dive
      FROM dives d
      INNER JOIN dive_buddies db ON d.id = db.dive_id
      WHERE db.buddy_id = ?${DiveStatsScope.and(alias: 'd')}
    ''',
          variables: [Variable.withString(buddyId)],
        )
        .getSingleOrNull();

    DateTime? firstDive;
    DateTime? lastDive;

    if (datesResult != null) {
      final firstDiveTs = datesResult.data['first_dive'] as int?;
      final lastDiveTs = datesResult.data['last_dive'] as int?;
      if (firstDiveTs != null) {
        firstDive = wallClockUtcFromMillis(firstDiveTs);
      }
      if (lastDiveTs != null) {
        lastDive = wallClockUtcFromMillis(lastDiveTs);
      }
    }

    // Get favorite site (most dived together)
    final favoriteSiteResult = await _db
        .customSelect(
          '''
      SELECT ds.name, COUNT(DISTINCT d.id) as count
      FROM dives d
      INNER JOIN dive_buddies db ON d.id = db.dive_id
      INNER JOIN dive_sites ds ON d.site_id = ds.id
      WHERE db.buddy_id = ?${DiveStatsScope.and(alias: 'd')}
      GROUP BY d.site_id
      ORDER BY count DESC
      LIMIT 1
    ''',
          variables: [Variable.withString(buddyId)],
        )
        .getSingleOrNull();

    String? favoriteSite;
    if (favoriteSiteResult != null) {
      favoriteSite = favoriteSiteResult.data['name'] as String?;
    }

    return BuddyStats(
      totalDives: diveCount,
      firstDive: firstDive,
      lastDive: lastDive,
      favoriteSite: favoriteSite,
    );
  }

  /// Merge multiple buddies into the first buddy in [buddyIds].
  ///
  /// Delegates to [BuddyMergeRepository]. The first ID is treated as the
  /// survivor. DiveBuddies entries are re-linked with role conflict resolution.
  Future<BuddyMergeResult?> mergeBuddies({
    required domain.Buddy mergedBuddy,
    required List<String> buddyIds,
  }) => BuddyMergeRepository().mergeBuddies(
    mergedBuddy: mergedBuddy,
    buddyIds: buddyIds,
  );

  /// Reverse a merge operation. Delegates to [BuddyMergeRepository].
  Future<void> undoMerge(BuddyMergeSnapshot snapshot) =>
      BuddyMergeRepository().undoMerge(snapshot);

  /// Bulk delete multiple buddies. Delegates to [BuddyMergeRepository].
  Future<void> bulkDeleteBuddies(List<String> ids) =>
      BuddyMergeRepository().bulkDeleteBuddies(ids);

  /// Legacy buddy text conversion (#1831). Delegates to
  /// [BuddyConversionRepository].
  Future<List<MatchCandidate>> legacyConversionCandidates(String diverId) =>
      BuddyConversionRepository().candidateBuddies(diverId);

  Future<List<UnlinkedTextDive>> unlinkedLegacyTextDives(String diverId) =>
      BuddyConversionRepository().unlinkedTextDives(diverId);

  Future<ConversionReceipt> applyLegacyConversion(
    List<ConversionPlan> plans, {
    required String diverId,
    required String newBuddyNote,
  }) => BuddyConversionRepository().apply(
    plans,
    diverId: diverId,
    newBuddyNote: newBuddyNote,
  );

  Future<({List<({String buddyId, String roleId})> links, Set<String> toClaim})>
  resolveLegacyForSitting(
    ConversionPlan plan, {
    required String diverId,
    required String newBuddyNote,
  }) => BuddyConversionRepository().resolveForSitting(
    plan,
    diverId: diverId,
    newBuddyNote: newBuddyNote,
  );

  /// Claims each of [ids] for [diverId] where still unowned (a dive's
  /// sitting saved, issue #4527).
  Future<void> claimUnownedBuddies(
    Iterable<String> ids, {
    required String diverId,
  }) => BuddyConversionRepository().claimUnowned(ids, diverId: diverId);

  Future<void> undoLegacyConversion(ConversionReceipt receipt) =>
      BuddyConversionRepository().undo(receipt);

  /// Fill each buddy's derived primary certification (highest by ladder) from
  /// the certifications table. Single batched query (no N+1); buddies with no
  /// certs get null level/agency. Issue #553.
  Future<List<domain.Buddy>> _withPrimaryCerts(
    List<domain.Buddy> buddies,
  ) async {
    if (buddies.isEmpty) return buddies;
    final certsByBuddy = await _certRepo.getCertificationsForBuddies(
      buddies.map((b) => b.id).toList(),
    );
    // Every custom row, not just the viewer's: rank and title must not
    // depend on which profile is looking (issue #690).
    final catalog = CertificationCatalog(
      agencies: await _customCertRepo.getAllAgencies(),
      levels: await _customCertRepo.getAllLevels(),
    );
    return buddies.map((b) {
      // copyWith (not a field-by-field rebuild): the incoming buddy already has
      // null cert fields (the inline columns were dropped in v110), so copyWith
      // just sets the derived primary -- and stays correct if Buddy gains new
      // fields later, which a full constructor call would silently drop.
      final primary = primaryCertification(
        certsByBuddy[b.id] ?? const [],
        catalog: catalog,
      );
      return b.copyWith(
        certificationLevel: primary?.level,
        certificationAgency: primary?.agency,
        certificationTitle: primary == null
            ? null
            : certificationTitle(primary, catalog: catalog),
      );
    }).toList();
  }

  domain.Buddy _mapRowToBuddy(Buddy row) {
    return domain.Buddy(
      id: row.id,
      diverId: row.diverId,
      linkedDiverId: row.linkedDiverId,
      name: row.name,
      nameSuffix: row.nameSuffix,
      email: row.email,
      phone: row.phone,
      country: row.country,
      countryCode: row.countryCode,
      // Derived at hydration from the certifications table (issue #553);
      // _withPrimaryCerts overwrites these on the read paths.
      certificationLevel: null,
      certificationAgency: null,
      certificationTitle: null,
      photoPath: row.photoPath,
      photo: row.photo,
      notes: row.notes,
      isFavorite: row.isFavorite,
      excludedFromRankings: row.excludedFromRankings,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
      cardId: row.cardId,
      socialHandle: row.socialHandle,
      cardDiveCount: row.cardDiveCount,
      cardDivingSince: BuddyCardColumns.divingSince(row.cardDivingSince),
      cardLastDive: BuddyCardColumns.lastDive(row.cardLastDive),
      cardReceivedAt: BuddyCardColumns.receivedAt(row.cardReceivedAt),
    );
  }
}

/// Statistics about a buddy's dive history
class BuddyStats {
  final int totalDives;
  final DateTime? firstDive;
  final DateTime? lastDive;
  final String? favoriteSite;

  const BuddyStats({
    required this.totalDives,
    this.firstDive,
    this.lastDive,
    this.favoriteSite,
  });
}
