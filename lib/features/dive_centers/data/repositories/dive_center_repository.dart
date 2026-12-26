import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/opening_hours/opening_hours_codec.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_stats_scope.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/text/fuzzy_match.dart' show foldForSearch;
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/dive_centers/domain/affiliation_numbers.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart'
    as domain;
import 'package:submersion/features/dive_log/data/repositories/dive_parent_links.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/documents/data/repositories/document_repository.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/media/data/repositories/dive_center_media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_parent_cascade.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media_store/data/media_deletion_coordinator.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';

class DiveCenterRepository {
  /// Injectable seams like `EquipmentRepository`'s: tests hand in a
  /// coordinator over an in-memory queue, production builds the default.
  /// Generative, so test fakes that extend this keep their implicit super().
  DiveCenterRepository({
    MediaRepository? mediaRepository,
    MediaDeletionCoordinator? mediaDeletionCoordinator,
  }) : _mediaRepositoryOverride = mediaRepository,
       _coordinatorOverride = mediaDeletionCoordinator;

  final MediaRepository? _mediaRepositoryOverride;
  final MediaDeletionCoordinator? _coordinatorOverride;
  late final MediaRepository _mediaRepository =
      _mediaRepositoryOverride ?? MediaRepository();
  late final MediaDeletionCoordinator _mediaDeletionCoordinator =
      _coordinatorOverride ??
      MediaDeletionCoordinator(
        mediaRepository: _mediaRepository,
        queue: () => MediaTransferQueueRepository(),
        // No worker kick from the data layer (provider cycles): queued
        // intents drain on the next connectivity event, app start, or any
        // other kick.
      );
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(DiveCenterRepository);

