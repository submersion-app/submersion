import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/database/database.dart';

/// Namespace for the ids a rewrite mints. Frozen: every device must derive
/// the same id for the same row, so changing it would fork every rewritten
/// row in a synced fleet into one copy per device.
const String kRewriteRowNamespace = '6febea54-2d8c-4fb9-8fb2-c1844de93087';

/// How far along a seed's chain [RewriteRowIds.next] walks before it gives
/// up and mints a random id, which converges no worse than before.
const int _maxSteps = 256;

/// Mints the ids of rows a rewrite (a computer re-parse) deletes and writes
/// again: a profile series, a cylinder's pressure series, a gas switch, a
/// cylinder the parse gained.
///
/// Two devices that re-parse the same dive before they sync each deleted the
/// old rows and wrote new ones under random ids, so the merge kept both
/// copies: two live profiles, doubled switches, two pressure traces, two of
/// a gained cylinder. Here the id is derived from a seed naming the row
/// (dive, source, cylinder, moment), so both devices write the same id and
/// the merge resolves the two copies by clock into one.
///
/// A derived id can be deleted, and its tombstone outlives it: a peer
/// applying the tombstone would delete a new row written at that id. So the
/// id walks a chain derived from the seed, past every id a row or a
/// tombstone of the same type already holds, as `nextGearRemintId` walks.
/// Every device holding the same rows and tombstones walks to the same id.
/// Devices whose tombstones differ (one re-parsed twice before syncing) can
/// still mint different ids, which leaves two copies, as before.
class RewriteRowIds {
  final AppDatabase _db;

  /// Ids this minter handed out, for rows a caller inserts in one batch
  /// after minting them all.
  final Set<String> _claimed = {};

  RewriteRowIds(this._db);

  /// The id for the row [seed] names in [table] (its SQL name), whose sync
  /// entity type is [entityType]. The seed must name the dive, so no two
  /// dives share an id.
  Future<String> next({
    required String entityType,
    required String table,
    required String seed,
  }) async {
    var id = _derive(entityType, seed);
    for (var step = 0; step < _maxSteps; step++) {
      if (!_claimed.contains(id) && !await _taken(entityType, table, id)) {
        _claimed.add(id);
        return id;
      }
      id = _derive(entityType, id);
    }
    final fallback = const Uuid().v4();
    _claimed.add(fallback);
    return fallback;
  }

  static String _derive(String entityType, String name) => const Uuid().v5(
    kRewriteRowNamespace,
    'submersion:rewrite:$entityType:$name',
  );

  Future<bool> _taken(String entityType, String table, String id) async {
    final row = await _db
        .customSelect(
          'SELECT EXISTS (SELECT 1 FROM $table WHERE id = ?1) '
          'OR EXISTS (SELECT 1 FROM deletion_log '
          'WHERE entity_type = ?2 AND record_id = ?1) AS taken',
          variables: [Variable<String>(id), Variable<String>(entityType)],
        )
        .getSingle();
    return row.read<bool>('taken');
  }
}
