import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/trip_site_wish_identity.dart';
import 'package:submersion/core/services/logger_service.dart';

/// Which wish each id stood for that this device dropped when it settled two
/// copies of one wish: the dropped id to the wish's shared id
/// (`tripSiteWishId`).
///
/// A version from before the shared id logs a removal under the id of its own
/// row alone. When that copy lost here, nothing else says which wish the id
/// was, so without this the removal would find nothing and the wish would go
/// back to every device. An id always stands for the same wish, so an entry
/// never goes stale; only ids from such versions are kept.
///
/// A removal of an id this device never held a row for stays unknown: the
/// tombstone names no trip or site.
///
/// Lives in the `settings` value [replacedWishIdsSettingsKey]. The marks in
/// `sync_records` would not do: a sync that went well clears them.
class ReplacedWishIds {
  const ReplacedWishIds(this._db);

  static final _log = LoggerService.forClass(ReplacedWishIds);

  final AppDatabase _db;

  Future<Map<String, String>> load() async {
    final row =
        await (_db.select(_db.settings)
              ..where((t) => t.key.equals(replacedWishIdsSettingsKey)))
            .getSingleOrNull();
    final value = row?.value;
    if (value == null) return const {};
    try {
      return Map<String, String>.from(jsonDecode(value) as Map);
    } on Object catch (e, stackTrace) {
      _log.warning(
        'Unreadable replaced wish ids dropped',
        error: e,
        stackTrace: stackTrace,
      );
      return const {};
    }
  }

  /// Keeps [sharedIds], each dropped id to its wish's shared id.
  Future<void> add(Map<String, String> sharedIds) async {
    if (sharedIds.isEmpty) return;
    final known = await load();
    if (sharedIds.keys.every(known.containsKey)) return;
    await _db
        .into(_db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion.insert(
            key: replacedWishIdsSettingsKey,
            value: Value(jsonEncode({...known, ...sharedIds})),
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ),
        );
  }
}
