import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/core/services/media_store/store_keys.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/library_photo_check.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/data/library_full_copies_repository.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/features/media_store/data/thumbnail_generator.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';
import 'package:submersion/features/media_store/domain/media_backup_status.dart';

/// What came of a removal.
enum _Outcome {
  /// This item's full copy is gone, or is another item's from here on.
  removed,

  /// It no longer applies, and nothing more was removed.
  dropped,

  /// It has a thumbnail to send first, which must not go over cellular.
  waiting,

  /// A sync, a restore or a change of the store came in between, so what it
  /// went by may be out of date: to be done again from the start.
  disturbed,
  notFound(CopyKept.notFound),
  noAccess(CopyKept.noAccess),
  changed(CopyKept.changed);

  const _Outcome([this.kept]);

  /// Why the copy stayed, where that is worth telling.
  final CopyKept? kept;
}

/// Drains [kRemovalDirection] entries: deletes the full copy of a photo
/// library item that is to keep only its thumbnail (issue #5815).
///
/// The copy it deletes may be the only other one there is, so every
/// question is asked here, at the last moment, and any answer short of a
/// clear yes keeps the copy: no sync or restore is changing what this device
/// knows, the switch is still on and the user's agreement
/// stands, the copy is the one that was queued, this exact photo is in this
/// device's library, the thumbnail is in the store, and no other item needs
/// that copy.
///
/// Never touches the photo library itself.
class FullCopyRemovalProcessor {
  FullCopyRemovalProcessor({
    required MediaTransferQueueRepository queue,
    required MediaObjectStore store,
    required String storeId,
    required MediaRepository mediaRepository,
    required LibraryFullCopiesRepository copies,
    required ThumbnailGenerator thumbnails,
    required LibraryThumbnailRuleReader rule,
    required Future<LibraryPresence> Function(
      MediaItem item,
      LibraryThumbnailRule rule,
    )
    presence,
    required Future<bool> Function() takesOver,
    required Future<bool> Function() agreed,
    required Future<bool> Function() maySendThumbnail,
    required Future<bool Function()> Function() deleteGuard,
    DateTime Function()? now,
  }) : _queue = queue,
       _store = store,
       _storeId = storeId,
       _mediaRepository = mediaRepository,
       _copies = copies,
       _thumbnails = thumbnails,
       _rule = rule,
       _presence = presence,
       _takesOver = takesOver,
       _agreed = agreed,
       _maySendThumbnail = maySendThumbnail,
       _deleteGuard = deleteGuard,
       _now = now ?? DateTime.now;

  final MediaTransferQueueRepository _queue;
  final MediaObjectStore _store;
  final String _storeId;
  final MediaRepository _mediaRepository;
  final LibraryFullCopiesRepository _copies;
  final ThumbnailGenerator _thumbnails;
  final LibraryThumbnailRuleReader _rule;
  final Future<LibraryPresence> Function(MediaItem, LibraryThumbnailRule)
  _presence;

  /// Whether this store is the one the library announces (issue #3569): a
  /// device left on an older store changes no records.
  final Future<bool> Function() _takesOver;

  /// Whether the user's yes to removing copies still stands
  /// (`RemovalConsent`). That the switch is on does not say so: it may have
  /// been turned off and on elsewhere since, and the copies kept.
  final Future<bool> Function() _agreed;

  /// Whether the connection and the cellular setting let a thumbnail go out
  /// now. The gate cannot ask: only a look in the store tells that one on
  /// record is gone.
  final Future<bool> Function() _maySendThumbnail;

  /// Waits for a sync that is running, a while at most, and answers a check
  /// that holds until another sync, a restore or a change of the attached
  /// store makes what this device knows of its items unsafe to delete by.
  final Future<bool Function()> Function() _deleteGuard;
  final DateTime Function() _now;
  final _log = LoggerService.forClass(
    FullCopyRemovalProcessor,
    category: LogCategory.media,
  );

  /// As long as the worker puts off what may not run over cellular.
  static const _cellularRetry = Duration(minutes: 10);

  /// A sync is over sooner than a move to another network.
  static const _disturbedRetry = Duration(minutes: 1);

