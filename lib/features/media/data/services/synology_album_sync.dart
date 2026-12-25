import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/parsers/manifest_entry.dart';
import 'package:submersion/features/media/data/repositories/manifest_subscription_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/synology_nas_rows.dart';
import 'package:submersion/features/media/data/services/synology_cross_album.dart';
import 'package:submersion/features/media/data/synology/synology_album_source.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

/// What the poll of one Synology album does with the other albums of its
/// NAS (issue #5983), so a photo several of them list is held once.
class SynologyAlbumSync {
  SynologyAlbumSync({
    required this.mediaRepo,
    required this.subscriptions,
    required this.nasRows,
    this.mergeCopies,
  });

  final MediaRepository mediaRepo;
  final ManifestSubscriptionRepository subscriptions;
  final SynologyNasRows nasRows;

  /// Merges copies of one photo; how many it merged. Null merges nothing.
  final Future<int> Function(List<CrossAlbumCopy> pairs)? mergeCopies;

  final _log = LoggerService.forClass(SynologyAlbumSync);

  /// The share codes of the albums this device polls.
  Future<Set<String>> activeCodes() async => {
    for (final s in await subscriptions.listAllActive())
      ?SynologyShareLink.tryParseShareUrl(s.manifestUrl)?.code,
  };

  /// Looks after the rows of other albums that show their photo through
  /// [share] (see [restoreLostRows]); the album that owns such a row does
  /// not list the photo, so nobody else would.
  ///
  /// A row whose photo [entries] list no more ([_listedPhotos]) is marked
  /// missing; `dropped` says whether there were any. The others come back in
  /// `shown`, each with what the album says about its photo now under the
  /// row's own key, for the poll to write over the row as over its own.
  Future<({bool dropped, List<({MediaItem row, ManifestEntry entry})> shown})>
  reviewLentRows(
    String subscriptionId,
    SynologyShareLink share,
    List<ManifestEntry> entries,
  ) async {
    final listed = _listedPhotos(entries);
    final shown = <({MediaItem row, ManifestEntry entry})>[];
    var dropped = false;
    for (final (:row, :owner) in await nasRows.otherAlbumsOf(
      share,
      excludeSubscriptionId: subscriptionId,
    )) {
      if (row.isOrphaned || owner == CrossAlbumOwner.unknown) continue;
      if (synologyShareCodeOf(row) != share.code) continue;
      final entry = listed(row);
      if (entry == null) {
        await mediaRepo.markOrphaned(row.id, true);
        dropped = true;
        continue;
      }
      final key = row.entryKey;
      if (key == null) continue;
      shown.add((row: row, entry: entry.withKey(key)));
    }
    return (dropped: dropped, shown: shown);
  }

  /// Finds the entry of [entries] that shows a lent row's photo.
  ///
  /// By item first. An unchanged URL is the photo it was at the last poll:
  /// such a row keeps its old key when its capture time is corrected, so
  /// after a rename neither key nor name would tell. Where the item is
  /// gone, or its id names another photo now, the NAS may have indexed the
  /// file again under a new id, as an album's own rows are matched: same
  /// capture time and size, and here the name must agree too, since the
  /// shots of an uncompressed burst share both.
  static ManifestEntry? Function(MediaItem row) _listedPhotos(
    List<ManifestEntry> entries,
  ) {
    final byItem = {
      for (final e in entries) ?synologyNasItemIdentity(e.url): e,
    };
    final byFile = <String, List<ManifestEntry>>{};
    for (final e in entries) {
      final file = synologyFileKeyOf(e.entryKey);
      if (file != null) (byFile[file] ??= []).add(e);
    }
    return (row) {
      final entry = byItem[synologyItemOf(row)];
      if (entry != null &&
          (entry.url == row.url || !synologyEntryDisagrees(row, entry))) {
        return entry;
      }
      return byFile[synologyFileKeyOf(row.entryKey)]
          ?.where((e) => !synologyFactsDisagree(row, e))
          .firstOrNull;
    };
  }

