import 'package:equatable/equatable.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media_store/data/library_full_copies_repository.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/features/media_store/data/removal_consent.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';
import 'package:submersion/features/media_store/domain/media_backup_status.dart';

/// The full copies in the media store that this device may try to remove
/// (issue #5815), and how their removal is going.
class FullCopiesLeft extends Equatable {
  const FullCopiesLeft({
    this.count = 0,
    this.bytes = 0,
    this.removing = 0,
    this.notFound = 0,
    this.noAccess = 0,
    this.changed = 0,
  });

  factory FullCopiesLeft.of(List<LibraryFullCopy> copies, RemovalTally tally) {
    // Items with the same bytes share one object, so its size counts once;
    // the largest, since a row need not know every size.
    final sizes = <String, int>{};
    var notFound = 0;
    var noAccess = 0;
    var changed = 0;
    for (final copy in copies) {
      final known = sizes[copy.contentHash] ?? 0;
      sizes[copy.contentHash] = copy.bytes > known ? copy.bytes : known;
      switch (tally.kept[copy.mediaId]) {
        case CopyKept.notFound:
          notFound++;
        case CopyKept.noAccess:
          noAccess++;
        case CopyKept.changed:
          changed++;
        case null:
          break;
      }
    }
    return FullCopiesLeft(
      count: copies.length,
      bytes: sizes.values.fold(0, (sum, size) => sum + size),
      removing: tally.outstanding.length,
      notFound: notFound,
      noAccess: noAccess,
      changed: changed,
    );
  }

  /// Items with a full copy in the store.
  final int count;

  /// What removing them all would free, as far as the library knows.
  final int bytes;

  /// Removals that have not finished.
  final int removing;

  /// Copies a removal left: the photo is not in this device's library.
  final int notFound;

  /// Copies a removal left: the library could not be searched in full.
  final int noAccess;

  /// Copies a removal left: the photo changed after it was uploaded.
  final int changed;

  bool get isEmpty => count == 0 && removing == 0;

  @override
  List<Object?> get props => [
    count,
    bytes,
    removing,
    notFound,
    noAccess,
    changed,
  ];
}

/// Finds the full copies this device may try to remove from the attached
/// store, and starts and stops their removal (issue #5815).
class LibraryCopyRemoval {
  LibraryCopyRemoval({
    required LibraryFullCopiesRepository copies,
    required MediaTransferQueueRepository queue,
    required LibraryThumbnailRuleReader rule,
    required Future<String?> Function() storeId,
    required Future<String?> Function() announcedStoreId,
    required Future<void> Function() drain,
    required RemovalConsent consent,
    required Future<DateTime?> Function() switchedAt,
  }) : _copies = copies,
       _queue = queue,
       _rule = rule,
       _storeId = storeId,
       _announcedStoreId = announcedStoreId,
       _drain = drain,
       _consent = consent,
       _switchedAt = switchedAt;

  final LibraryFullCopiesRepository _copies;
  final MediaTransferQueueRepository _queue;
  final LibraryThumbnailRuleReader _rule;
  final Future<String?> Function() _storeId;
  final Future<String?> Function() _announcedStoreId;
  final Future<void> Function() _drain;
  final RemovalConsent _consent;

  /// When the switch was last set, here or on another device.
  final Future<DateTime?> Function() _switchedAt;
  final _log = LoggerService.forClass(LibraryCopyRemoval);

  /// The copies a removal would be queued for: none with the switch off,
  /// with no store, or in a store the library has left, where a removal
  /// would do nothing (issue #3569).
  Future<List<LibraryFullCopy>> find() async {
    final storeId = await _storeId();
    if (storeId == null ||
        !takesOverStores(storeId, await _announcedStoreId())) {
      return const [];
    }
    return _copies.find(storeId: storeId, rule: await _rule());
  }

  Future<FullCopiesLeft> left() async =>
      FullCopiesLeft.of(await find(), await _queue.watchRemovals().first);

  /// Queues every removal the user agreed to and wakes the worker; returns
  /// how many. None when the agreement cannot be recorded: each removal
  /// asks for it before it deletes.
  Future<int> start() async {
    final storeId = await _storeId();
    final switchedAt = await _switchedAt();
    if (storeId == null || switchedAt == null) return 0;
    await _consent.grant(storeId, DateTime.now(), switchedAt: switchedAt);
    final queued = await _queue.enqueueRemovals([
      for (final copy in await find())
        (mediaId: copy.mediaId, contentHash: copy.contentHash),
    ]);
    try {
      await _drain();
    } catch (e) {
      // They are queued: the next drain runs them.
      _log.warning('Waking the worker for removals failed', error: e);
    }
    return queued;
  }

  /// Drops the removals that have not begun, and the agreement to them.
  Future<void> stop() async {
    await _queue.cancelRemovals();
    await _consent.revoke();
  }

  /// The user chose to keep the copies.
  Future<void> decline() => _consent.revoke();
}