  Future<void> process(MediaTransferQueueEntry entry) async {
    await _queue.markTransferring(entry.id);
    try {
      final outcome = await _remove(entry);
      if (outcome == _Outcome.dropped) {
        // As turning the switch off here does. Finished, it would read as
        // a copy removed.
        await _queue.delete(entry.id);
      } else if (outcome == _Outcome.waiting) {
        await _queue.putOffRemoval(entry.id, _now().add(_cellularRetry));
      } else if (outcome == _Outcome.disturbed) {
        await _queue.putOffRemoval(entry.id, _now().add(_disturbedRetry));
      } else if (outcome.kept case final kept?) {
        await _queue.markKept(entry.id, kept);
      } else {
        await _queue.markDone(entry.id);
      }
    } on Object catch (e, stackTrace) {
      // Untyped for the reason the upload pipeline gives (issue #1270): an
      // escaping error would strand the row in 'transferring'.
      _log.warning(
        'Removing the full copy failed for media ${entry.mediaId}',
        error: e,
        stackTrace: stackTrace,
      );
      await _queue.markFailed(entry.id, e.toString());
    }
  }

  Future<_Outcome> _remove(MediaTransferQueueEntry entry) async {
    // Before anything is read, so that it covers all this goes by.
    final mayDelete = await _deleteGuard();
    if (!mayDelete()) {
      // All of them: each would wait as long as this one just did, with the
      // uploads behind them.
      await _queue.deferDueRemovals(
        _now().add(_disturbedRetry),
        reason: 'Waiting for this device to finish a sync',
        claimed: entry.id,
      );
      return _Outcome.disturbed;
    }
    final found = await _stillWanted(entry);
    if (found == null) return _Outcome.dropped;
    if (await _store.head(StoreKeys.thumbKey(found.item.contentHash!)) ==
        null) {
      if (!await _maySendThumbnail()) return _Outcome.waiting;
      // First, since a photo that is not here has no thumbnail to make.
      final kept = await _whyKept(found);
      if (kept != null) return kept;
      await _sendThumbnail(found.item);
      if (!await _recordThumbnail(found.item)) return _Outcome.dropped;
    } else if (found.item.remoteThumbUploadedAt == null &&
        !await _recordThumbnail(found.item)) {
      return _Outcome.dropped;
    }
    return _deleteCopies(entry, mayDelete);
  }

  /// Looks for the photo in this device's library, and answers why its copy
  /// must stay, or null when it need not.
  Future<_Outcome?> _whyKept(
    ({MediaItem item, LibraryThumbnailRule rule}) wanted,
  ) async => switch (await _presence(wanted.item, wanted.rule)) {
    LibraryPresence.present => null,
    LibraryPresence.notFound => _Outcome.notFound,
    LibraryPresence.unknown => _Outcome.noAccess,
    LibraryPresence.changed => _Outcome.changed,
  };

  /// The row and rule as they are now, or null when the removal no longer
  /// applies: the item is gone, is not covered, or has other bytes on record
  /// than [entry] was queued for; the agreement ended; or another store is in
  /// play.
  Future<({MediaItem item, LibraryThumbnailRule rule})?> _stillWanted(
    MediaTransferQueueEntry entry,
  ) async {
    final item = await _mediaRepository.getMediaById(entry.mediaId);
    if (item == null ||
        (item.contentHash ?? '').isEmpty ||
        item.contentHash != entry.contentHash ||
        stampedElsewhere(item, _storeId)) {
      return null;
    }
    final rule = await _rule();
    if (!rule.ownIsOn || !rule.covers(item) || !await _takesOver()) return null;
    if (!await _agreed()) return null;
    return (item: item, rule: rule);
  }

  /// Another item needs the shared bytes when it is one that uploads in
  /// full, sent yet or not, or still counts on a copy of its own.
  bool _needsFullCopy(MediaItem row, LibraryThumbnailRule rule) =>
      !rule.covers(row) || hasFullCopyStamp(stampsInStore(row, _storeId));

  /// Makes the thumbnail and sends it, or throws when none can be made.
  Future<void> _sendThumbnail(MediaItem item) async {
    final thumb = await _thumbnails.generateFor(item);
    if (thumb == null) {
      throw StateError('no thumbnail could be made on this device');
    }
    try {
      await _store.putFile(
        StoreKeys.thumbKey(item.contentHash!),
        thumb,
        contentType: 'image/jpeg',
      );
    } finally {
      if (await thumb.exists()) await thumb.delete();
    }
  }

  /// Puts the thumbnail in the store on record. False when the item has
  /// other bytes by now, or another store took it over.
  Future<bool> _recordThumbnail(MediaItem item) => _copies.ifBytesAre(
    item.id,
    item.contentHash!,
    () => _mediaRepository.stampRemoteThumbUploaded(
      item.id,
      uploadedAt: _now(),
      storeId: _storeId,
      takesOver: _takesOver,
    ),
  );

