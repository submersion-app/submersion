import 'package:submersion/features/backup/domain/entities/backup_record.dart';

/// Status of a backup operation
enum BackupOperationStatus { idle, inProgress, success, restoreComplete, error }

/// Progress of the whole-library safety review sweep that runs at the end of a
/// restore. Structured rather than a pre-formatted string so the restore
/// barrier can render it in the user's language.
class SafetyReviewSweepProgress {
  final int done;
  final int total;

  const SafetyReviewSweepProgress({required this.done, required this.total});
}

/// The backup a finished restore put in, as the Restore Complete screen names
/// it (issue #5347): the file name the diver chose, and the time its restore
/// confirmation dialog showed for it.
class RestoredBackup {
  final String fileName;

  /// The time the confirmation dialog showed: a history record's backup
  /// time, a picked file's last-modified time, or when a database copy was
  /// set aside. Null when none is known, as for a browser's picker, which
  /// gives no file date.
  final DateTime? madeAt;

  const RestoredBackup({required this.fileName, this.madeAt});

  /// Names a backup the way its restore confirmation dialog did, so the
  /// finished screen agrees with the one the diver confirmed. [knownTime]
  /// matches the dialog's flag of the same name.
  factory RestoredBackup.fromRecord(
    BackupRecord record, {
    bool knownTime = true,
  }) => RestoredBackup(
    fileName: record.filename,
    madeAt: knownTime ? record.timestamp : null,
  );
}

/// State for backup/restore operations
class BackupOperationState {
  final BackupOperationStatus status;
  final String? message;
  final BackupRecord? lastRecord;

  /// Set only on [BackupOperationStatus.restoreComplete]: the backup that
  /// went in, for the Restore Complete screen to name. Null when the entry
  /// point had no name to give.
  final RestoredBackup? restoredFrom;

  /// True only while a database *restore* is running (a subset of the
  /// [BackupOperationStatus.inProgress] states). Restore briefly closes and
  /// reopens the database, so the whole app must be blocked from interaction
  /// until it finishes. Routine backups/exports/deletes, which also use
  /// `inProgress`, must NOT block the app. The global restore barrier keys off
  /// this flag, not `status`.
  final bool isRestoring;

  /// Non-null only while the post-restore safety sweep is running.
  final SafetyReviewSweepProgress? sweepProgress;

  const BackupOperationState({
    this.status = BackupOperationStatus.idle,
    this.message,
    this.lastRecord,
    this.restoredFrom,
    this.isRestoring = false,
    this.sweepProgress,
  });

  /// [restoredFrom] is kept only while the result is still
  /// [BackupOperationStatus.restoreComplete]: any other status drops it, so
  /// no later operation names the file a finished restore put in.
  ///
  /// [clearSweepProgress] separates "leave the sweep progress alone" from
  /// "clear it". Omitting [sweepProgress] means unchanged, matching every other
  /// field, so an unrelated `copyWith` cannot silently blank an in-flight
  /// sweep; pass `clearSweepProgress: true` to actually null it out.
  BackupOperationState copyWith({
    BackupOperationStatus? status,
    String? message,
    BackupRecord? lastRecord,
    RestoredBackup? restoredFrom,
    bool? isRestoring,
    SafetyReviewSweepProgress? sweepProgress,
    bool clearSweepProgress = false,
  }) {
    final nextStatus = status ?? this.status;
    return BackupOperationState(
      status: nextStatus,
      message: message ?? this.message,
      lastRecord: lastRecord ?? this.lastRecord,
      restoredFrom: nextStatus == BackupOperationStatus.restoreComplete
          ? (restoredFrom ?? this.restoredFrom)
          : null,
      isRestoring: isRestoring ?? this.isRestoring,
      sweepProgress: clearSweepProgress
          ? null
          : (sweepProgress ?? this.sweepProgress),
    );
  }
}
