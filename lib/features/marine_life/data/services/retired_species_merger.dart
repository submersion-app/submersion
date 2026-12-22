import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_fact_groups.dart';
import 'package:submersion/features/marine_life/data/services/species_revamp_rows.dart';

/// Folds each retired built-in species into the row that replaces it
/// (issue #4966): sightings, photo tags, expected species and the marine
/// life model's decided or named species move to the replacement, then the
/// retired row goes.
///
/// A dive keeps every sighting it had, so a dive logged against both twins
/// keeps two. A photo or site already tagged with the replacement drops its
/// retired tag instead, since a second tag of the same animal says nothing.
/// Every row it moves or drops is published, so the change reaches the
/// diver's other devices even before they upgrade.
class RetiredSpeciesMerger {
  RetiredSpeciesMerger(this._db, this._sync);

  final AppDatabase _db;
  final SyncRepository _sync;

  /// Merges every entry of [retired] (retired id to replacement id). With
  /// [keepEdited] a retired row the diver edited is left alone, references
  /// and all: the catalog upgrade never overwrites an edit. Returns whether
  /// anything changed.
  Future<bool> merge(
    Map<String, String> retired, {
    required bool keepEdited,
  }) async {
    var changed = false;
    for (final entry in retired.entries) {
      if (await _mergeOne(entry.key, entry.value, keepEdited: keepEdited)) {
        changed = true;
      }
    }
    return changed;
  }

  /// Folds each custom species in [twins] (custom id to built-in id) into
  /// the built-in row naming the same animal (issue #5274), whether or not
  /// the diver edited it. Unlike a retired row, the custom row synced to the
  /// diver's other devices, so its deletion is published. Returns whether
  /// anything changed.
  Future<bool> foldCustomTwins(Map<String, String> twins) async {
    var changed = false;
    for (final entry in twins.entries) {
      final custom = await _db
          .customSelect(
            'SELECT 1 FROM species WHERE id = ? AND is_built_in = 0',
            variables: [Variable.withString(entry.key)],
          )
          .getSingleOrNull();
      if (custom == null || !await _exists(entry.value)) continue;
      await _fold(entry.key, entry.value, publishDeletion: true);
      changed = true;
    }
    return changed;
  }

  Future<bool> _exists(String id) async =>
      await _db
          .customSelect(
            'SELECT 1 FROM species WHERE id = ?',
            variables: [Variable.withString(id)],
          )
          .getSingleOrNull() !=
      null;

  Future<bool> _mergeOne(
    String from,
    String to, {
    required bool keepEdited,
  }) async {
    final retiredRow = await _db
        .customSelect(
          'SELECT hlc FROM species WHERE id = ? AND is_built_in = 1',
          variables: [Variable.withString(from)],
        )
        .getSingleOrNull();
    if (retiredRow == null) return false;
    if (keepEdited && retiredRow.data['hlc'] != null) return false;
    if (!await _exists(to)) return false;
    await _fold(from, to, publishDeletion: false);
    return true;
  }

