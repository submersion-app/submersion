import 'package:drift/drift.dart';

/// Offline copies that failed to download, with when to try each again
/// (issue #5443).
///
/// Keyed by content hash, as the kept pool is. Local-only by construction:
/// every device keeps its own copies, so a row carries no HLC, is never
/// synced and is never backed up. Losing a row costs one early retry.
@DataClassName('KeptCopyFailureRow')
class KeptCopyFailures extends Table {
  @override
  String get tableName => 'kept_copy_failures';

  TextColumn get contentHash => text()();

  /// The media row the failure was recorded for, to name it in the list.
  TextColumn get mediaId => text()();

  IntColumn get attempts => integer().withDefault(const Constant(0))();

  /// `transient`, `notFound`, `hashMismatch` or `noSpace`.
  TextColumn get errorKind => text()();

  TextColumn get errorMessage => text().nullable()();

  /// Epoch milliseconds of the next try; null waits for the diver's retry.
  IntColumn get nextAttemptAt => integer().nullable()();

  /// The row's store stamps when it failed (`remoteUploadedAt` and
  /// `remoteCompressedUploadedAt` as epoch milliseconds joined by `|`). A
  /// changed stamp means a new upload, which re-arms a permanent failure.
  TextColumn get stampsAtFailure => text()();

  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {contentHash};
}

/// The table as [KeptCopyFailures] declares it, for the open backstop that
/// heals a database a colliding branch stamped at v28 first. Keep the columns
/// in step with the class.
const String kCreateKeptCopyFailuresSql = '''
  CREATE TABLE IF NOT EXISTS kept_copy_failures (
    content_hash TEXT NOT NULL,
    media_id TEXT NOT NULL,
    attempts INTEGER NOT NULL DEFAULT 0,
    error_kind TEXT NOT NULL,
    error_message TEXT NULL,
    next_attempt_at INTEGER NULL,
    stamps_at_failure TEXT NOT NULL,
    updated_at INTEGER NOT NULL,
    PRIMARY KEY (content_hash)
  )
''';