  /// Deletes the full copies [entry] is for, and records the end of them.
  ///
  /// Each delete is a call to the store, which takes time. So whether the
  /// copies may go, whether the photo is still in the library, and whether
  /// another item needs them, is asked again before every one, and the first
  /// no leaves the rest. [mayDelete] is asked last, with nothing awaited
  /// between it and the delete: a sync or a restore may be halfway through the
  /// rows just read.
  ///
  /// Each copy is deleted before it is recorded: a crash between the two
  /// leaves a record of a copy that is gone, which running again puts right,
  /// where the other order would leave a copy nothing knows about. And each
  /// is recorded before the next is touched, since a removal that stops
  /// halfway may never run again: turning the switch off drops it.
  Future<_Outcome> _deleteCopies(
    MediaTransferQueueEntry entry,
    bool Function() mayDelete,
  ) async {
    final settled = <String>{};
    String? theirsSeen;
    // Whether the photo was looked for since the store was last called. An
    // edit during that call would otherwise go unseen, and what is left in
    // the store may be the only copy without it.
    var looked = false;
    while (true) {
      final latest = await _stillWanted(entry);
      if (latest == null) return _Outcome.dropped;
      if (!looked) {
        final kept = await _whyKept(latest);
        if (kept != null) return kept;
        looked = true;
        // The look takes time of its own, and can outlast the user turning
        // the switch off elsewhere: what it was for is asked again.
        continue;
      }
      final item = latest.item;
      final sharing = await _copies.rowsWithHash(item.contentHash!);
      final needing = [
        for (final row in sharing)
          if (row.id != item.id && _needsFullCopy(row, latest.rule))
            stampsInStore(row, _storeId),
      ];
      final left =
          (needing.isEmpty
                  ? _copyKeys(item, sharing, strayCopyKeys(entry))
                  : _recordedKeys(item))
              .difference(settled);
      if (left.isEmpty) return _Outcome.removed;
      final key = left.first;
      if (needing.isNotEmpty) {
        final theirs = {for (final row in needing) ..._recordedKeys(row)};
        if (theirs.contains(key)) {
          // Theirs from here on.
          await _forget(item, key);
          settled.add(key);
          continue;
        }
        // One that has none on record may yet use any, or have lost the
        // record of it. The copy stays on record here too, or nothing would
        // offer to remove it again.
        if (needing.any((row) => !hasFullCopyStamp(row))) {
          return _Outcome.dropped;
        }
        // And theirs may be gone from the store, which makes this the last.
        if (!theirs.contains(theirsSeen)) {
          theirsSeen = await _firstInStore(theirs);
          if (theirsSeen == null) return _Outcome.dropped;
          // That took a call to the store: everything is asked again.
          looked = false;
          continue;
        }
      }
      if (!mayDelete()) return _Outcome.disturbed;
      await _store.delete(key);
      looked = false;
      await _forget(item, key);
      settled.add(key);
      // Nothing left to ask for.
      if (left.length == 1) return _Outcome.removed;
    }
  }

  Future<String?> _firstInStore(Set<String> keys) async {
    for (final key in keys) {
      if (await _store.head(key) != null) return key;
    }
    return null;
  }

  /// Takes the copy under [key] off [item]'s record, if it is its own.
  Future<void> _forget(MediaItem item, String key) async {
    if (!_recordedKeys(item).contains(key)) return;
    await _copies.clearCopyStamp(
      item,
      original: key == _originalKey(item.contentHash!, item),
    );
  }

  /// Where the full copies are that [row] has on record.
  static Set<String> _recordedKeys(MediaItem row) => {
    if (row.remoteUploadedAt != null) _originalKey(row.contentHash!, row),
    if (row.remoteCompressedUploadedAt != null)
      _renditionKey(row.contentHash!, row),
  };

  /// Where [item]'s full copies are, its own first.
  ///
  /// The rest go under every name the items [sharing] the bytes give them,
  /// as the same photo linked as `.jpg` and `.jpeg` has two originals, and
  /// under the [strays] the storage check found.
  static Set<String> _copyKeys(
    MediaItem item,
    List<MediaItem> sharing,
    List<String> strays,
  ) {
    final hash = item.contentHash!;
    return {
      for (final row in [item, ...sharing]) ...[
        _originalKey(hash, row),
        _renditionKey(hash, row),
      ],
      for (final key in strays)
        if (key.startsWith(StoreKeys.objectKeyPrefix(hash)) ||
            key.startsWith(StoreKeys.renditionKeyPrefix(hash)))
          key,
    };
  }

  static String _originalKey(String hash, MediaItem row) => StoreKeys.objectKey(
    hash,
    extension: StoreKeys.extensionFor(row.originalFilename),
  );

  static String _renditionKey(String hash, MediaItem row) =>
      StoreKeys.renditionKey(
        hash,
        ext: StoreKeys.renditionExtension(
          isVideo: row.mediaType == MediaType.video,
        ),
      );
}
