import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_stats_scope.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/text/fuzzy_match.dart' show foldForSearch;
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/marine_life/data/services/builtin_species_seed_version_store.dart';
import 'package:submersion/features/marine_life/data/services/custom_species_twins.dart';
import 'package:submersion/features/marine_life/data/services/retired_species_merger.dart';
import 'package:submersion/features/marine_life/data/services/species_seed_service.dart';
import 'package:submersion/features/marine_life/domain/entities/bundled_species_catalog.dart';
import 'package:submersion/features/marine_life/domain/entities/sighting_abundance.dart';
import 'package:submersion/core/services/shared_library/library_edit_stamper.dart';
import 'package:submersion/features/marine_life/data/services/species_revamp_rows.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart'
    as domain;

const _log = LoggerService('SpeciesRepository');

class SpeciesRepository {
  /// [database] is the open logbook unless given: the Identify viewer gives
  /// its own in-memory one (issue #5122), and sync bookkeeping goes there
  /// with the rows.
  SpeciesRepository({AppDatabase? database})
    : _database = database,
      _syncRepository = SyncRepository(database: database);

  final AppDatabase? _database;
  AppDatabase get _db => _database ?? DatabaseService.instance.database;
  final SyncRepository _syncRepository;
  final LibraryEditStamper _libraryStamper = LibraryEditStamper();
  final _uuid = const Uuid();

  /// Get all species, or only those of [ids] when named (Global Search's
  /// few rows, issue #4247).
  Future<List<domain.Species>> getAllSpecies({List<String>? ids}) async {
    if (ids != null && ids.isEmpty) return const [];
    final query = _db.select(_db.species)
      ..orderBy([
        (t) => OrderingTerm.asc(t.category),
        (t) => OrderingTerm.asc(t.commonName.collate(Collate.noCase)),
      ]);
    if (ids != null) query.where((t) => t.id.isIn(ids));

    final rows = await query.get();
    return sortedByText(
      rows,
      (r) => r.commonName,
      groupOf: (r) => r.category,
    ).map((row) => _mapRowToSpecies(row)).toList();
  }