  /// Splits [entries], what the album does not hold yet: the rows it took
  /// over from other albums, as they are now, and what is left to import. A
  /// photo another album holds is in neither.
  Future<
    ({
      List<ManifestEntry> fresh,
      List<({MediaItem row, ManifestEntry entry})> taken,
    })
  >
  claim(
    String subscriptionId,
    SynologyShareLink share,
    List<ManifestEntry> entries, {
    required String? diverId,
  }) async {
    if (entries.isEmpty) return (fresh: entries, taken: _none);
    // Another diver's row of a shared photo is theirs (several divers in
    // one logbook): this album neither leaves the photo to it nor takes it.
    final others = await sameDiverRows(
      await nasRows.otherAlbumsOf(
        share,
        excludeSubscriptionId: subscriptionId,
        items: synologyItemsOf(entries),
      ),
      diverId,
      nasRows.diversOf,
    );
    final plan = planSynologyCrossAlbum(entries, others);
    final taken = await _takeOver(plan.takeOver, subscriptionId);
    if (taken.isNotEmpty || plan.heldElsewhere.isNotEmpty) {
      _log.info(
        'Polled $subscriptionId: took over ${taken.length} rows of other '
        'albums, ${plan.heldElsewhere.length} photos held by another album',
      );
    }
    return (fresh: plan.fresh, taken: taken);
  }

  /// Brings back rows of other albums that lost their photo and that
  /// [entries] still list, whichever diver's dive they are on: taken over
  /// where the album holds no row for the photo, else given its URL
  /// ([planSynologyRestores]). Run after the import, which may have used the
  /// photo for the active diver. Returns the rows taken over.
  Future<List<({MediaItem row, ManifestEntry entry})>> restoreLostRows(
    String subscriptionId,
    SynologyShareLink share,
    List<ManifestEntry> entries,
  ) async {
    try {
      final others = await nasRows.otherAlbumsOf(
        share,
        excludeSubscriptionId: subscriptionId,
        items: synologyItemsOf(entries),
      );
      if (others.isEmpty) return _none;
      final plan = planSynologyRestores(
        entries: entries,
        own: await mediaRepo.getAllBySubscription(subscriptionId),
        others: others,
        activeCodes: await activeCodes(),
      );
      for (final (:row, :entry) in plan.lend) {
        await showSynologyEntry(mediaRepo, row, entry);
      }
      final taken = await _takeOver(plan.takeOver, subscriptionId);
      if (taken.isNotEmpty || plan.lend.isNotEmpty) {
        _log.info(
          'Polled $subscriptionId: brought back '
          '${taken.length + plan.lend.length} rows other albums lost',
        );
      }
      return taken;
    } on Object catch (e, stack) {
      _log.warning(
        'Could not bring back rows other albums lost',
        error: e,
        stackTrace: stack,
      );
      return _none;
    }
  }

  /// Merges copies of one photo that several albums of [share]'s NAS hold.
  /// [subscriptionId] is the album being polled, read just now. A merge that
  /// fails costs only the merge.
  Future<void> mergeAcrossAlbums(
    String subscriptionId,
    SynologyShareLink share,
  ) async {
    final merge = mergeCopies;
    if (merge == null) return;
    try {
      final pairs = findSynologyCrossAlbumCopies(
        await nasRows.liveAlbumsOf(share),
        readable: {subscriptionId, ...await nasRows.readableAlbums()},
      );
      if (pairs.isEmpty) return;
      final merged = await merge(pairs);
      _log.info(
        'Merged $merged of ${pairs.length} copies held by several albums',
      );
    } on Object catch (e, stack) {
      _log.warning(
        'Could not merge copies held by several albums',
        error: e,
        stackTrace: stack,
      );
    }
  }

  Future<List<({MediaItem row, ManifestEntry entry})>> _takeOver(
    Map<String, ({MediaItem row, ManifestEntry entry})> rows,
    String subscriptionId,
  ) async {
    if (rows.isEmpty) return _none;
    await takeOverSynologyRows(mediaRepo, rows, subscriptionId);
    return [
      for (final row in await mediaRepo.getMediaByIds(rows.keys.toList()))
        (row: row, entry: rows[row.id]!.entry),
    ];
  }

  static const _none = <({MediaItem row, ManifestEntry entry})>[];
}
