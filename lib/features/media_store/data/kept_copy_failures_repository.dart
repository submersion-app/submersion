import 'package:clock/clock.dart';
import 'package:drift/drift.dart';

import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media_store/data/offline_copy_candidates.dart';

/// Why an offline copy could not be downloaded.
enum KeptCopyErrorKind {
  /// The network, a timeout or the server: tried again with backoff.
  transient,

  /// The store has no such object. Waits for a retry or a new upload.
  notFound,

  /// The downloaded original did not match its hash. Waits likewise.
  hashMismatch,

  /// The device ran out of space. Never recorded per item: the keeper holds
  /// the whole pass instead. Kept so a stored value always parses.
  noSpace;

  static KeptCopyErrorKind parse(String value) => values.firstWhere(
    (kind) => kind.name == value,
    orElse: () => KeptCopyErrorKind.transient,
  );

  bool get permanent => this == notFound || this == hashMismatch;
}

/// One failed offline copy, as the Offline page lists it.
class KeptCopyFailure {
  const KeptCopyFailure({
    required this.contentHash,
    required this.mediaId,
    required this.attempts,
    required this.kind,
    required this.message,
    required this.nextAttemptAt,
  });

  final String contentHash;
  final String mediaId;
  final int attempts;
  final KeptCopyErrorKind kind;
  final String? message;

  /// When it is tried again; null waits for the diver's retry.
  final DateTime? nextAttemptAt;
}

/// Failed offline copy downloads and when to try each again (issue #5443).
class KeptCopyFailuresRepository {
  KeptCopyFailuresRepository({
    required LocalCacheDatabase database,
    Clock? clock,
  }) : _db = database,
       _clock = clock ?? const Clock();

  final LocalCacheDatabase _db;
  final Clock _clock;

  /// Waits after the first, second, ... failure; the last repeats.
  static const backoff = [
    Duration(minutes: 1),
    Duration(minutes: 5),
    Duration(minutes: 30),
    Duration(hours: 2),
    Duration(hours: 6),
  ];

  $KeptCopyFailuresTable get _table => _db.keptCopyFailures;

  Future<KeptCopyFailure?> _find(String hash) async {
    final row = await (_db.select(
      _table,
    )..where((t) => t.contentHash.equals(hash))).getSingleOrNull();
    return row == null ? null : _toFailure(row);
  }

  Future<KeptCopyFailureRow?> _row(String hash) => (_db.select(
    _table,
  )..where((t) => t.contentHash.equals(hash))).getSingleOrNull();

  /// Records another failed attempt at [candidate].
  Future<void> record(
    KeepCandidate candidate,
    KeptCopyErrorKind kind,
    String message,
  ) async {
    final previous = await _row(candidate.contentHash);
    // A failure of a new upload starts the backoff again.
    final sameUpload = previous?.stampsAtFailure == candidate.stamps;
    final attempts = (sameUpload ? previous!.attempts : 0) + 1;
    final now = _clock.now();
    final next = kind.permanent
        ? null
        : now.add(backoff[(attempts - 1).clamp(0, backoff.length - 1)]);
    await _db
        .into(_table)
        .insertOnConflictUpdate(
          KeptCopyFailuresCompanion.insert(
            contentHash: candidate.contentHash,
            mediaId: candidate.mediaId,
            attempts: Value(attempts),
            errorKind: kind.name,
            errorMessage: Value(message),
            nextAttemptAt: Value(next?.millisecondsSinceEpoch),
            stampsAtFailure: candidate.stamps,
            updatedAt: now.millisecondsSinceEpoch,
          ),
        );
  }

  /// Whether [candidate] may be tried now: it never failed, the store holds
  /// a newer upload than the one that failed, or its wait is over.
  Future<bool> isDue(KeepCandidate candidate) async {
    final row = await _row(candidate.contentHash);
    if (row == null) return true;
    if (row.stampsAtFailure != candidate.stamps) return true;
    final next = row.nextAttemptAt;
    return next != null && next <= _clock.now().millisecondsSinceEpoch;
  }

  Future<void> clear(String hash) =>
      (_db.delete(_table)..where((t) => t.contentHash.equals(hash))).go();

  /// Makes [hash] due now, a permanent failure included.
  Future<void> retry(String hash) =>
      (_db.update(_table)..where((t) => t.contentHash.equals(hash))).write(
        KeptCopyFailuresCompanion(
          nextAttemptAt: Value(_clock.now().millisecondsSinceEpoch),
        ),
      );

  Future<void> retryAll() => _db
      .update(_table)
      .write(
        KeptCopyFailuresCompanion(
          nextAttemptAt: Value(_clock.now().millisecondsSinceEpoch),
        ),
      );

  /// Drops every failure whose hash is not in [hashes]: the items no longer
  /// wanted. Compared in Dart, since [hashes] can be a whole library, longer
  /// than SQLite's variable limit, while failures are few.
  Future<void> keepOnly(Set<String> hashes) async {
    final stale = [
      for (final row in await _db.select(_table).get())
        if (!hashes.contains(row.contentHash)) row.contentHash,
    ];
    if (stale.isEmpty) return;
    await (_db.delete(_table)..where((t) => t.contentHash.isIn(stale))).go();
  }

  /// The hashes among [candidates] whose download failed for good on the
  /// upload they now name: they wait for the diver's retry or a new upload,
  /// so the storage limit keeps no room for them.
  Future<Set<String>> waitingForRetry(
    Iterable<KeepCandidate> candidates,
  ) async {
    final rows = await (_db.select(
      _table,
    )..where((t) => t.nextAttemptAt.isNull())).get();
    if (rows.isEmpty) return const {};
    final stamps = {for (final c in candidates) c.contentHash: c.stamps};
    return {
      for (final row in rows)
        if (stamps[row.contentHash] == row.stampsAtFailure) row.contentHash,
    };
  }

  /// The earliest scheduled retry among [among], or null when none of them
  /// waits on a time (no failure, or every one waits for the diver).
  Future<DateTime?> nextAttempt({required Set<String> among}) async {
    int? earliest;
    for (final row in await (_db.select(
      _table,
    )..where((t) => t.nextAttemptAt.isNotNull())).get()) {
      if (!among.contains(row.contentHash)) continue;
      final at = row.nextAttemptAt!;
      if (earliest == null || at < earliest) earliest = at;
    }
    return earliest == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(earliest);
  }

  /// Every failure, oldest first.
  Stream<List<KeptCopyFailure>> watch() =>
      (_db.select(_table)..orderBy([(t) => OrderingTerm.asc(t.updatedAt)]))
          .watch()
          .map((rows) => [for (final row in rows) _toFailure(row)]);

  /// The failure for [hash], if any.
  Future<KeptCopyFailure?> find(String hash) => _find(hash);

  KeptCopyFailure _toFailure(KeptCopyFailureRow row) => KeptCopyFailure(
    contentHash: row.contentHash,
    mediaId: row.mediaId,
    attempts: row.attempts,
    kind: KeptCopyErrorKind.parse(row.errorKind),
    message: row.errorMessage,
    nextAttemptAt: row.nextAttemptAt == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(row.nextAttemptAt!),
  );
}