  /// Emits whenever the `species` table changes so list providers can
  /// refresh after a sync or any other write.
  Stream<void> watchSpeciesChanges() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.species));

  /// Emits whenever the `sightings` table changes so aggregate providers can
  /// refresh after a sync or any other write.
  Stream<void> watchSightingChanges() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.sightings));

  /// Emits whenever the `site_species` table changes, which is where a site's
  /// expected species live. Curating that list never touches `species`, so
  /// [watchSpeciesChanges] alone leaves the expected list stale after an add
  /// or a remove.
  Stream<void> watchSiteSpeciesChanges() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.siteSpecies));

  /// Get species by category
  Future<List<domain.Species>> getSpeciesByCategory(
    SpeciesCategory category,
  ) async {
    final query = _db.select(_db.species)
      ..where((t) => t.category.equals(category.name))
      ..orderBy([
        (t) => OrderingTerm.asc(t.commonName.collate(Collate.noCase)),
      ]);

    final rows = await query.get();
    return sortedByText(
      rows,
      (r) => r.commonName,
    ).map((row) => _mapRowToSpecies(row)).toList();
  }

  /// Search species by name or taxonomy class
  Future<List<domain.Species>> searchSpecies(String query) async {
    final searchTerm = '%${foldForSearch(query)}%';

    final results = await _db
        .customSelect(
          '''
      SELECT * FROM species
      WHERE search_fold(common_name) LIKE ?
         OR search_fold(scientific_name) LIKE ?
         OR search_fold(taxonomy_class) LIKE ?
      ORDER BY category ASC, common_name COLLATE NOCASE ASC
      LIMIT 50
    ''',
          variables: [
            Variable.withString(searchTerm),
            Variable.withString(searchTerm),
            Variable.withString(searchTerm),
          ],
        )
        .get();

    return sortedByText(
      results,
      (r) => r.data['common_name'] as String,
      groupOf: (r) => r.data['category'],
    ).map(_mapRawRowToSpecies).toList();
  }

  /// Get species by ID
  Future<domain.Species?> getSpeciesById(String id) async {
    final query = _db.select(_db.species)..where((t) => t.id.equals(id));
    final row = await query.getSingleOrNull();
    return row != null ? _mapRowToSpecies(row) : null;
  }

  /// Create or get species (creates if doesn't exist with that name)
  Future<domain.Species> getOrCreateSpecies({
    required String commonName,
    String? scientificName,
    required SpeciesCategory category,
  }) async {
    // Try to find existing species with same name
    final existing = await findSpeciesByCommonName(commonName);
    if (existing.isNotEmpty) return existing.first;

    // Create new species
    final id = _uuid.v4();
    await _db
        .into(_db.species)
        .insert(
          SpeciesCompanion(
            id: Value(id),
            commonName: Value(commonName),
            scientificName: Value(scientificName),
            category: Value(category.name),
          ),
        );
    final now = DateTime.now().millisecondsSinceEpoch;
    await _syncRepository.markRecordPending(
      entityType: 'species',
      recordId: id,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();

    return domain.Species(
      id: id,
      commonName: commonName,
      scientificName: scientificName,
      category: category,
    );
  }

  /// The group called [commonName], ignoring case, or a new one of the
  /// diver's own (issue #5692). A species of that name is a different entry
  /// and is never turned into the group.
  Future<domain.Species> getOrCreateGroup({
    required String commonName,
    required SpeciesCategory category,
  }) async {
    final name = commonName.trim();
    for (final namesake in await findSpeciesByCommonName(name)) {
      if (namesake.isGroup) return namesake;
    }
    return createSpecies(commonName: name, category: category, isGroup: true);
  }

  /// The species whose scientific name equals [scientificName], ignoring
  /// case, or null. Never a group (issue #5692), which has no scientific name. Lets a lookup select an existing row (built-in or
  /// custom) instead of creating a twin.
  Future<domain.Species?> findSpeciesByScientificName(
    String scientificName,
  ) async {
    final needle = scientificName.trim().toLowerCase();
    if (needle.isEmpty) return null;
    final row = await _db
        .customSelect(
          'SELECT id FROM species WHERE unicode_lower(scientific_name) = ? '
          'AND is_group = 0 '
          'ORDER BY is_built_in DESC, rowid LIMIT 1',
          variables: [Variable.withString(needle)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    return getSpeciesById(row.data['id'] as String);
  }

  /// Every entry whose common name equals [commonName], ignoring case:
  /// built-in species, then the diver's own entries, then built-in groups,
  /// each in the order they were added. A caller taking the first match so
  /// never puts a built-in group before an entry the diver made for the name
  /// (issue #5692).
  ///
  /// unicode_lower, not LOWER: the built-in folds ASCII only, so "Étoile"
  /// and "étoile" never compared equal in SQL and each import minted a
  /// twin (#3032).
  Future<List<domain.Species>> findSpeciesByCommonName(
    String commonName,
  ) async {
    final needle = commonName.trim();
    if (needle.isEmpty) return const [];
    final rows = await _db
        .customSelect(
          '''
      SELECT * FROM species
      WHERE unicode_lower(common_name) = ?
      ORDER BY CASE
        WHEN is_built_in = 1 AND is_group = 0 THEN 0
        WHEN is_built_in = 0 THEN 1
        ELSE 2
      END, rowid
    ''',
          variables: [Variable.withString(needle.toLowerCase())],
        )
        .get();
    return rows.map(_mapRawRowToSpecies).toList();
  }

  /// Add sighting to a dive. [id] is for a caller that logs the same
  /// sighting on several devices (a merge every polling device makes), so
  /// sync keeps one row rather than one per device.
  Future<domain.Sighting> addSighting({
    required String diveId,
    required String speciesId,
    SightingAbundance abundance = SightingAbundance.seen,
    int count = 1,
    String notes = '',
    int? seenAtSeconds,
    String? id,
  }) async {
    final sightingId = id ?? _uuid.v4();
    final stored = _storedCount(abundance, count);
    await _db
        .into(_db.sightings)
        .insert(
          SightingsCompanion(
            id: Value(sightingId),
            diveId: Value(diveId),
            speciesId: Value(speciesId),
            abundance: Value(abundance.storageValue),
            count: Value(stored),
            notes: Value(notes),
            seenAtSeconds: Value(seenAtSeconds),
          ),
        );
    final now = DateTime.now().millisecondsSinceEpoch;
    await _syncRepository.markRecordPending(
      entityType: 'sightings',
      recordId: sightingId,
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

    final species = await getSpeciesById(speciesId);
    return domain.Sighting(
      id: sightingId,
      diveId: diveId,
      speciesId: speciesId,
      speciesName: species?.commonName ?? 'Unknown',
      speciesCategory: species?.category,
      abundance: abundance,
      count: stored,
      notes: notes,
      seenAtSeconds: seenAtSeconds,
    );
  }

  /// The count a sighting stores: the number itself for an exact count, and
  /// 1 for Seen and the REEF groups, so a reader that only knows the count
  /// shows no made-up number.
  static int _storedCount(SightingAbundance abundance, int count) =>
      abundance == SightingAbundance.exact ? (count < 1 ? 1 : count) : 1;

  /// [companion] with [sighting]'s abundance and stored count.
  static SightingsCompanion _withAmount(
    SightingsCompanion companion,
    domain.Sighting sighting,
  ) => companion.copyWith(
    abundance: Value(sighting.abundance.storageValue),
    count: Value(_storedCount(sighting.abundance, sighting.count)),
  );

  /// Get sightings for a dive
  Future<List<domain.Sighting>> getSightingsForDive(String diveId) async {
    final results = await _db
        .customSelect(
          '''
      SELECT s.*, sp.common_name, sp.category
      FROM sightings s
      JOIN species sp ON s.species_id = sp.id
      WHERE s.dive_id = ?
      ORDER BY sp.category ASC, sp.common_name COLLATE NOCASE ASC
    ''',
          variables: [Variable.withString(diveId)],
        )
        .get();

    return sortedByText(
      results,
      (r) => r.data['common_name'] as String,
      groupOf: (r) => r.data['category'],
    ).map(_sightingFromRow).toList();
  }

  /// The sighting [id], on whichever dive it is, or null.
  Future<domain.Sighting?> getSightingById(String id) async {
    final row = await _db
        .customSelect(
          'SELECT s.*, sp.common_name, sp.category '
          'FROM sightings s '
          'JOIN species sp ON s.species_id = sp.id '
          'WHERE s.id = ?',
          variables: [Variable.withString(id)],
        )
        .getSingleOrNull();
    return row == null ? null : _sightingFromRow(row);
  }

  static domain.Sighting _sightingFromRow(QueryRow row) => domain.Sighting(
    id: row.data['id'] as String,
    diveId: row.data['dive_id'] as String,
    speciesId: row.data['species_id'] as String,
    speciesName: row.data['common_name'] as String,
    speciesCategory: SpeciesCategory.values.firstWhere(
      (c) => c.name == row.data['category'],
      orElse: () => SpeciesCategory.other,
    ),
    abundance: SightingAbundance.fromStorage(row.data['abundance'] as String?),
    count: row.data['count'] as int,
    notes: (row.data['notes'] as String?) ?? '',
    seenAtSeconds: row.data['seen_at_seconds'] as int?,
  );

  /// Batched variant of [getSightingsForDive]: one query for many dives.
  /// Returns a map keyed by dive id; dives without sightings are absent.
  ///
  /// The dive ids are queried in chunks so the bound-variable count never
  /// exceeds SQLite's default limit (999) on very large trips.
  Future<Map<String, List<domain.Sighting>>> getSightingsForDives(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return {};

    const chunkSize = 900; // safely under SQLite's 999 bound-variable limit
    final byDive = <String, List<domain.Sighting>>{};

    for (var start = 0; start < diveIds.length; start += chunkSize) {
      final end = (start + chunkSize < diveIds.length)
          ? start + chunkSize
          : diveIds.length;
      final chunk = diveIds.sublist(start, end);
      final placeholders = List.filled(chunk.length, '?').join(', ');
      final results = await _db
          .customSelect(
            '''
      SELECT s.*, sp.common_name, sp.category
      FROM sightings s
      JOIN species sp ON s.species_id = sp.id
      WHERE s.dive_id IN ($placeholders)
      ORDER BY sp.category ASC, sp.common_name COLLATE NOCASE ASC
    ''',
            variables: [for (final id in chunk) Variable.withString(id)],
          )
          .get();

      for (final row in sortedByText(
        results,
        (r) => r.data['common_name'] as String,
        groupOf: (r) => r.data['category'],
      )) {
        final sighting = domain.Sighting(
          id: row.data['id'] as String,
          diveId: row.data['dive_id'] as String,
          speciesId: row.data['species_id'] as String,
          speciesName: row.data['common_name'] as String,
          speciesCategory: SpeciesCategory.values.firstWhere(
            (c) => c.name == row.data['category'],
            orElse: () => SpeciesCategory.other,
          ),
          abundance: SightingAbundance.fromStorage(
            row.data['abundance'] as String?,
          ),
          count: row.data['count'] as int,
          notes: (row.data['notes'] as String?) ?? '',
          seenAtSeconds: row.data['seen_at_seconds'] as int?,
        );
        byDive.putIfAbsent(sighting.diveId, () => []).add(sighting);
      }
    }
    return byDive;
  }

  /// Each species a sighting on one of [diveIds] names, once, in the same
  /// order as [getAllSpecies].
  ///
  /// A UDDF export declares these so every `speciesref` its dives carry
  /// resolves (issue #4578). The dive ids bind one SQL variable each, so a
  /// whole logbook is read in [seriesIdChunks] runs.
  Future<List<domain.Species>> getSpeciesSightedOnDives(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return const [];

    final byId = <String, Specy>{};
    for (final chunk in seriesIdChunks(diveIds)) {
      final sighted = _db.selectOnly(_db.sightings)
        ..addColumns([_db.sightings.speciesId])
        ..where(_db.sightings.diveId.isIn(chunk));
      final rows = await (_db.select(
        _db.species,
      )..where((t) => t.id.isInQuery(sighted))).get();
      for (final row in rows) {
        byId[row.id] = row;
      }
    }
    // Rows from several chunks arrive in no order, and [sortedByText] only
    // re-sorts within runs of one category, so group them first.
    final byCategory = byId.values.toList()
      ..sort((a, b) => a.category.compareTo(b.category));
    return sortedByText(
      byCategory,
      (r) => r.commonName,
      groupOf: (r) => r.category,
    ).map(_mapRowToSpecies).toList();
  }

  /// Update sighting
  Future<void> updateSighting(domain.Sighting sighting) async {
    await (_db.update(
      _db.sightings,
    )..where((t) => t.id.equals(sighting.id))).write(
      // The time is always written, so clearing it stores null (#5092).
      _withAmount(
        SightingsCompanion(
          notes: Value(sighting.notes),
          seenAtSeconds: Value(sighting.seenAtSeconds),
        ),
        sighting,
      ),
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    await _syncRepository.markRecordPending(
      entityType: 'sightings',
      recordId: sighting.id,
      localUpdatedAt: now,
    );
    await (_db.update(_db.dives)..where((t) => t.id.equals(sighting.diveId)))
        .write(DivesCompanion(updatedAt: Value(now)));
    await _syncRepository.markRecordPending(
      entityType: 'dives',
      recordId: sighting.diveId,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();
  }

  /// Points the sighting [id] at [speciesId], leaving its amount, time and
  /// notes as they are (issue #5884). The row and the dive are marked for
  /// sync like any edit, so the new species reaches other devices. No row,
  /// or a sighting already of that species, is left alone.
  Future<void> setSightingSpecies(String id, String speciesId) async {
    final existing = await (_db.select(
      _db.sightings,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (existing == null || existing.speciesId == speciesId) return;
    await (_db.update(_db.sightings)..where((t) => t.id.equals(id))).write(
      SightingsCompanion(speciesId: Value(speciesId)),
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    await _syncRepository.markRecordPending(
      entityType: 'sightings',
      recordId: id,
      localUpdatedAt: now,
    );
    await (_db.update(_db.dives)..where((t) => t.id.equals(existing.diveId)))
        .write(DivesCompanion(updatedAt: Value(now)));
    await _syncRepository.markRecordPending(
      entityType: 'dives',
      recordId: existing.diveId,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();
  }

  /// Delete sighting
  Future<void> deleteSighting(String id) async {
    final existing = await (_db.select(
      _db.sightings,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    await (_db.delete(_db.sightings)..where((t) => t.id.equals(id))).go();
    if (existing != null) {
      await _syncRepository.logDeletion(
        entityType: 'sightings',
        recordId: existing.id,
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      await (_db.update(_db.dives)..where((t) => t.id.equals(existing.diveId)))
          .write(DivesCompanion(updatedAt: Value(now)));
      await _syncRepository.markRecordPending(
        entityType: 'dives',
        recordId: existing.diveId,
        localUpdatedAt: now,
      );
    }
    SyncEventBus.notifyLocalChange();
  }

  /// Delete all sightings for a dive
  Future<void> deleteSightingsForDive(String diveId) async {
    final existing = await (_db.select(
      _db.sightings,
    )..where((t) => t.diveId.equals(diveId))).get();
    await (_db.delete(
      _db.sightings,
    )..where((t) => t.diveId.equals(diveId))).go();
    for (final row in existing) {
      await _syncRepository.logDeletion(
        entityType: 'sightings',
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

  /// Add each sighting template to every dive (fresh id + diveId per dive).
  /// No notify/transaction — BulkDiveEditService owns those.
  Future<void> bulkAddSightings(
    List<String> diveIds,
    List<domain.Sighting> sightings,
  ) async {
    if (diveIds.isEmpty || sightings.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final diveId in diveIds) {
      for (final sighting in sightings) {
        final id = _uuid.v4();
        await _db
            .into(_db.sightings)
            .insert(
              _withAmount(
                SightingsCompanion(
                  id: Value(id),
                  diveId: Value(diveId),
                  speciesId: Value(sighting.speciesId),
                  notes: Value(sighting.notes),
                  // A template has none; an undo's rows keep theirs.
                  seenAtSeconds: Value(sighting.seenAtSeconds),
                ),
                sighting,
              ),
            );
        await _syncRepository.markRecordPending(
          entityType: 'sightings',
          recordId: id,
          localUpdatedAt: now,
        );
      }
      await _bumpDive(diveId, now);
    }
  }

  /// Replace each dive's sightings with [sightings]. No notify/transaction.
  Future<void> bulkReplaceSightings(
    List<String> diveIds,
    List<domain.Sighting> sightings,
  ) async {
    if (diveIds.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final diveId in diveIds) {
      final existing = await (_db.select(
        _db.sightings,
      )..where((t) => t.diveId.equals(diveId))).get();
      await (_db.delete(
        _db.sightings,
      )..where((t) => t.diveId.equals(diveId))).go();
      for (final row in existing) {
        await _syncRepository.logDeletion(
          entityType: 'sightings',
          recordId: row.id,
        );
      }
      for (final sighting in sightings) {
        final id = _uuid.v4();
        await _db
            .into(_db.sightings)
            .insert(
              _withAmount(
                SightingsCompanion(
                  id: Value(id),
                  diveId: Value(diveId),
                  speciesId: Value(sighting.speciesId),
                  notes: Value(sighting.notes),
                  // A template has none; an undo's rows keep theirs.
                  seenAtSeconds: Value(sighting.seenAtSeconds),
                ),
                sighting,
              ),
            );
        await _syncRepository.markRecordPending(
          entityType: 'sightings',
          recordId: id,
          localUpdatedAt: now,
        );
      }
      await _bumpDive(diveId, now);
    }
  }

  /// Seed built-in species from the bundled JSON asset.
  ///
  /// Every launch runs the cheap INSERT OR IGNORE batch keyed on the stable
  /// sp_ ids, which refills a wiped table. When [versionStore] reports a
  /// version below the asset's, the batch becomes an upsert that also
  /// rewrites rows the diver never touched (`hlc IS NULL`: every edit path
  /// stamps an hlc, the seed never does), so catalog corrections reach
  /// existing installs while edits survive. A built-in row the diver deleted
  /// comes back at the next catalog version.
  ///
  /// The upgrade also folds each id the catalog retired into its
  /// replacement (issue #4966), unless the diver edited the retired row,
  /// and each custom species naming a catalog animal into its built-in row
  /// (issue #5274).
  Future<void> seedBuiltInSpecies({
    BuiltInSpeciesSeedVersionStore? versionStore,
  }) async {
    final catalog = await SpeciesSeedService.loadBundledCatalog();
    final store = versionStore;
    final upgrade =
        store != null && await store.appliedVersion() < catalog.version;
    if (!upgrade) return _seedRows(catalog, upgrade: false);

    // A catalog upgrade is the app's own work: filed as one automatic
    // operation, never as the diver's edits in the change log.
    final folded = await ChangeLogScope.automatic(
      DatabaseService.instance.databaseOrNull,
      label: ChangeLogLabels.qualityRepair,
      body: () async {
        await _seedRows(catalog, upgrade: true);
        return _foldRetired(catalog);
      },
    );
    // A failed fold leaves the version unapplied, so the next launch tries
    // again.
    if (folded) await store.markApplied(catalog.version);
  }

  /// The INSERT OR IGNORE batch, or with [upgrade] the upsert that rewrites
  /// rows the diver never touched.
  Future<void> _seedRows(
    BundledSpeciesCatalog catalog, {
    required bool upgrade,
  }) => _db.batch((batch) {
    for (final species in catalog.species) {
      final companion = SpeciesCompanion(
        id: Value(species.id),
        commonName: Value(species.commonName),
        scientificName: Value(species.scientificName),
        category: Value(species.category.name),
        taxonomyClass: Value(species.taxonomyClass),
        description: Value(species.description),
        isBuiltIn: const Value(true),
        isGroup: Value(species.isGroup),
      );
      if (upgrade) {
        batch.insert(
          _db.species,
          companion,
          onConflict: DoUpdate<$SpeciesTable, Specy>(
            (old) => companion,
            where: (old) => old.hlc.isNull(),
          ),
        );
      } else {
        batch.insert(_db.species, companion, mode: InsertMode.insertOrIgnore);
      }
    }
  });

  /// Folds each id [catalog] retired into its replacement, keeping a twin
  /// the diver edited. Returns false when the fold failed: a failure must
  /// not stop the launch, and each twin folds in its own transaction, so a
  /// failure leaves that twin whole while those before it stay folded.
  Future<bool> _foldRetired(BundledSpeciesCatalog catalog) async {
    try {
      final merged = await RetiredSpeciesMerger(
        _db,
        _syncRepository,
      ).merge(catalog.retired, keepEdited: true);
      final foldedTwins = await foldCustomSpeciesTwins(
        _db,
        _syncRepository,
        catalog: catalog,
      );
      if (merged || foldedTwins) SyncEventBus.notifyLocalChange();
      return true;
    } catch (e, stackTrace) {
      _log.error(
        'Retired species fold failed (will retry)',
        error: e,
        stackTrace: stackTrace,
      );
      // Twins folded before the failure are committed and pending.
      SyncEventBus.notifyLocalChange();
      return false;
    }
  }

  /// Reset built-in species to their default values.
  ///
  /// Deletes all built-in species that nothing references, then re-seeds
  /// from the JSON asset. A species with a sighting, a photo tag or an
  /// expected-species entry is preserved but updated to match the latest
  /// bundled data: deleting it would cascade those rows away.
  ///
  /// An edited built-in row exports (issue #3669), so every row the diver
  /// had edited is marked pending once restored: the bundled text then
  /// replaces the edit on the diver's other devices too. That stamps an hlc,
  /// so later catalog versions leave those rows alone until the next reset.
  Future<void> resetBuiltInSpecies() async {
    final catalog = await SpeciesSeedService.loadBundledCatalog();
    final builtInSpecies = catalog.species;

    // One transaction: a reset cut short must not leave a restored row with
    // its hlc cleared and no pending mark, which would never publish.
    await _db.transaction(() async {
      // A reset discards edits, so even an edited retired row folds into
      // its replacement (issue #4966) before the in-use pass below.
      await RetiredSpeciesMerger(
        _db,
        _syncRepository,
      ).merge(catalog.retired, keepEdited: false);

      // Every edit path stamps an hlc and the seed never does.
      final editedResults = await _db.customSelect('''
        SELECT id FROM species WHERE is_built_in = 1 AND hlc IS NOT NULL
      ''').get();
      final editedIds = editedResults
          .map((r) => r.data['id'] as String)
          .toSet();

      // Species ids that diver data points at. media_species and site_species
      // both reference species ON DELETE CASCADE, so a reset that deleted a
      // row they name would silently drop photo tags and expected species.
      const referencedIds = '''
        SELECT species_id FROM sightings
        UNION SELECT species_id FROM media_species
        UNION SELECT species_id FROM site_species
      ''';

      // Update existing built-in species that are in use
      final inUseResults = await _db.customSelect('''
        SELECT id FROM species
        WHERE is_built_in = 1 AND id IN ($referencedIds)
      ''').get();
      final inUseIds = inUseResults.map((r) => r.data['id'] as String).toSet();

      // Drop every pending record a past edit left, for the rows about to be
      // deleted as well as the restored ones; the edited rows are marked
      // pending afresh below, carrying the restored text.
      await _db.customStatement('''
        DELETE FROM sync_records
        WHERE entity_type = 'species'
        AND record_id IN (SELECT id FROM species WHERE is_built_in = 1)
      ''');

      // Delete built-in species nothing references
      await _db.customStatement('''
        DELETE FROM species
        WHERE is_built_in = 1
        AND id NOT IN ($referencedIds)
      ''');

      // Update in-use built-in species to match bundled data
      for (final species in builtInSpecies) {
        if (inUseIds.contains(species.id)) {
          await (_db.update(
            _db.species,
          )..where((t) => t.id.equals(species.id))).write(
            SpeciesCompanion(
              commonName: Value(species.commonName),
              scientificName: Value(species.scientificName),
              category: Value(species.category.name),
              taxonomyClass: Value(species.taxonomyClass),
              description: Value(species.description),
              isBuiltIn: const Value(true),
              isGroup: Value(species.isGroup),
              // Restored to the bundle means untouched again, so the next
              // catalog version may update it. A row the diver had edited is
              // re-stamped below so the restore reaches other devices.
              hlc: const Value(null),
            ),
          );
        }
      }

      // Re-seed (INSERT OR IGNORE handles species that still exist)
      await seedBuiltInSpecies();

      // Publish the restored text of every edited row still in the catalog.
      final catalogIds = builtInSpecies.map((s) => s.id).toSet();
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final id in editedIds.where(catalogIds.contains)) {
        await _syncRepository.markRecordPending(
          entityType: 'species',
          recordId: id,
          localUpdatedAt: now,
        );
      }
    });

    SyncEventBus.notifyLocalChange();
  }

  // ===========================================================================
  // Species CRUD Methods
  // ===========================================================================

  /// Creates a custom (non-built-in) species, under [id] when one is given
  /// (a new species' page makes its id before Save; issue #4527, phase 3,
  /// plan 11), else under a new one. A group ([isGroup], issue #5692) is no
  /// one species, so it stores neither a scientific name nor a class.
  Future<domain.Species> createSpecies({
    String? id,
    required String commonName,
    String? scientificName,
    required SpeciesCategory category,
    String? taxonomyClass,
    String? description,
    bool isGroup = false,
  }) async {
    final givenId = id;
    final speciesId = givenId == null || givenId.isEmpty ? _uuid.v4() : givenId;
    final species = domain.Species(
      id: speciesId,
      commonName: commonName,
      scientificName: isGroup ? null : scientificName,
      category: category,
      taxonomyClass: isGroup ? null : taxonomyClass,
      description: description,
      isGroup: isGroup,
    );
    await _db
        .into(_db.species)
        .insert(
          SpeciesCompanion(
            id: Value(speciesId),
            commonName: Value(species.commonName),
            scientificName: Value(species.scientificName),
            category: Value(species.category.name),
            taxonomyClass: Value(species.taxonomyClass),
            description: Value(species.description),
            isBuiltIn: const Value(false),
            isGroup: Value(species.isGroup),
          ),
        );

    final now = DateTime.now().millisecondsSinceEpoch;
    await _syncRepository.markRecordPending(
      entityType: 'species',
      recordId: speciesId,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();

    return species;
  }

  /// Update an existing species (works for both custom and built-in). One
  /// turned into a group loses its scientific name and class.
  Future<void> updateSpecies(domain.Species species) async {
    await (_db.update(
      _db.species,
    )..where((t) => t.id.equals(species.id))).write(
      SpeciesCompanion(
        commonName: Value(species.commonName),
        scientificName: Value(species.isGroup ? null : species.scientificName),
        category: Value(species.category.name),
        taxonomyClass: Value(species.isGroup ? null : species.taxonomyClass),
        description: Value(species.description),
        isGroup: Value(species.isGroup),
      ),
    );

    final now = DateTime.now().millisecondsSinceEpoch;
    await _syncRepository.markRecordPending(
      entityType: 'species',
      recordId: species.id,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();
  }

  /// Renames species [id] to [to] only while its name is still [from] and
  /// its scientific name still [scientificName], writing the name alone
  /// (issue #5448): one conditional write, so an edit made or synced since
  /// they were read is never overwritten, and a species that is no longer
  /// the one they named is left. Returns whether it renamed.
  Future<bool> renameIfStill(
    String id, {
    required String from,
    required String scientificName,
    required String to,
  }) async {
    final changed =
        await (_db.update(_db.species)..where(
              (t) =>
                  t.id.equals(id) &
                  t.commonName.equals(from) &
                  t.scientificName.equals(scientificName),
            ))
            .write(SpeciesCompanion(commonName: Value(to)));
    if (changed == 0) return false;
    await _syncRepository.markRecordPending(
      entityType: 'species',
      recordId: id,
      localUpdatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    SyncEventBus.notifyLocalChange();
    return true;
  }

  /// Delete a species. Throws if the species is referenced by sightings or
  /// photo tags, so no `media_species` row can exist by the time the row
  /// goes (unlike `site_species`, which is derived and cleared here).
  Future<void> deleteSpecies(String id) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.deletedRecord,
    body: () => _deleteSpeciesInner(id),
  );

  Future<void> _deleteSpeciesInner(String id) async {
    if (await isSpeciesInUse(id)) {
      throw Exception(
        'Cannot delete species that is referenced by sightings or photo tags',
      );
    }

    // Also remove from site_species
    await (_db.delete(
      _db.siteSpecies,
    )..where((t) => t.speciesId.equals(id))).go();
    await tombstoneSpeciesRevampRows(_db, _syncRepository, id);

    await (_db.delete(_db.species)..where((t) => t.id.equals(id))).go();

    await _syncRepository.logDeletion(entityType: 'species', recordId: id);
    SyncEventBus.notifyLocalChange();
  }

  /// Check if a species is referenced by any sightings
  /// Sighting counts for every species that has at least one sighting.
  ///
  /// One GROUP BY rather than a per-row [isSpeciesInUse] call, so a list can
  /// decide which species are deletable without N queries. Species absent
  /// from the map have no sightings.
  Future<Map<String, int>> sightingCountsBySpecies() async {
    final rows = await _db
        .customSelect(
          'SELECT species_id, COUNT(*) as count FROM sightings '
          'GROUP BY species_id',
        )
        .get();
    return {
      for (final row in rows)
        row.data['species_id'] as String: row.data['count'] as int,
    };
  }

  /// Whether anything references the species: a sighting on a dive or a
  /// tag on a photo. Both are diver data, so both block deletion.
  Future<bool> isSpeciesInUse(String id) async {
    final result = await _db
        .customSelect(
          '''
      SELECT
        (SELECT COUNT(*) FROM sightings WHERE species_id = ?) +
        (SELECT COUNT(*) FROM media_species WHERE species_id = ?) AS count
    ''',
          variables: [Variable.withString(id), Variable.withString(id)],
        )
        .getSingle();
    return (result.data['count'] as int) > 0;
  }

  /// Whether any site lists the species as expected there (diver data the
  /// species delete would otherwise clear with it).
  Future<bool> isSpeciesOnAnySite(String id) async {
    final row = await _db
        .customSelect(
          'SELECT EXISTS(SELECT 1 FROM site_species WHERE species_id = ?) '
          'AS used',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    return row.read<int>('used') == 1;
  }

  /// The species row's sync clock, or null.
  Future<String?> hlcOf(String id) async {
    final row = await (_db.select(
      _db.species,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row?.hlc;
  }

  // ===========================================================================
  // Site Species Methods (for Common Marine Life feature)
  // ===========================================================================

  /// Get species spotted at a site (derived from actual dive sightings)
  ///
  /// [excludeDiveId] leaves one dive's sightings out of the counts: the dive
  /// editor suggests what *other* dives at the site saw (issue #4383), and a
  /// saved dive's own sightings would otherwise count toward its suggestions.
  ///
  /// [statsScope] limits the counts to dives in the statistics, as the site
  /// page's "Spotted here" does. The editor's suggestions pass false: a dive
  /// kept out of the statistics still saw what it logged. Planned dives never
  /// count either way, because nothing was seen on a dive not yet made.
  Future<List<domain.SiteSpeciesSummary>> getSpeciesSpottedAtSite(
    String siteId, {
    String? excludeDiveId,
    bool statsScope = true,
  }) async {
    final scope = statsScope
        ? DiveStatsScope.and(alias: 'd')
        : ' AND d.is_planned = 0';
    final results = await _db
        .customSelect(
          '''
      SELECT
        sp.id as species_id,
        sp.common_name,
        sp.category,
        COUNT(*) as sighting_count,
        COALESCE(SUM(CASE s.abundance
          WHEN 'few' THEN 2
          WHEN 'many' THEN 11
          WHEN 'abundant' THEN 101
          ELSE s.count
        END), 0) as animal_count,
        COUNT(DISTINCT d.id) as dive_count
      FROM sightings s
      JOIN species sp ON s.species_id = sp.id
      JOIN dives d ON s.dive_id = d.id
      WHERE d.site_id = ?$scope
        ${excludeDiveId == null ? '' : 'AND d.id <> ?'}
      GROUP BY sp.id
      ORDER BY sighting_count DESC, sp.common_name ASC
    ''',
          variables: [
            Variable.withString(siteId),
            if (excludeDiveId != null) Variable.withString(excludeDiveId),
          ],
        )
        .get();

    return results.map((row) {
      return domain.SiteSpeciesSummary(
        speciesId: row.data['species_id'] as String,
        speciesName: row.data['common_name'] as String,
        category: SpeciesCategory.values.firstWhere(
          (c) => c.name == row.data['category'],
          orElse: () => SpeciesCategory.other,
        ),
        sightingCount: row.data['sighting_count'] as int,
        animalCount: row.data['animal_count'] as int,
        diveCount: row.data['dive_count'] as int,
      );
    }).toList();
  }

  /// Get expected species for a site (manually curated)
  Future<List<domain.SiteSpeciesEntry>> getExpectedSpeciesForSite(
    String siteId,
  ) async {
    final results = await _db
        .customSelect(
          '''
      SELECT ss.*, sp.common_name, sp.category
      FROM site_species ss
      JOIN species sp ON ss.species_id = sp.id
      WHERE ss.site_id = ?
      ORDER BY sp.category ASC, sp.common_name COLLATE NOCASE ASC
    ''',
          variables: [Variable.withString(siteId)],
        )
        .get();

    return sortedByText(
      results,
      (r) => r.data['common_name'] as String,
      groupOf: (r) => r.data['category'],
    ).map((row) {
      return domain.SiteSpeciesEntry(
        id: row.data['id'] as String,
        siteId: row.data['site_id'] as String,
        speciesId: row.data['species_id'] as String,
        speciesName: row.data['common_name'] as String,
        category: SpeciesCategory.values.firstWhere(
          (c) => c.name == row.data['category'],
          orElse: () => SpeciesCategory.other,
        ),
        notes: (row.data['notes'] as String?) ?? '',
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          row.data['created_at'] as int,
        ),
      );
    }).toList();
  }

  /// Add expected species to a site
  /// [stampLibrary] false is for the shared site library bridge, which applies a
  /// pulled list whose clocks it writes itself (issue #2567).
  Future<domain.SiteSpeciesEntry> addExpectedSpecies({
    required String siteId,
    required String speciesId,
    String notes = '',
    bool stampLibrary = true,
    String? actingDiverId,
  }) async {
    // A library site [actingDiverId] may not edit (issue #2567); the bridge
    // applying a pulled list does not stamp.
    if (stampLibrary &&
        !await _libraryStamper.mayEdit(siteId, actingDiverId: actingDiverId)) {
      throw StateError('site $siteId is not this profile to edit');
    }
    final id = _uuid.v4();
    final now = DateTime.now().millisecondsSinceEpoch;

    await _db
        .into(_db.siteSpecies)
        .insert(
          SiteSpeciesCompanion(
            id: Value(id),
            siteId: Value(siteId),
            speciesId: Value(speciesId),
            notes: Value(notes),
            createdAt: Value(now),
          ),
        );

    await _syncRepository.markRecordPending(
      entityType: 'siteSpecies',
      recordId: id,
      localUpdatedAt: now,
    );
    if (stampLibrary) {
      await _libraryStamper.stamp(siteId, {
        'species',
      }, actingDiverId: actingDiverId);
    }
    SyncEventBus.notifyLocalChange();

    final species = await getSpeciesById(speciesId);
    return domain.SiteSpeciesEntry(
      id: id,
      siteId: siteId,
      speciesId: speciesId,
      speciesName: species?.commonName ?? 'Unknown',
      category: species?.category ?? SpeciesCategory.other,
      notes: notes,
      createdAt: DateTime.fromMillisecondsSinceEpoch(now),
    );
  }

  /// Remove expected species from a site
  /// [stampLibrary] as for [addExpectedSpecies].
  Future<void> removeExpectedSpecies(
    String siteId,
    String speciesId, {
    bool stampLibrary = true,
    String? actingDiverId,
  }) async {
    if (stampLibrary &&
        !await _libraryStamper.mayEdit(siteId, actingDiverId: actingDiverId)) {
      return;
    }
    final existing = await _db
        .customSelect(
          'SELECT id FROM site_species WHERE site_id = ? AND species_id = ?',
          variables: [
            Variable.withString(siteId),
            Variable.withString(speciesId),
          ],
        )
        .getSingleOrNull();

    if (existing != null) {
      final id = existing.data['id'] as String;
      await (_db.delete(_db.siteSpecies)..where((t) => t.id.equals(id))).go();
      await _syncRepository.logDeletion(
        entityType: 'siteSpecies',
        recordId: id,
      );
      if (stampLibrary) {
        await _libraryStamper.stamp(siteId, {
          'species',
        }, actingDiverId: actingDiverId);
      }
      SyncEventBus.notifyLocalChange();
    }
  }

  /// Whether the profile [actingDiverId] may change [siteId]'s lists: a
  /// shared library site only as its role there allows (issue #2567).
  Future<bool> mayEditSite(String siteId, {String? actingDiverId}) =>
      _libraryStamper.mayEdit(siteId, actingDiverId: actingDiverId);

  /// Remove all expected species from a site
  Future<void> removeAllExpectedSpeciesForSite(String siteId) async {
    final existing = await (_db.select(
      _db.siteSpecies,
    )..where((t) => t.siteId.equals(siteId))).get();

    await (_db.delete(
      _db.siteSpecies,
    )..where((t) => t.siteId.equals(siteId))).go();

    for (final row in existing) {
      await _syncRepository.logDeletion(
        entityType: 'siteSpecies',
        recordId: row.id,
      );
    }
    if (existing.isNotEmpty) {
      SyncEventBus.notifyLocalChange();
    }
  }

  /// Check if a species is already expected at a site
  Future<bool> isSpeciesExpectedAtSite(String siteId, String speciesId) async {
    final result = await _db
        .customSelect(
          'SELECT COUNT(*) as count FROM site_species WHERE site_id = ? AND species_id = ?',
          variables: [
            Variable.withString(siteId),
            Variable.withString(speciesId),
          ],
        )
        .getSingle();
    return (result.data['count'] as int) > 0;
  }

  /// Map a raw SQL query result row to a Species domain entity
  domain.Species _mapRawRowToSpecies(QueryRow row) {
    return domain.Species(
      id: row.data['id'] as String,
      commonName: row.data['common_name'] as String,
      scientificName: row.data['scientific_name'] as String?,
      category: SpeciesCategory.values.firstWhere(
        (c) => c.name == row.data['category'],
        orElse: () => SpeciesCategory.other,
      ),
      taxonomyClass: row.data['taxonomy_class'] as String?,
      description: row.data['description'] as String?,
      photoPath: row.data['photo_path'] as String?,
      isBuiltIn: (row.data['is_built_in'] as int) == 1,
      isGroup: (row.data['is_group'] as int) == 1,
    );
  }

  /// Map a typed Drift row to a Species domain entity
  domain.Species _mapRowToSpecies(Specy row) {
    return domain.Species(
      id: row.id,
      commonName: row.commonName,
      scientificName: row.scientificName,
      category: SpeciesCategory.values.firstWhere(
        (c) => c.name == row.category,
        orElse: () => SpeciesCategory.other,
      ),
      taxonomyClass: row.taxonomyClass,
      description: row.description,
      photoPath: row.photoPath,
      isBuiltIn: row.isBuiltIn,
      isGroup: row.isGroup,
    );
  }
}