  /// Emits whenever the `dive_centers` table changes so list providers can
  /// refresh after a sync or any other write.
  Stream<void> watchDiveCentersChanges() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.diveCenters));

  /// Get all dive centers
  ///
  /// [ids] narrows the read to those records (Global Search's few rows,
  /// issue #4247), on the same terms.
  Future<List<domain.DiveCenter>> getAllDiveCenters({
    String? diverId,
    List<String>? ids,
  }) async {
    if (ids != null && ids.isEmpty) return const [];
    try {
      final query = _db.select(_db.diveCenters)
        ..orderBy([(t) => OrderingTerm.asc(t.name.collate(Collate.noCase))]);
      if (ids != null) query.where((t) => t.id.isIn(ids));

      if (diverId != null) {
        query.where((t) => t.diverId.equals(diverId));
      }

      final rows = await query.get();
      return sortedByText(
        rows,
        (r) => r.name,
      ).map(_mapRowToDiveCenter).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get all dive centers',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get a dive center by ID
  Future<domain.DiveCenter?> getDiveCenterById(String id) async {
    try {
      final query = _db.select(_db.diveCenters)..where((t) => t.id.equals(id));

      final row = await query.getSingleOrNull();
      return row != null ? _mapRowToDiveCenter(row) : null;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dive center by id: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The dive centers with [ids], in no set order; an id with none is passed
  /// over.
  Future<List<domain.DiveCenter>> getDiveCentersByIds(List<String> ids) async {
    try {
      return [
        for (final chunk in seriesIdChunks(ids))
          ...(await (_db.select(
            _db.diveCenters,
          )..where((t) => t.id.isIn(chunk))).map(_mapRowToDiveCenter).get()),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get ${ids.length} dive centers by id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Search dive centers by name, city, or country
  Future<List<domain.DiveCenter>> searchDiveCenters(
    String query, {
    String? diverId,
  }) async {
    final searchTerm = '%${foldForSearch(query)}%';
    final diverFilter = diverId != null ? 'AND diver_id = ?' : '';
    final variables = [
      Variable.withString(searchTerm),
      Variable.withString(searchTerm),
      Variable.withString(searchTerm),
      if (diverId != null) Variable.withString(diverId),
    ];

    final results = await _db.customSelect('''
      SELECT * FROM dive_centers
      WHERE (search_fold(name) LIKE ?
         OR search_fold(city) LIKE ?
         OR search_fold(country) LIKE ?)
      $diverFilter
      ORDER BY name COLLATE NOCASE ASC
    ''', variables: variables).get();

    return sortedByText(
      results,
      (r) => r.data['name'] as String,
    ).map(_mapCustomRowToDiveCenter).toList();
  }

  /// Get dive centers by country
  Future<List<domain.DiveCenter>> getDiveCentersByCountry(
    String country, {
    String? diverId,
  }) async {
    final query = _db.select(_db.diveCenters)
      ..where((t) => t.country.equals(country))
      ..orderBy([(t) => OrderingTerm.asc(t.name.collate(Collate.noCase))]);

    if (diverId != null) {
      query.where((t) => t.diverId.equals(diverId));
    }

    final rows = await query.get();
    return sortedByText(rows, (r) => r.name).map(_mapRowToDiveCenter).toList();
  }

  /// Get dive centers with coordinates (for map view)
  Future<List<domain.DiveCenter>> getDiveCentersWithCoordinates({
    String? diverId,
  }) async {
    final query = _db.select(_db.diveCenters)
      ..where((t) => t.latitude.isNotNull() & t.longitude.isNotNull())
      ..orderBy([(t) => OrderingTerm.asc(t.name.collate(Collate.noCase))]);

    if (diverId != null) {
      query.where((t) => t.diverId.equals(diverId));
    }

    final rows = await query.get();
    return sortedByText(rows, (r) => r.name).map(_mapRowToDiveCenter).toList();
  }

  /// Create a new dive center
  Future<domain.DiveCenter> createDiveCenter(domain.DiveCenter center) async {
    try {
      _log.info('Creating dive center: ${center.name}');
      final id = center.id.isEmpty ? _uuid.v4() : center.id;
      final now = DateTime.now().millisecondsSinceEpoch;

      await _db
          .into(_db.diveCenters)
          .insert(
            DiveCentersCompanion(
              id: Value(id),
              diverId: Value(center.diverId),
              name: Value(center.name),
              street: Value(center.street),
              city: Value(center.city),
              stateProvince: Value(center.stateProvince),
              postalCode: Value(center.postalCode),
              latitude: Value(center.latitude),
              longitude: Value(center.longitude),
              country: Value(center.country),
              phone: Value(center.phone),
              whatsapp: Value(center.whatsapp),
              email: Value(center.email),
              website: Value(center.website),
              affiliations: Value(center.affiliations.join(',')),
              affiliationNumbers: Value(_storedNumbers(center)),
              rating: Value(center.rating),
              notes: Value(center.notes),
              fillOpensAt: Value(center.fillOpensAt),
              fillClosesAt: Value(center.fillClosesAt),
              openingHours: Value(encodeOpeningHours(center.openingHours)),
              isPermanentlyClosed: Value(center.isPermanentlyClosed),
              logo: Value(center.logo),
              stampSvg: Value(center.stampSvg),
              pricesAsOf: Value(center.pricesAsOf?.millisecondsSinceEpoch),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );

      await _syncRepository.markRecordPending(
        entityType: 'diveCenters',
        recordId: id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();

      _log.info('Created dive center with id: $id');
      return center.copyWith(id: id);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to create dive center: ${center.name}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The diver's dive center called [name] (ignoring case), else an unowned
  /// one of that name claimed for the diver, else a new one for the diver.
  /// For an import that knows a center only by name (issue #3491). Centers
  /// are diver-scoped, so another diver's namesake is never linked.
  Future<domain.DiveCenter> findOrCreateByName(
    String name, {
    required String diverId,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Dive center name cannot be empty');
    }
    final rows = await _db
        .customSelect(
          'SELECT id FROM dive_centers '
          'WHERE unicode_lower(TRIM(name)) = unicode_lower(?) '
          'AND (diver_id = ? OR diver_id IS NULL) '
          'ORDER BY diver_id IS NULL, rowid LIMIT 1',
          variables: [
            Variable.withString(trimmed),
            Variable.withString(diverId),
          ],
        )
        .get();
    if (rows.isNotEmpty) {
      final found = await getDiveCenterById(rows.first.read<String>('id'));
      // The row is re-checked here: another import may have claimed it
      // since the lookup, and then it is no longer this diver's to link.
      if (found != null) {
        if (found.diverId == diverId) return found;
        if (found.diverId == null && await _claimForDiver(found.id, diverId)) {
          return found.copyWith(diverId: diverId);
        }
      }
    }
    final now = DateTime.now();
    return createDiveCenter(
      domain.DiveCenter(
        id: '',
        diverId: diverId,
        name: trimmed,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  /// Gives an unowned center to [diverId], returning false when it was
  /// claimed by someone else first. [updateDiveCenter] leaves the owner
  /// alone, so the claim is its own guarded write.
  Future<bool> _claimForDiver(String centerId, String diverId) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final changed = await _db.customUpdate(
      'UPDATE dive_centers SET diver_id = ?, updated_at = ? '
      'WHERE id = ? AND diver_id IS NULL',
      variables: [
        Variable.withString(diverId),
        Variable.withInt(now),
        Variable.withString(centerId),
      ],
      updates: {_db.diveCenters},
    );
    if (changed == 0) return false;
    await _syncRepository.markRecordPending(
      entityType: 'diveCenters',
      recordId: centerId,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();
    return true;
  }

  /// Update an existing dive center
  Future<void> updateDiveCenter(domain.DiveCenter center) async {
    try {
      _log.info('Updating dive center: ${center.id}');
      final now = DateTime.now().millisecondsSinceEpoch;

      await (_db.update(
        _db.diveCenters,
      )..where((t) => t.id.equals(center.id))).write(
        DiveCentersCompanion(
          name: Value(center.name),
          street: Value(center.street),
          city: Value(center.city),
          stateProvince: Value(center.stateProvince),
          postalCode: Value(center.postalCode),
          latitude: Value(center.latitude),
          longitude: Value(center.longitude),
          country: Value(center.country),
          phone: Value(center.phone),
          whatsapp: Value(center.whatsapp),
          email: Value(center.email),
          website: Value(center.website),
          affiliations: Value(center.affiliations.join(',')),
          affiliationNumbers: Value(_storedNumbers(center)),
          rating: Value(center.rating),
          notes: Value(center.notes),
          fillOpensAt: Value(center.fillOpensAt),
          fillClosesAt: Value(center.fillClosesAt),
          openingHours: Value(encodeOpeningHours(center.openingHours)),
          isPermanentlyClosed: Value(center.isPermanentlyClosed),
          logo: Value(center.logo),
          stampSvg: Value(center.stampSvg),
          pricesAsOf: Value(center.pricesAsOf?.millisecondsSinceEpoch),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'diveCenters',
        recordId: center.id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
      _log.info('Updated dive center: ${center.id}');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update dive center: ${center.id}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Delete a dive center. The dives logged with it survive with the center
  /// cleared: `dives.dive_center_id` has no ON DELETE action, so a dive still
  /// pointing at the center would fail the delete (issue #1952). Its rental
  /// gear notes cascade, and each is tombstoned by hand: SQLite cascades
  /// write no deletion-log rows, so a peer would otherwise resurrect them
  /// (issue #2075). One transaction, so a failed delete leaves the dives
  /// linked and the notes in place.
  ///
  /// [holdRemoteMedia] leaves the center photos' uploaded copies alone for
  /// now, for a delete that can still be reverted (an agent's change).
  Future<void> deleteDiveCenter(String id, {bool holdRemoteMedia = false}) =>
      ChangeLogScope.bulk(
        DatabaseService.instance.databaseOrNull,
        label: ChangeLogLabels.deletedRecord,
        body: () =>
            _deleteDiveCenterInner(id, holdRemoteMedia: holdRemoteMedia),
      );

  /// A center's own photos (issue #1744), once the center's delete has
  /// committed: rows only this center linked die, tombstoned, their uploaded
  /// copies queued for removal; rows a dive, site or piece of gear still
  /// needs (or the diver kept) survive with the center link cleared and
  /// stamped, which a silent FK SET NULL never does. The original files are
  /// never touched.
  ///
  /// After the commit, never before it: the coordinator's queue lives in
  /// another database, and a failed center delete must leave the photos as
  /// they were. The center is gone by now, so a failure here is logged, not
  /// rethrown; a missed row is the orphan sweep's. Survivors go first, as
  /// the diver delete does, and each doomed row is judged again inside the
  /// delete's own transaction.
  Future<void> _applyMediaCascade(
    String id,
    MediaCascadePlan plan, {
    required bool holdRemoteMedia,
  }) async {
    try {
      await unlinkMediaFromDeletedParents(_db, _syncRepository, plan.survivors);
      final doomed = await recheckDoomed(_db, plan);
      if (doomed.isNotEmpty) {
        await _mediaDeletionCoordinator.deleteMediaItems(
          doomed,
          keepIf: (row, owners) => mediaRowLivesOn(row, owners, plan.parents),
          holdRemoteDelete: holdRemoteMedia,
        );
      }
    } catch (e, stackTrace) {
      _log.error(
        'Deleted dive center $id, but could not finish with its photos',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _deleteDiveCenterInner(
    String id, {
    required bool holdRemoteMedia,
  }) async {
    try {
      _log.info('Deleting dive center: $id');
      // What the delete does to the center's photos, read before it: the
      // delete's SET NULL clears the link this classifies by.
      final mediaPlan = await planMediaCascade(
        _db,
        DyingMediaParents(diveCenterIds: {id}),
      );
      await _db.transaction(() async {
        final notes = await (_db.select(
          _db.diveCenterGearNotes,
        )..where((t) => t.diveCenterId.equals(id))).get();
        // Prices and tag links cascade too (issue #5286), tombstoned the
        // same way.
        final prices = await (_db.select(
          _db.diveCenterPrices,
        )..where((t) => t.diveCenterId.equals(id))).get();
        final tagLinks = await (_db.select(
          _db.diveCenterTags,
        )..where((t) => t.diveCenterId.equals(id))).get();
        await clearDiveCenterLinks(_db, _syncRepository, [
          id,
        ], now: DateTime.now().millisecondsSinceEpoch);
        // Its documents go with it, tombstoned (issue #2613).
        await DocumentRepository().deleteForOwner(
          DocumentOwnerKind.diveCenter,
          id,
        );
        await (_db.delete(_db.diveCenters)..where((t) => t.id.equals(id))).go();
        await _syncRepository.logDeletion(
          entityType: 'diveCenters',
          recordId: id,
        );
        for (final note in notes) {
          await _syncRepository.logDeletion(
            entityType: 'diveCenterGearNotes',
            recordId: note.id,
          );
        }
        for (final price in prices) {
          await _syncRepository.logDeletion(
            entityType: 'diveCenterPrices',
            recordId: price.id,
          );
        }
        for (final link in tagLinks) {
          await _syncRepository.logDeletion(
            entityType: 'diveCenterTags',
            recordId: link.id,
          );
        }
      });
      await _applyMediaCascade(id, mediaPlan, holdRemoteMedia: holdRemoteMedia);
      SyncEventBus.notifyLocalChange();
      _log.info('Deleted dive center: $id');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete dive center: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// How many photos a delete of [centerIds] unlinks (issue #1744), for its
  /// confirmation.
  Future<int> getLinkedPhotoCount(List<String> centerIds) =>
      DiveCenterMediaRepository().countForDiveCenters(centerIds);

  /// How many dives a delete of [centerIds] would leave without a center.
  /// stats-scope-exempt: the delete clears every dive, excluded and planned
  /// ones included, so the confirmation counts them all.
  Future<int> getLinkedDiveCount(List<String> centerIds) async {
    if (centerIds.isEmpty) return 0;
    final count = _db.dives.id.count();
    final query = _db.selectOnly(_db.dives)
      ..addColumns([count])
      ..where(_db.dives.diveCenterId.isIn(centerIds));
    return await query.map((row) => row.read(count)).getSingle() ?? 0;
  }

  /// Dive count per center id, counted in SQL so any number of centers costs
  /// one read. A center with no counted dives is absent from the map.
  /// [centerIds] narrows the count to those centers.
  Future<Map<String, int>> getDiveCountsByCenter({
    List<String>? centerIds,
  }) async {
    if (centerIds != null && centerIds.isEmpty) return const {};
    try {
      final onlyIds = centerIds == null
          ? ''
          : ' AND dive_center_id IN '
                '(${List.filled(centerIds.length, '?').join(', ')})';
      final rows = await _db
          .customSelect(
            '''
      SELECT dive_center_id, COUNT(*) AS count
      FROM dives
      WHERE dive_center_id IS NOT NULL${DiveStatsScope.and(alias: 'dives')}$onlyIds
      GROUP BY dive_center_id
    ''',
            variables: [...?centerIds?.map(Variable.withString)],
            readsFrom: {_db.dives},
          )
          .get();
      return {
        for (final row in rows)
          row.read<String>('dive_center_id'): row.read<int>('count'),
      };
    } catch (e, stackTrace) {
      _log.error(
        'Failed to count dives per center',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The newest real dive logged with [centerId], skipping planned dives
  /// and [excludingDiveId] (the dive being edited), for the "last time
  /// here" card (issue #2075). Null when the diver has no other dive there.
  /// stats-scope-exempt: a displayed lookup, not a statistic; a dive the
  /// diver excluded from their numbers still tells them what they wore.
  Future<String?> latestDiveIdAtCenter(
    String centerId, {
    String? excludingDiveId,
  }) async {
    final rows = await _db
        .customSelect(
          '''
      SELECT id FROM dives
      WHERE dive_center_id = ?
        AND is_planned = 0
        AND (? IS NULL OR id <> ?)
      ORDER BY dive_date_time DESC, id DESC
      LIMIT 1
    ''',
          variables: [
            Variable.withString(centerId),
            Variable<String>(excludingDiveId),
            Variable<String>(excludingDiveId),
          ],
        )
        .get();
    return rows.isEmpty ? null : rows.single.read<String>('id');
  }

  /// Get all unique countries
  Future<List<String>> getCountries({String? diverId}) async {
    final diverFilter = diverId != null ? 'AND diver_id = ?' : '';
    final variables = diverId != null
        ? [Variable.withString(diverId)]
        : <Variable<Object>>[];

    final results = await _db.customSelect('''
      SELECT DISTINCT country FROM dive_centers
      WHERE country IS NOT NULL AND country != ''
      $diverFilter
      ORDER BY country ASC
    ''', variables: variables).get();

    return results.map((row) => row.data['country'] as String).toList();
  }

  domain.DiveCenter _mapRowToDiveCenter(DiveCenter row) {
    return domain.DiveCenter(
      id: row.id,
      diverId: row.diverId,
      name: row.name,
      street: row.street,
      city: row.city,
      stateProvince: row.stateProvince,
      postalCode: row.postalCode,
      latitude: row.latitude,
      longitude: row.longitude,
      country: row.country,
      phone: row.phone,
      whatsapp: row.whatsapp,
      email: row.email,
      website: row.website,
      affiliations: _parseAffiliations(row.affiliations),
      affiliationNumbers: parseAffiliationNumbers(row.affiliationNumbers),
      rating: row.rating,
      notes: row.notes,
      fillOpensAt: row.fillOpensAt,
      fillClosesAt: row.fillClosesAt,
      openingHours: decodeOpeningHours(row.openingHours),
      isPermanentlyClosed: row.isPermanentlyClosed,
      logo: row.logo,
      stampSvg: row.stampSvg,
      pricesAsOf: _utcOrNull(row.pricesAsOf),
      createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
    );
  }

  static DateTime? _utcOrNull(int? ms) =>
      ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);

  domain.DiveCenter _mapCustomRowToDiveCenter(QueryRow row) {
    return domain.DiveCenter(
      id: row.data['id'] as String,
      name: row.data['name'] as String,
      street: row.data['street'] as String?,
      city: row.data['city'] as String?,
      stateProvince: row.data['state_province'] as String?,
      postalCode: row.data['postal_code'] as String?,
      latitude: (row.data['latitude'] as num?)?.toDouble(),
      longitude: (row.data['longitude'] as num?)?.toDouble(),
      country: row.data['country'] as String?,
      phone: row.data['phone'] as String?,
      whatsapp: row.data['whatsapp'] as String?,
      email: row.data['email'] as String?,
      website: row.data['website'] as String?,
      affiliations: _parseAffiliations(row.data['affiliations'] as String?),
      affiliationNumbers: parseAffiliationNumbers(
        row.data['affiliation_numbers'] as String?,
      ),
      rating: (row.data['rating'] as num?)?.toDouble(),
      notes: (row.data['notes'] as String?) ?? '',
      fillOpensAt: row.data['fill_opens_at'] as int?,
      fillClosesAt: row.data['fill_closes_at'] as int?,
      openingHours: decodeOpeningHours(row.data['opening_hours'] as String?),
      isPermanentlyClosed:
          (row.data['is_permanently_closed'] as int? ?? 0) == 1,
      logo: row.data['logo'] as Uint8List?,
      stampSvg: row.data['stamp_svg'] as String?,
      pricesAsOf: _utcOrNull(row.data['prices_as_of'] as int?),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row.data['created_at'] as int,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        row.data['updated_at'] as int,
      ),
    );
  }

  /// [center]'s affiliation numbers as every save stores them: cleaned, and
  /// without one whose affiliation is gone (issue #5661).
  static String? _storedNumbers(domain.DiveCenter center) =>
      encodeAffiliationNumbers(
        cleanAffiliationNumbers(center.affiliationNumbers, center.affiliations),
      );

  List<String> _parseAffiliations(String? affiliationsStr) {
    if (affiliationsStr == null || affiliationsStr.isEmpty) {
      return [];
    }
    return affiliationsStr
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }
}
