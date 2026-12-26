import 'package:clock/clock.dart';
import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/marine_life/data/species_photo_scope_sql.dart';
import 'package:submersion/features/marine_life/domain/entities/species_cover.dart';
import 'package:submersion/features/marine_life/domain/species_revamp_ids.dart';

/// The covers divers chose for species (issue #5027). Rows are keyed by
/// [speciesCoverId] and never deleted here: removing a cover nulls its
/// media, so a later choice never races a tombstone. Only undoing a change
/// deletes one, and the next choice clears that deletion.
class SpeciesCoverRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _log = LoggerService.forClass(SpeciesCoverRepository);

  static const entityType = 'speciesCovers';

  Stream<void> watchChanges() =>
      _db.tableUpdates(TableUpdateQuery.onAllTables([_db.speciesCovers]));

  /// [diverId]'s covers by species id. A removed cover is absent.
  Future<Map<String, SpeciesCover>> coversFor(String diverId) async {
    final rows = await (_db.select(
      _db.speciesCovers,
    )..where((t) => t.diverId.equals(diverId) & t.mediaId.isNotNull())).get();
    return {
      for (final r in rows)
        r.speciesId: SpeciesCover(
          speciesId: r.speciesId,
          mediaId: r.mediaId!,
          identificationId: r.identificationId,
        ),
    };
  }

  /// The stored covers among [ids], a cleared one included, by id.
  Future<Map<String, SpeciesCoverRecord>> recordsByIds(List<String> ids) async {
    final covers = _db.speciesCovers;
    final species = _db.species;
    final records = <String, SpeciesCoverRecord>{};
    for (final chunk in seriesIdChunks(ids)) {
      final rows = await (_db.select(covers).join([
        innerJoin(species, species.id.equalsExp(covers.speciesId)),
      ])..where(covers.id.isIn(chunk))).get();
      for (final row in rows) {
        final cover = row.readTable(covers);
        records[cover.id] = SpeciesCoverRecord(
          id: cover.id,
          diverId: cover.diverId,
          speciesId: cover.speciesId,
          speciesName: row.readTable(species).commonName,
          mediaId: cover.mediaId,
          identificationId: cover.identificationId,
        );
      }
    }
    return records;
  }

  /// Whether [mediaId] is a photo of [speciesId] that [diverId]'s species
  /// pages would show as its cover: tagged with the species and in scope.
  Future<bool> mayStandFor({
    required String diverId,
    required String speciesId,
    required String mediaId,
  }) async {
    final row = await _db
        .customSelect(
          '''
      SELECT 1 FROM media m
      JOIN media_species ms ON ms.media_id = m.id AND ms.species_id = ?
      WHERE m.id = ? AND m.file_type = 'photo' AND $speciesPhotoInScopeSql
      LIMIT 1
    ''',
          variables: [
            for (final value in [speciesId, mediaId, diverId, diverId])
              Variable.withString(value),
          ],
        )
        .getSingleOrNull();
    return row != null;
  }

  /// Makes [mediaId] (cropped to [identificationId] when given) the cover.
  Future<void> setCover({
    required String diverId,
    required String speciesId,
    required String mediaId,
    String? identificationId,
  }) => _write(diverId, speciesId, mediaId, identificationId);

  /// [setCover] for a choice made from a list, where the diver saw
  /// [replacing] as the cover, or none. Throws a
  /// [SpeciesCoverChangedException] and writes nothing when the species has
  /// got another one since.
  Future<void> replaceCover({
    required String diverId,
    required String speciesId,
    required String mediaId,
    required SpeciesCover? replacing,
  }) => _write(
    diverId,
    speciesId,
    mediaId,
    null,
    check: () => ensureNotReplaced(
      diverId: diverId,
      speciesId: speciesId,
      seen: replacing,
    ),
  );

  /// Throws a [SpeciesCoverChangedException] when the species has another
  /// cover than [seen]. One cleared since leaves nothing to lose.
  Future<void> ensureNotReplaced({
    required String diverId,
    required String speciesId,
    required SpeciesCover? seen,
  }) async {
    final id = speciesCoverId(diverId, speciesId);
    final now = (await recordsByIds([id]))[id];
    final mediaId = now?.mediaId;
    if (mediaId == null) return;
    final cover = SpeciesCover(
      speciesId: speciesId,
      mediaId: mediaId,
      identificationId: now?.identificationId,
    );
    if (cover != seen) throw SpeciesCoverChangedException(speciesId);
  }

  /// Removes the cover; the species falls back to its best crop.
  Future<void> clearCover({
    required String diverId,
    required String speciesId,
  }) => _write(diverId, speciesId, null, null);

  /// The latest write, which the next waits on: two quick cover choices
  /// land in the order they were made.
  Future<void> _lastWrite = Future<void>.value();

  Future<void> _write(
    String diverId,
    String speciesId,
    String? mediaId,
    String? identificationId, {
    Future<void> Function()? check,
  }) {
    // The check and the write are one transaction, so nothing lands between
    // them. It starts here, not around the wait: holding the database while
    // an earlier write needs it would stop both.
    final next = _lastWrite.then(
      (_) => check == null
          ? _writeNow(diverId, speciesId, mediaId, identificationId)
          : _db.transaction(() async {
              await check();
              await _writeNow(diverId, speciesId, mediaId, identificationId);
            }),
    );
    _lastWrite = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<void> _writeNow(
    String diverId,
    String speciesId,
    String? mediaId,
    String? identificationId,
  ) async {
    try {
      final now = clock.now().millisecondsSinceEpoch;
      final id = speciesCoverId(diverId, speciesId);
      final existing = await (_db.select(
        _db.speciesCovers,
      )..where((t) => t.id.equals(id))).getSingleOrNull();
      if (existing == null && mediaId == null) return;
      if (existing == null) {
        // The id is derived, so a row a revert took away comes back under
        // the id its deletion names, which would take it off other devices.
        await _syncRepository.removeDeletion(
          entityType: entityType,
          recordId: id,
        );
      }
      await _db
          .into(_db.speciesCovers)
          .insertOnConflictUpdate(
            SpeciesCoversCompanion(
              id: Value(id),
              diverId: Value(diverId),
              speciesId: Value(speciesId),
              mediaId: Value(mediaId),
              identificationId: Value(identificationId),
              createdAt: Value(existing?.createdAt ?? now),
              updatedAt: Value(now),
            ),
          );
      await _syncRepository.markRecordPending(
        entityType: entityType,
        recordId: id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to ${mediaId == null ? 'remove' : 'set'} a species cover',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }
}