  /// Moves everything naming [from] to [to] and deletes [from], in one
  /// transaction. With [publishDeletion] the deletion reaches the diver's
  /// other devices.
  Future<void> _fold(
    String from,
    String to, {
    required bool publishDeletion,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      await _moveSightings(from, to, now);
      await _moveTags(
        'media_species',
        'mediaSpecies',
        'media_id',
        from,
        to,
        now,
        _carryMediaTag,
      );
      await _moveTags(
        'site_species',
        'siteSpecies',
        'site_id',
        from,
        to,
        now,
        _carryNotes,
      );
      await _moveIdentifications(from, to, now);
      // Covers and practice records (#5027) are keyed by species too, so they
      // move under the kept species' id; the delete below would cascade them.
      await moveSpeciesRevampRows(_db, _sync, from: from, to: to, now: now);
      // Nothing points at the row now, so no cascade takes diver data. A
      // retired row's deletion is not published: every device retires it at
      // its own upgrade, and one still on the old catalog must keep it for
      // its own sightings.
      await _db.customStatement('DELETE FROM species WHERE id = ?', [from]);
      await _db.customStatement(
        "DELETE FROM sync_records WHERE entity_type = 'species' "
        'AND record_id = ?',
        [from],
      );
      if (publishDeletion) {
        await _sync.logDeletion(entityType: 'species', recordId: from);
      }
    });
  }

  Future<List<String>> _ids(String sql, List<String> args) async {
    final rows = await _db
        .customSelect(sql, variables: [for (final a in args) Variable(a)])
        .get();
    return [for (final row in rows) row.data['id'] as String];
  }

  /// Set-based: one UPDATE and one pending mark for every sighting, so a
  /// diver with many sightings of a twin pays one write at the upgrade.
  Future<void> _moveSightings(String from, String to, int now) async {
    final ids = await _ids('SELECT id FROM sightings WHERE species_id = ?', [
      from,
    ]);
    if (ids.isEmpty) return;
    await _db.customStatement(
      'UPDATE sightings SET species_id = ?, hlc = ? WHERE species_id = ?',
      [to, await _sync.issueRowClock(), from],
    );
    await _sync.markRecordsPending(
      entityType: 'sightings',
      recordIds: ids,
      localUpdatedAt: now,
    );
  }

  /// Moves the [table] rows naming [from] to [to], or drops one whose
  /// [owner] (the photo or the site) already names [to], after [carry] has
  /// passed what the dropped row held onto the kept one. The drops are few
  /// (a photo or site tagged with both twins); the moves are set-based.
  Future<void> _moveTags(
    String table,
    String entityType,
    String owner,
    String from,
    String to,
    int now,
    Future<void> Function(String dropped, String kept, int now) carry,
  ) async {
    final rows = await _db
        .customSelect(
          'SELECT r.id AS id, (SELECT k.id FROM $table k '
          'WHERE k.$owner = r.$owner AND k.species_id = ? LIMIT 1) AS kept '
          'FROM $table r WHERE r.species_id = ?',
          variables: [Variable.withString(to), Variable.withString(from)],
        )
        .get();
    final moved = <String>[];
    for (final row in rows) {
      final id = row.data['id'] as String;
      final kept = row.data['kept'] as String?;
      if (kept == null) {
        moved.add(id);
        continue;
      }
      await carry(id, kept, now);
      await _db.customStatement('DELETE FROM $table WHERE id = ?', [id]);
      await _sync.logDeletion(entityType: entityType, recordId: id);
    }
    if (moved.isEmpty) return;
    await _db.customStatement(
      'UPDATE $table SET species_id = ?, hlc = ? WHERE species_id = ?',
      [to, await _sync.issueRowClock(), from],
    );
    await _sync.markRecordsPending(
      entityType: entityType,
      recordIds: moved,
      localUpdatedAt: now,
    );
  }

  /// What a dropped photo tag held passes to the kept one: the diver's own
  /// tag (unconfirmed NULL) confirms a kept tag the app applied, as
  /// confirming it by hand does, and its sighting link and notes fill a kept
  /// tag that has none.
  Future<void> _carryMediaTag(String dropped, String kept, int now) async {
    final rows = await _db
        .customSelect(
          'SELECT id, unconfirmed, sighting_id, notes FROM media_species '
          'WHERE id IN (?, ?)',
          variables: [Variable.withString(dropped), Variable.withString(kept)],
        )
        .get();
    Map<String, Object?> of(String id) =>
        rows.firstWhere((r) => r.data['id'] == id).data;
    final from = of(dropped);
    final into = of(kept);
    bool blank(Object? v) => v == null || (v as String).trim().isEmpty;
    final sets = <String>[];
    final args = <Object?>[];
    if (from['unconfirmed'] != 1 && into['unconfirmed'] == 1) {
      sets.add(
        'unconfirmed = NULL, created_sighting = NULL, created_species = NULL',
      );
    }
    if (into['sighting_id'] == null && from['sighting_id'] != null) {
      sets.add('sighting_id = ?');
      args.add(from['sighting_id']);
    }
    if (blank(into['notes']) && !blank(from['notes'])) {
      sets.add('notes = ?');
      args.add(from['notes']);
    }
    if (sets.isEmpty) return;
    await _db.customStatement(
      'UPDATE media_species SET ${sets.join(', ')} WHERE id = ?',
      [...args, kept],
    );
    await _sync.markRecordPending(
      entityType: 'mediaSpecies',
      recordId: kept,
      localUpdatedAt: now,
    );
  }

  /// A dropped expected-species entry's notes pass to a kept entry that has
  /// none (blank or only spaces, as for a photo tag).
  Future<void> _carryNotes(String dropped, String kept, int now) async {
    final rows = await _db
        .customSelect(
          'SELECT id, notes FROM site_species WHERE id IN (?, ?)',
          variables: [Variable.withString(dropped), Variable.withString(kept)],
        )
        .get();
    String notesOf(String id) =>
        (rows.firstWhere((r) => r.data['id'] == id).data['notes'] as String?) ??
        '';
    final notes = notesOf(dropped);
    if (notes.trim().isEmpty || notesOf(kept).trim().isNotEmpty) return;
    await _db.customStatement(
      'UPDATE site_species SET notes = ? WHERE id = ?',
      [notes, kept],
    );
    await _sync.markRecordPending(
      entityType: 'siteSpecies',
      recordId: kept,
      localUpdatedAt: now,
    );
  }

  /// The decided and the named (claimed) species are the diver's decision,
  /// so the move stamps the decision clock, as a decision made here does.
  Future<void> _moveIdentifications(String from, String to, int now) async {
    final ids = <String>{};
    for (final column in ['decided_species_id', 'claimed_species_id']) {
      ids.addAll(
        await _ids('SELECT id FROM media_identifications WHERE $column = ?', [
          from,
        ]),
      );
      await _db.customStatement(
        'UPDATE media_identifications SET $column = ? WHERE $column = ?',
        [to, from],
      );
    }
    await _sync.markFactsPendingForAll(
      entityType: 'mediaIdentifications',
      recordIds: ids.toList(),
      localUpdatedAt: now,
      group: SyncFactGroups.identificationDecision,
    );
  }
}
