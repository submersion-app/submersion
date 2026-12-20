import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/media/data/repositories/media_row_mapper.dart';
import 'package:submersion/features/media/data/services/synology_cross_album.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

/// Reads the manifest rows of the other albums on a Synology NAS (issue
/// #5983), each with who owns it as far as this device knows.
class SynologyNasRows {
  SynologyNasRows({AppDatabase Function()? database})
    : _database = database ?? (() => DatabaseService.instance.database);

  final AppDatabase Function() _database;

  /// The manifest rows whose URL names an item of [link]'s NAS, except the
  /// rows of [excludeSubscriptionId].
  ///
  /// A row's owner is [CrossAlbumOwner.live] when this device has its
  /// subscription and it is active, [CrossAlbumOwner.gone] when it has
  /// none, a tombstone says it was deleted, or it is paused (a paused album
  /// is not polled, so it must not keep a photo from an album that is), and
  /// [CrossAlbumOwner.unknown] otherwise: a
  /// subscription that has not synced here yet, as
  /// `MediaRepository.getDetachedManifestEntriesByUrl` treats it.
  Future<List<CrossAlbumRow>> otherAlbumsOf(
    SynologyShareLink link, {
    required String excludeSubscriptionId,
  }) async {
    final db = _database();
    final prefix = link.apiUrlPrefix;
    final rows =
        await (db.select(db.media)..where(
              (t) =>
                  t.sourceType.equals('manifestEntry') &
                  t.url.like('$prefix?%') &
                  (t.subscriptionId.isNull() |
                      t.subscriptionId.equals(excludeSubscriptionId).not()),
            ))
            .get();
    if (rows.isEmpty) return const [];
    final known = await db.select(db.mediaSubscriptions).get();
    final live = {
      for (final s in known)
        if (s.isActive) s.id,
    };
    final paused = {
      for (final s in known)
        if (!s.isActive) s.id,
    };
    final deleted = {
      for (final d in await (db.select(
        db.deletionLog,
      )..where((t) => t.entityType.equals('mediaSubscriptions'))).get())
        d.recordId,
    };
    final nasPrefix = 'synology-nas|${link.nasKey}|';
    final items = await withOwners(db, [
      for (final r in rows)
        if (r.url != null &&
            (synologyNasItemIdentity(r.url!)?.startsWith(nasPrefix) ?? false))
          mediaItemFromRow(r, null),
    ]);
    return [
      for (final MediaItem m in items)
        (
          row: m,
          owner: _ownerOf(m.subscriptionId, live, {...deleted, ...paused}),
        ),
    ];
  }

  /// The rows of the active subscriptions on [link]'s NAS, [link]'s own
  /// album included: what the cross-album merge looks at.
  Future<List<MediaItem>> liveAlbumsOf(SynologyShareLink link) async {
    final db = _database();
    final prefix = link.apiUrlPrefix;
    final live = db.selectOnly(db.mediaSubscriptions)
      ..addColumns([db.mediaSubscriptions.id])
      ..where(db.mediaSubscriptions.isActive.equals(true));
    final rows =
        await (db.select(db.media)..where(
              (t) =>
                  t.sourceType.equals('manifestEntry') &
                  t.url.like('$prefix?%') &
                  t.subscriptionId.isInQuery(live),
            ))
            .get();
    final nasPrefix = 'synology-nas|${link.nasKey}|';
    return withOwners(db, [
      for (final r in rows)
        if (r.url != null &&
            (synologyNasItemIdentity(r.url!)?.startsWith(nasPrefix) ?? false))
          mediaItemFromRow(r, null),
    ]);
  }

  static CrossAlbumOwner _ownerOf(
    String? subscriptionId,
    Set<String> live,
    Set<String> deleted,
  ) {
    if (subscriptionId == null) return CrossAlbumOwner.gone;
    if (live.contains(subscriptionId)) return CrossAlbumOwner.live;
    if (deleted.contains(subscriptionId)) return CrossAlbumOwner.gone;
    return CrossAlbumOwner.unknown;
  }
}
