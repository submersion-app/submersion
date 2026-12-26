import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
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

  /// How long an album that was read before may fail, past its poll
  /// interval, until its rows count as unreadable here: a NAS that is off
  /// for a weekend must not have every shared photo change albums.
  static const Duration unreadableAfter = Duration(days: 2);

  /// How far a sync must postdate a row for the row's subscription to have
  /// arrived with it. Covers two devices' clocks being apart.
  static const Duration _syncSlack = Duration(hours: 1);

  /// The manifest rows whose URL names an item of [link]'s NAS, except the
  /// rows of [excludeSubscriptionId]. With [items], only those showing one
  /// of them (as [synologyNasItemIdentity] names it).
  ///
  /// A row's owner is [CrossAlbumOwner.unknown] when this device has neither
  /// its subscription nor a tombstone of it, as
  /// `MediaRepository.getDetachedManifestEntriesByUrl` treats it, but only
  /// until a sync finished after the row was last written: the subscription
  /// would have come with it. After that it was deleted and its tombstone
  /// has been cleared, which sync does after a month, so the owner is
  /// [CrossAlbumOwner.gone]. So it is on a device that does not sync, where
  /// nothing can still arrive: restoring a backup clears the tombstones.
  ///
  /// A row that shows its photo through another album's share
  /// (`planSynologyRestores`) is only as good as that share. Where it cannot
  /// be read the owner is [CrossAlbumOwner.cutOff], whatever became of the
  /// row's own album; else a polled album's row does as the lending album
  /// does, live or paused. [link] is being read, so it counts as live. A
  /// share no subscription has says nothing: the row's own album marks it
  /// missing at its next poll.
  Future<List<CrossAlbumRow>> otherAlbumsOf(
    SynologyShareLink link, {
    required String excludeSubscriptionId,
    Set<String>? items,
  }) async {
    if (items != null && items.isEmpty) return const [];
    final db = _database();
    final rows = await _rowsOf(
      db,
      link,
      (t) =>
          t.subscriptionId.isNull() |
          t.subscriptionId.equals(excludeSubscriptionId).not(),
      items: items,
    );
    if (rows.isEmpty) return const [];
    final albums = await db.select(db.mediaSubscriptions).get();
    final owners = {
      for (final s in albums)
        s.id: s.isActive ? CrossAlbumOwner.live : CrossAlbumOwner.paused,
    };
    for (final (:id, url: _, :state, :interval) in await _pollStates(db)) {
      if (owners[id] == CrossAlbumOwner.live &&
          _isUnreadable(state, interval)) {
        owners[id] = CrossAlbumOwner.unreadable;
      }
    }
    final codes = <String, String>{};
    final shares = <String, CrossAlbumOwner>{};
    for (final s in albums) {
      final share = SynologyShareLink.tryParseShareUrl(s.manifestUrl);
      if (share == null || share.nasKey != link.nasKey) continue;
      codes[s.id] = share.code;
      // Two subscriptions of one share: the one that does best, which is the
      // order the owners are declared in.
      final state = owners[s.id]!;
      final other = shares[share.code];
      if (other == null || state.index < other.index) {
        shares[share.code] = state;
      }
    }
    shares[link.code] = CrossAlbumOwner.live;
    final deleted = {
      for (final d in await (db.select(
        db.deletionLog,
      )..where((t) => t.entityType.equals('mediaSubscriptions'))).get())
        d.recordId,
    };
    final (:syncs, :syncedAt) = await _syncState(db);
    CrossAlbumOwner ownerOf(MediaItem m) {
      final id = m.subscriptionId;
      if (id == null) return CrossAlbumOwner.gone;
      final known = owners[id];
      if (known != null) return known;
      if (deleted.contains(id) || !syncs) return CrossAlbumOwner.gone;
      return syncedAt != null && syncedAt.isAfter(m.updatedAt.add(_syncSlack))
          ? CrossAlbumOwner.gone
          : CrossAlbumOwner.unknown;
    }

    return [
      for (final m in rows)
        (
          row: m,
          owner: _throughShare(ownerOf(m), m, codes[m.subscriptionId], shares),
        ),
    ];
  }

  /// [owner], unless its row [m] shows its photo through another share than
  /// its album's [ownCode]: then how that one does, per [shares].
  static CrossAlbumOwner _throughShare(
    CrossAlbumOwner owner,
    MediaItem m,
    String? ownCode,
    Map<String, CrossAlbumOwner> shares,
  ) {
    if (owner == CrossAlbumOwner.unknown) return owner;
    final code = synologyShareCodeOf(m);
    if (code == null || code == ownCode) return owner;
    final share = shares[code];
    if (share == CrossAlbumOwner.unreadable) return CrossAlbumOwner.cutOff;
    final isPolled =
        owner == CrossAlbumOwner.live || owner == CrossAlbumOwner.unreadable;
    return isPolled ? share ?? owner : owner;
  }

  /// The rows of the active subscriptions on [link]'s NAS, [link]'s own
  /// album included: what the cross-album merge looks at.
  Future<List<MediaItem>> liveAlbumsOf(SynologyShareLink link) {
    final db = _database();
    final live = db.selectOnly(db.mediaSubscriptions)
      ..addColumns([db.mediaSubscriptions.id])
      ..where(db.mediaSubscriptions.isActive.equals(true));
    return _rowsOf(db, link, (t) => t.subscriptionId.isInQuery(live));
  }

  /// The share codes of the albums whose last poll on this device worked. An
  /// album not polled here yet is not among them: nothing says it can be read.
  Future<Set<String>> readableShares() async => {
    for (final (id: _, :url, :state, interval: _) in await _pollStates(
      _database(),
    ))
      if (state.lastPolledAt != null && state.lastError == null)
        ?SynologyShareLink.tryParseShareUrl(url)?.code,
  };

  /// Each of [diveIds]' diver, null for a dive without one; a dive that is
  /// gone is absent. Only the two columns: a dive's profile is large.
  Future<Map<String, String?>> diversOf(Set<String> diveIds) async {
    final db = _database();
    final out = <String, String?>{};
    for (final chunk in seriesIdChunks(diveIds.toList())) {
      final rows =
          await (db.selectOnly(db.dives)
                ..addColumns([db.dives.id, db.dives.diverId])
                ..where(db.dives.id.isIn(chunk)))
              .get();
      for (final r in rows) {
        out[r.read(db.dives.id)!] = r.read(db.dives.diverId);
      }
    }
    return out;
  }

  Future<List<MediaItem>> _rowsOf(
    AppDatabase db,
    SynologyShareLink link,
    Expression<bool> Function($MediaTable t) where, {
    Set<String>? items,
  }) async {
    final rows =
        await (db.select(db.media)..where(
              (t) =>
                  t.sourceType.equals('manifestEntry') &
                  link.apiUrlPrefixes
                      .map<Expression<bool>>((p) => t.url.like('$p?%'))
                      .reduce((a, b) => a | b) &
                  where(t),
            ))
            .get();
    bool wanted(MediaData r) {
      final url = r.url;
      final uri = url == null ? null : Uri.tryParse(url);
      if (url == null || uri == null) return false;
      final share = SynologyShareLink.tryParseApiUri(uri);
      if (share?.nasKey != link.nasKey) return false;
      final item = synologyNasItemIdentity(url);
      return item != null && (items == null || items.contains(item));
    }

    return withOwners(db, [
      for (final r in rows)
        if (wanted(r)) mediaItemFromRow(r, null),
    ]);
  }

  Future<
    List<
      ({String id, String url, MediaSubscriptionStateData state, int interval})
    >
  >
  _pollStates(AppDatabase db) async {
    final rows = await db.select(db.mediaSubscriptionState).join([
      innerJoin(
        db.mediaSubscriptions,
        db.mediaSubscriptions.id.equalsExp(
          db.mediaSubscriptionState.subscriptionId,
        ),
      ),
    ]).get();
    return [
      for (final r in rows)
        (
          id: r.readTable(db.mediaSubscriptions).id,
          url: r.readTable(db.mediaSubscriptions).manifestUrl,
          state: r.readTable(db.mediaSubscriptionState),
          interval: r.readTable(db.mediaSubscriptions).pollIntervalSeconds,
        ),
    ];
  }

  static bool _isUnreadable(MediaSubscriptionStateData state, int interval) {
    final failedAt = state.lastErrorAt;
    if (state.lastError == null || failedAt == null) return false;
    final readAt = state.lastPolledAt;
    if (readAt == null) return true;
    return failedAt - readAt >
        Duration(seconds: interval).inMilliseconds +
            unreadableAfter.inMilliseconds;
  }

  /// Whether this device syncs, or did since the last restore, and when it
  /// last finished one.
  static Future<({bool syncs, DateTime? syncedAt})> _syncState(
    AppDatabase db,
  ) async {
    final newest = db.syncMetadata.lastSyncTimestamp.max();
    final provider = db.syncMetadata.syncProvider.max();
    final row = await (db.selectOnly(
      db.syncMetadata,
    )..addColumns([newest, provider])).getSingle();
    final at = row.read(newest);
    return (
      syncs: at != null || row.read(provider) != null,
      syncedAt: at == null ? null : DateTime.fromMillisecondsSinceEpoch(at),
    );
  }
}
