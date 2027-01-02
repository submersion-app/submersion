part of 'media_transfer_queue_repository.dart';

/// Removes the full copy of an item that keeps only its thumbnail (issue
/// #5815). Not 'delete', which clears every object of an item that is gone.
const String kRemovalDirection = 'removeFullCopy';

/// Why a removal left the full copy where it was.
enum CopyKept {
  /// The photo is not in this device's library.
  notFound,

  /// The library could not be searched in full.
  noAccess,

  /// The library's file changed after the copy was made of it.
  changed,
}

/// The removals in the queue: [outstanding] have not finished, and [kept]
/// finished by leaving the copy, each by media id.
typedef RemovalTally = ({Set<String> outstanding, Map<String, CopyKept> kept});

const _keptKey = 'kept';
const _strayKeysKey = 'keys';

/// Names the storage check found this removal's copies under in the store.
/// An item deleted since may have given them a file extension that no item
/// left has.
List<String> strayCopyKeys(MediaTransferQueueEntry entry) =>
    switch (_removalPayload(entry)[_strayKeysKey]) {
      final List<dynamic> keys => keys.whereType<String>().toList(),
      _ => const [],
    };

/// What [entry]'s removal recorded, or nothing this version can read.
Map<String, dynamic> _removalPayload(MediaTransferQueueEntry entry) {
  final payload = entry.payloadJson;
  if (entry.direction != kRemovalDirection || payload == null) return const {};
  try {
    final decoded = jsonDecode(payload);
    return decoded is Map<String, dynamic> ? decoded : const {};
  } on FormatException {
    return const {};
  }
}

/// Why [entry]'s removal left the copy, or null: it did not, it has not
/// run, or it recorded a reason this version does not know.
CopyKept? copyKeptReason(MediaTransferQueueEntry entry) =>
    CopyKept.values.asNameMap()[_removalPayload(entry)[_keptKey]];

extension MediaTransferQueueRemovals on MediaTransferQueueRepository {
  /// Queues a removal for each of [copies] that has none under way, and
  /// returns how many. A finished, kept or failed one is replaced: asking
  /// again is a reason to look again. [strayKeys] gives, by media id, the
  /// [strayCopyKeys] of a removal.
  Future<int> enqueueRemovals(
    List<({String mediaId, String contentHash})> copies, {
    Map<String, List<String>> strayKeys = const {},
  }) => _db.transaction(() async {
    final live = {
      for (final row in await _removals(const [
        'pending',
        'transferring',
      ]).get())
        row.mediaId,
    };
    final wanted = {
      for (final copy in copies)
        if (!live.contains(copy.mediaId)) copy.mediaId: copy.contentHash,
    };
    for (final chunk in seriesIdChunks(wanted.keys.toList())) {
      await (_db.delete(_db.mediaTransferQueue)..where(
            (t) =>
                t.direction.equals(kRemovalDirection) & t.mediaId.isIn(chunk),
          ))
          .go();
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.batch(
      (batch) => batch.insertAll(_db.mediaTransferQueue, [
        for (final MapEntry(key: mediaId, value: contentHash) in wanted.entries)
          MediaTransferQueueCompanion.insert(
            mediaId: mediaId,
            direction: const Value(kRemovalDirection),
            contentHash: Value(contentHash),
            payloadJson: Value(switch (strayKeys[mediaId]) {
              final keys? when keys.isNotEmpty => jsonEncode({
                _strayKeysKey: keys,
              }),
              _ => null,
            }),
            createdAt: now,
            updatedAt: now,
          ),
      ]),
    );
    return wanted.length;
  });

  /// Drops every removal that has not begun, and returns how many. One a
  /// worker has claimed runs on; it asks the switch again before it deletes.
  Future<int> cancelRemovals() {
    final held = _held.toList();
    return (_db.delete(_db.mediaTransferQueue)..where(
          (t) =>
              t.direction.equals(kRemovalDirection) &
              t.state.equals('pending') &
              t.id.isNotIn(held),
        ))
        .go();
  }

  /// Puts off every removal that is due until [until], with [reason] and no
  /// try counted: what one waits for, they all do. [claimed] is the caller's
  /// own; one another worker has claimed is left to it.
  Future<void> deferDueRemovals(
    DateTime until, {
    required String reason,
    required int claimed,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final others = _held.where((id) => id != claimed).toList();
    return (_db.update(_db.mediaTransferQueue)..where(
          (t) =>
              t.direction.equals(kRemovalDirection) &
              t.state.equals('pending') &
              (t.nextAttemptAt.isNull() |
                  t.nextAttemptAt.isSmallerOrEqualValue(now)) &
              t.id.isNotIn(others),
        ))
        .write(
          MediaTransferQueueCompanion(
            nextAttemptAt: Value(until.millisecondsSinceEpoch),
            errorMessage: Value(reason),
            updatedAt: Value(now),
          ),
        );
  }

  /// Puts removal [id] back until [until], with no try counted.
  Future<void> putOffRemoval(int id, DateTime until) =>
      (_db.update(_db.mediaTransferQueue)..where((t) => t.id.equals(id))).write(
        MediaTransferQueueCompanion(
          state: const Value('pending'),
          nextAttemptAt: Value(until.millisecondsSinceEpoch),
          updatedAt: Value(DateTime.now().millisecondsSinceEpoch),
        ),
      );

  /// Finishes a removal that left the copy, with [why].
  Future<void> markKept(int id, CopyKept why) => _db.transaction(() async {
    await markDone(id);
    await (_db.update(
      _db.mediaTransferQueue,
    )..where((t) => t.id.equals(id))).write(
      MediaTransferQueueCompanion(
        payloadJson: Value(jsonEncode({_keptKey: why.name})),
      ),
    );
  });

  Stream<RemovalTally> watchRemovals() =>
      _removals(const ['pending', 'transferring', 'done']).watch().map((rows) {
        final kept = <String, CopyKept>{};
        final outstanding = <String>{};
        for (final row in rows) {
          if (row.state != 'done') {
            outstanding.add(row.mediaId);
          } else if (copyKeptReason(row) case final why?) {
            kept[row.mediaId] = why;
          }
        }
        return (outstanding: outstanding, kept: kept);
      });

  SimpleSelectStatement<$MediaTransferQueueTable, MediaTransferQueueData>
  _removals(List<String> states) => _db.select(
    _db.mediaTransferQueue,
  )..where((t) => t.direction.equals(kRemovalDirection) & t.state.isIn(states));
}
