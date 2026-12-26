import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/database/database.dart' show AppDatabase;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/restore_source_missing_exception.dart';
import 'package:submersion/features/backup/data/repositories/backup_preferences.dart';
import 'package:submersion/features/backup/data/services/backup_copy_guard.dart';
import 'package:submersion/features/backup/data/services/backup_service.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/domain/entities/quarantined_database.dart';
import 'package:submersion/features/backup/domain/entities/restore_mode.dart';
import 'package:submersion/core/services/sync/crypto/sync_encryption_service.dart'
    show WrongPassphraseException;
import 'package:submersion/features/backup/domain/exceptions/backup_encrypted_exception.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/backup/presentation/providers/post_restore_safety_review.dart';
import 'package:submersion/features/backup/presentation/providers/quarantined_database_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/safety_review_sweep.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/test_database.dart';

class _NoopAdapter implements BackupDatabaseAdapter {
  @override
  Future<void> backup(String destinationPath, {String? note}) async {}

  @override
  Future<void> restore(
    String backupPath, {
    void Function(int, int)? onMigrationProgress,
  }) async {}

  @override
  Future<String> get databasePath async => '/noop';

  @override
  AppDatabase get database => throw UnimplementedError();

  @override
  String? get databaseKeyHex => null;
}

/// Records restore invocations so the notifier's threading of [RestoreMode]
/// and its post-restore fix-ups can be asserted without real file IO.
class _RecordingBackupService extends BackupService {
  final List<String> calls = [];
  RestoreMode? lastMode;
  String? lastSecret;

  /// When true, restore throws [BackupEncryptedException] UNLESS a secret is
  /// supplied -- modelling the "encrypted artifact needs a passphrase" path.
  bool requireSecret = false;

  /// The only secret that unlocks; any other non-null secret throws
  /// [WrongPassphraseException], modelling a wrong passphrase on retry.
  String? correctSecret;

  /// When true, restore throws [RestoreSourceMissingException], modelling a
  /// source file that vanished between materialization and the swap
  /// (issue #1344).
  bool sourceMissing = false;

  /// When true, restore throws [BackupCopyInOtherAccountException].
  bool copyInOtherAccount = false;

  /// The safety backup a restore records before the swap, when set.
  BackupRecord? safetyBackup;

  /// When set, restore awaits this before returning, so a test can observe the
  /// in-flight (mid-restore) state.
  Completer<void>? restoreGate;

  /// When set, restore fires the caller's onMigrationProgress with these
  /// (currentStep, totalSteps) values, modelling an older-schema backup whose
  /// post-swap reopen runs the migration ladder.
  (int, int)? migrationProgressToEmit;

  final BackupPreferences _backupPrefs;

  _RecordingBackupService(BackupPreferences prefs)
    : _backupPrefs = prefs,
      super(dbAdapter: _NoopAdapter(), preferences: prefs);

  void _gate(String? secret) {
    if (requireSecret && secret == null) {
      throw const BackupEncryptedException();
    }
    if (correctSecret != null && secret != null && secret != correctSecret) {
      throw const WrongPassphraseException();
    }
    if (sourceMissing) {
      throw const RestoreSourceMissingException('/gone.db');
    }
    if (copyInOtherAccount) {
      throw const BackupCopyInOtherAccountException('acct-a');
    }
  }

  @override
  Future<BackupValidationResult> validateBackupFile(
    String filePath, {
    bool allowLiveDatabaseEncryption = false,
    bool requireBackupExtension = true,
  }) async => const BackupValidationResult.valid(sizeBytes: 1);

  @override
  Future<void> restoreFromBackup(
    BackupRecord record, {
    RestoreMode mode = RestoreMode.merge,
    String? encryptionSecret,
    void Function(int currentStep, int totalSteps)? onMigrationProgress,
  }) async {
    calls.add('restoreFromBackup');
    lastMode = mode;
    lastSecret = encryptionSecret;
    if (safetyBackup case final safety?) {
      await _backupPrefs.addRecord(safety);
      await _backupPrefs.setLastBackupTime(safety.timestamp);
    }
    _gate(encryptionSecret);
    final progress = migrationProgressToEmit;
    if (progress != null) onMigrationProgress?.call(progress.$1, progress.$2);
    if (restoreGate != null) await restoreGate!.future;
  }

  @override
  Future<void> restoreFromFile(
    String filePath, {
    RestoreMode mode = RestoreMode.merge,
    String? encryptionSecret,
    void Function(int currentStep, int totalSteps)? onMigrationProgress,
  }) async {
    calls.add('restoreFromFile');
    lastMode = mode;
    lastSecret = encryptionSecret;
    _gate(encryptionSecret);
    final progress = migrationProgressToEmit;
    if (progress != null) onMigrationProgress?.call(progress.$1, progress.$2);
  }

  String? lastCopyPath;

  @override
  Future<void> restoreFromDatabaseCopy(
    String path, {
    RestoreMode mode = RestoreMode.merge,
    void Function(int currentStep, int totalSteps)? onMigrationProgress,
  }) async {
    calls.add('restoreFromDatabaseCopy');
    lastMode = mode;
    lastCopyPath = path;
    _gate(null);
    if (copyError != null) throw copyError!;
    final progress = migrationProgressToEmit;
    if (progress != null) onMigrationProgress?.call(progress.$1, progress.$2);
  }

  /// When set, [restoreFromDatabaseCopy] throws this after recording.
  Object? copyError;
}

/// Stands in for the real post-restore sweep so the notifier can be exercised
/// without building a second provider graph.
class _FakePostRestoreSafetyReview implements PostRestoreSafetyReview {
  int calls = 0;
  bool throwOnRun = false;

  /// Progress pairs emitted before returning.
  List<(int, int)> emit = const [];

  /// Captured so a test can assert the notifier's skip flag reaches the sweep.
  bool Function()? capturedIsCancelled;

  @override
  Future<SafetyReviewSweepResult> run({
    void Function(int done, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    calls++;
    capturedIsCancelled = isCancelled;
    if (throwOnRun) throw StateError('sweep exploded');
    for (final (done, total) in emit) {
      onProgress?.call(done, total);
    }
    return SafetyReviewSweepResult(
      swept: emit.isEmpty ? 0 : emit.last.$1,
      failed: 0,
      cancelled: isCancelled?.call() ?? false,
    );
  }
}

/// A backup file path inside a fresh temp dir that is removed after the
/// current test. Test processes run in parallel against one real $TMPDIR, so
/// a name built from the clock alone is not unique across them.
File _scratchBackupFile(String prefix) {
  final dir = Directory.systemTemp.createTempSync(prefix);
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return File(p.join(dir.path, '${prefix}backup.db'));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;
  late _RecordingBackupService service;

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    service = _RecordingBackupService(BackupPreferences(prefs));
  });

  tearDown(() {
    DatabaseService.instance.resetForTesting();
  });

  ProviderContainer makeContainer({
    bool overrideService = true,
    Future<List<QuarantinedDatabase>> Function()? readSetAside,
    PostRestoreSafetyReview? sweep,
  }) {
    final container = ProviderContainer(
      overrides: [
        localeProvider.overrideWithValue('en'),
        sharedPreferencesProvider.overrideWithValue(prefs),
        cloudStorageProviderProvider.overrideWithValue(null),
        if (overrideService) backupServiceProvider.overrideWithValue(service),
        if (readSetAside != null)
          quarantinedDatabasesProvider.overrideWith((ref) => readSetAside()),
        // Default to a no-op sweep so the pre-existing restore tests never
        // build the real one (which would open a second provider container
        // against the test database).
        postRestoreSafetyReviewProvider.overrideWithValue(
          sweep ?? _FakePostRestoreSafetyReview(),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  /// A throwaway backup file for the restoreFromFilePath entry point.
  Future<String> tempBackupPath(String tag) async {
    final tmp = _scratchBackupFile('notifier_restore_${tag}_');
    await tmp.writeAsString('db');
    return tmp.path;
  }

  test('restoreFromFilePath threads the mode and completes', () async {
    final container = makeContainer();
    final tmp = _scratchBackupFile('notifier_restore_');
    await tmp.writeAsString('db');

    await container
        .read(backupOperationProvider.notifier)
        .restoreFromFilePath(tmp.path, mode: RestoreMode.replace);

    expect(service.calls, ['restoreFromFile']);
    expect(service.lastMode, RestoreMode.replace);
    expect(
      container.read(backupOperationProvider).status,
      BackupOperationStatus.restoreComplete,
    );
  });

  test('migration progress surfaces in the operation state message', () async {
    // An older-schema backup runs the migration ladder during the post-swap
    // reopen. The barrier renders the operation message, so each ladder step
    // must land there — otherwise a long upgrade is a silent stall.
    final container = makeContainer();
    service.migrationProgressToEmit = (3, 7);
    final messages = <String?>[];
    container.listen(
      backupOperationProvider,
      (_, next) => messages.add(next.message),
    );
    final tmp = _scratchBackupFile('notifier_restore_migration_');
    await tmp.writeAsString('db');

    await container
        .read(backupOperationProvider.notifier)
        .restoreFromFilePath(tmp.path);

    expect(messages, contains('Upgrading database (step 3 of 7)...'));
    // The restore still finishes normally after progress updates.
    expect(
      container.read(backupOperationProvider).status,
      BackupOperationStatus.restoreComplete,
    );
  });

  test(
    'restore arms isRestoring while in flight and clears it on complete',
    () async {
      final container = makeContainer();
      final gate = Completer<void>();
      service.restoreGate = gate;
      final record = BackupRecord(
        id: 'r-gate',
        filename: 'b.db',
        timestamp: DateTime(2026),
        sizeBytes: 1,
        location: BackupLocation.local,
      );

      // Kick off the restore but do not await it: the notifier sets the
      // in-progress state synchronously before the first await.
      final future = container
          .read(backupOperationProvider.notifier)
          .restoreFromBackup(record);

      // Mid-restore: the global barrier flag is armed (routine backups never
      // arm it -- only restore does).
      final midState = container.read(backupOperationProvider);
      expect(midState.isRestoring, isTrue);
      expect(midState.status, BackupOperationStatus.inProgress);

      gate.complete();
      await future;

      // Completed: the flag is cleared and the app hands off to
      // RestoreCompletePage via the restoreComplete status.
      final doneState = container.read(backupOperationProvider);
      expect(doneState.isRestoring, isFalse);
      expect(doneState.status, BackupOperationStatus.restoreComplete);
    },
  );

  test('restoreFromBackup threads the mode and completes', () async {
    final container = makeContainer();
    final record = BackupRecord(
      id: 'r1',
      filename: 'b.db',
      timestamp: DateTime(2026),
      sizeBytes: 1,
      location: BackupLocation.local,
    );

    await container
        .read(backupOperationProvider.notifier)
        .restoreFromBackup(record);

    expect(service.calls, ['restoreFromBackup']);
    expect(service.lastMode, RestoreMode.merge);
    expect(
      container.read(backupOperationProvider).status,
      BackupOperationStatus.restoreComplete,
    );
  });

  test('a copy in another account says where the copy is', () async {
    final container = makeContainer();
    service.copyInOtherAccount = true;
    final record = BackupRecord(
      id: 'r1',
      filename: 'b.db',
      timestamp: DateTime(2026),
      sizeBytes: 1,
      location: BackupLocation.cloud,
    );

    await container
        .read(backupOperationProvider.notifier)
        .restoreFromBackup(record);

    final state = container.read(backupOperationProvider);
    expect(state.status, BackupOperationStatus.error);
    expect(
      state.message,
      lookupAppLocalizations(
        const Locale('en'),
      ).backup_restore_copyInOtherAccount,
    );
  });

  test(
    'realignActiveDiverAfterDataReplace persists the active diver',
    () async {
      // The restored settings table names no active diver and no default
      // diver exists, so the helper leaves prefs untouched -- but must not
      // throw against a fresh database.
      await realignActiveDiverAfterDataReplace(prefs);
      expect(prefs.getString(currentDiverIdKey), isNull);
    },
  );

  test('backupServiceProvider wires the epoch store', () {
    final container = makeContainer(overrideService: false);
    final built = container.read(backupServiceProvider);
    expect(built, isA<BackupService>());
  });

  test('restoreFromFilePath rethrows BackupEncryptedException and resets '
      'to idle so the page can prompt', () async {
    service.requireSecret = true;
    final container = makeContainer();
    final tmp = _scratchBackupFile('notifier_enc_');
    await tmp.writeAsString('db');

    await expectLater(
      container
          .read(backupOperationProvider.notifier)
          .restoreFromFilePath(tmp.path),
      throwsA(isA<BackupEncryptedException>()),
    );
    expect(
      container.read(backupOperationProvider).status,
      BackupOperationStatus.idle,
    );

    // Retrying with a secret succeeds and threads it to the service.
    await container
        .read(backupOperationProvider.notifier)
        .restoreFromFilePath(tmp.path, encryptionSecret: 'pw');
    expect(service.lastSecret, 'pw');
    expect(
      container.read(backupOperationProvider).status,
      BackupOperationStatus.restoreComplete,
    );
  });

  test('restoreFromFilePath rethrows WrongPassphraseException and resets to '
      'idle so the passphrase dialog can show the inline error', () async {
    service
      ..requireSecret = true
      ..correctSecret = 'right';
    final container = makeContainer();
    final tmp = _scratchBackupFile('notifier_wrongpw_');
    await tmp.writeAsString('db');

    // A wrong secret must propagate (not become an error state), so the
    // dialog stays open with its inline error instead of closing on success.
    await expectLater(
      container
          .read(backupOperationProvider.notifier)
          .restoreFromFilePath(tmp.path, encryptionSecret: 'wrong'),
      throwsA(isA<WrongPassphraseException>()),
    );
    expect(
      container.read(backupOperationProvider).status,
      BackupOperationStatus.idle,
    );

    // The correct secret then completes the restore.
    await container
        .read(backupOperationProvider.notifier)
        .restoreFromFilePath(tmp.path, encryptionSecret: 'right');
    expect(
      container.read(backupOperationProvider).status,
      BackupOperationStatus.restoreComplete,
    );
  });

  test('restoreFromBackup rethrows WrongPassphraseException and resets to '
      'idle', () async {
    service
      ..requireSecret = true
      ..correctSecret = 'right';
    final container = makeContainer();
    final record = BackupRecord(
      id: 'enc2',
      filename: 'b.sbe',
      timestamp: DateTime(2026),
      sizeBytes: 1,
      location: BackupLocation.local,
    );

    await expectLater(
      container
          .read(backupOperationProvider.notifier)
          .restoreFromBackup(record, encryptionSecret: 'wrong'),
      throwsA(isA<WrongPassphraseException>()),
    );
    expect(
      container.read(backupOperationProvider).status,
      BackupOperationStatus.idle,
    );
  });

  test('restoreFromBackup rethrows BackupEncryptedException and resets '
      'to idle', () async {
    service.requireSecret = true;
    final container = makeContainer();
    final record = BackupRecord(
      id: 'enc',
      filename: 'b.sbe',
      timestamp: DateTime(2026),
      sizeBytes: 1,
      location: BackupLocation.local,
    );

    await expectLater(
      container
          .read(backupOperationProvider.notifier)
          .restoreFromBackup(record),
      throwsA(isA<BackupEncryptedException>()),
    );
    expect(
      container.read(backupOperationProvider).status,
      BackupOperationStatus.idle,
    );

    await container
        .read(backupOperationProvider.notifier)
        .restoreFromBackup(record, encryptionSecret: 'pw');
    expect(service.lastSecret, 'pw');
  });

  test('copyWith preserves sweep progress unless asked to clear it', () {
    const state = BackupOperationState(
      status: BackupOperationStatus.inProgress,
      isRestoring: true,
      sweepProgress: SafetyReviewSweepProgress(done: 3, total: 10),
    );

    // An unrelated copyWith must not blank an in-flight sweep.
    final touched = state.copyWith(message: 'something else');
    expect(touched.sweepProgress, isNotNull);
    expect(touched.sweepProgress!.done, 3);

    expect(state.copyWith(clearSweepProgress: true).sweepProgress, isNull);
    expect(
      state
          .copyWith(
            sweepProgress: const SafetyReviewSweepProgress(done: 4, total: 10),
          )
          .sweepProgress!
          .done,
      4,
    );
  });

  test('copyWith keeps the restored file only on a finished restore', () {
    const done = BackupOperationState(
      status: BackupOperationStatus.restoreComplete,
      restoredFrom: RestoredBackup(fileName: 'b.db'),
    );

    // Still finished: an unrelated field change keeps the name.
    expect(done.copyWith(message: 'x').restoredFrom?.fileName, 'b.db');
    // Any other status drops it, so no later operation names this file.
    expect(
      done.copyWith(status: BackupOperationStatus.inProgress).restoredFrom,
      isNull,
    );
    expect(
      const BackupOperationState()
          .copyWith(
            status: BackupOperationStatus.restoreComplete,
            restoredFrom: const RestoredBackup(fileName: 'c.db'),
          )
          .restoredFrom
          ?.fileName,
      'c.db',
    );
  });

  test('a restore runs the post-restore safety sweep', () async {
    final sweep = _FakePostRestoreSafetyReview();
    final container = makeContainer(sweep: sweep);

    await container
        .read(backupOperationProvider.notifier)
        .restoreFromFilePath(await tempBackupPath('sweep'));

    expect(sweep.calls, 1);
    expect(
      container.read(backupOperationProvider).status,
      BackupOperationStatus.restoreComplete,
    );
  });

  test('restoreFromBackup runs the sweep too', () async {
    final sweep = _FakePostRestoreSafetyReview();
    final container = makeContainer(sweep: sweep);
    final record = BackupRecord(
      id: 'r1',
      filename: 'b.db',
      timestamp: DateTime(2026),
      sizeBytes: 1,
      location: BackupLocation.local,
    );

    await container
        .read(backupOperationProvider.notifier)
        .restoreFromBackup(record);

    expect(sweep.calls, 1);
  });

  test('sweep progress is published while the barrier is still up', () async {
    final sweep = _FakePostRestoreSafetyReview()..emit = const [(0, 2), (1, 2)];
    final container = makeContainer(sweep: sweep);

    final seen = <BackupOperationState>[];
    final sub = container.listen(
      backupOperationProvider,
      (_, next) => seen.add(next),
    );
    addTearDown(sub.close);

    await container
        .read(backupOperationProvider.notifier)
        .restoreFromFilePath(await tempBackupPath('progress'));

    final published = seen
        .where((s) => s.sweepProgress != null)
        .map((s) => s.sweepProgress!)
        .toList();
    expect(published, isNotEmpty);
    expect(published.last.done, 1);
    expect(published.last.total, 2);
    // The barrier must stay up for the whole sweep, or the user could touch
    // the database while it is being analyzed.
    expect(
      seen.where((s) => s.sweepProgress != null).every((s) => s.isRestoring),
      isTrue,
    );
  });

  test('a sweep failure still completes the restore', () async {
    final sweep = _FakePostRestoreSafetyReview()..throwOnRun = true;
    final container = makeContainer(sweep: sweep);

    await container
        .read(backupOperationProvider.notifier)
        .restoreFromFilePath(await tempBackupPath('boom'));

    expect(
      container.read(backupOperationProvider).status,
      BackupOperationStatus.restoreComplete,
      reason: 'the data restore already succeeded; the sweep is a convenience',
    );
  });

  test('skipSafetyReviewSweep is visible to the running sweep', () async {
    final sweep = _FakePostRestoreSafetyReview();
    final container = makeContainer(sweep: sweep);

    final notifier = container.read(backupOperationProvider.notifier);
    await notifier.restoreFromFilePath(await tempBackupPath('skip'));

    expect(sweep.capturedIsCancelled, isNotNull);
    expect(sweep.capturedIsCancelled!(), isFalse);
    notifier.skipSafetyReviewSweep();
    expect(sweep.capturedIsCancelled!(), isTrue);
  });

  test(
    'a missing restore source lands on error, not restoreComplete',
    () async {
      // Issue #1344. DatabaseService.restore leaves the live database alone
      // when the source file is gone and reports that as a typed failure. The
      // notifier must not reach restoreComplete (which pushes the Restore
      // Complete page and offers the restart), or a user recovering from data
      // loss cannot tell "nothing happened" from "restored an empty library".
      final sweep = _FakePostRestoreSafetyReview();
      final container = makeContainer(sweep: sweep);
      service.sourceMissing = true;

      await container
          .read(backupOperationProvider.notifier)
          .restoreFromFilePath(await tempBackupPath('missing'));

      final state = container.read(backupOperationProvider);
      expect(state.status, BackupOperationStatus.error);
      expect(state.isRestoring, isFalse, reason: 'the barrier must come down');
      expect(
        state.message,
        'Nothing was restored: the backup file could not be found. '
        'Your current data is unchanged.',
      );
      expect(sweep.calls, 0, reason: 'nothing was restored, nothing to review');
    },
  );

  test('restoreFromBackup reports a missing source the same way', () async {
    final container = makeContainer();
    service.sourceMissing = true;
    final record = BackupRecord(
      id: 'r-missing',
      filename: 'gone.db',
      timestamp: DateTime(2026),
      sizeBytes: 1,
      location: BackupLocation.local,
    );

    await container
        .read(backupOperationProvider.notifier)
        .restoreFromBackup(record);

    final state = container.read(backupOperationProvider);
    expect(state.status, BackupOperationStatus.error);
    expect(state.isRestoring, isFalse);
    expect(state.message, startsWith('Nothing was restored'));
  });

  group('restoreFromDatabaseCopy', () {
    test('threads the path and mode, runs the sweep and completes', () async {
      final sweep = _FakePostRestoreSafetyReview();
      final container = makeContainer(sweep: sweep);

      await container
          .read(backupOperationProvider.notifier)
          .restoreFromDatabaseCopy(
            '/db/submersion.db.pre-restore.20260926T134501Z',
            mode: RestoreMode.replace,
          );

      expect(service.calls, ['restoreFromDatabaseCopy']);
      expect(
        service.lastCopyPath,
        '/db/submersion.db.pre-restore.20260926T134501Z',
      );
      expect(service.lastMode, RestoreMode.replace);
      expect(sweep.calls, 1);
      expect(
        container.read(backupOperationProvider).status,
        BackupOperationStatus.restoreComplete,
      );
    });

    test('reports a refused copy as a failed restore', () async {
      final container = makeContainer();
      service.copyError = const BackupException('newer build');

      await container
          .read(backupOperationProvider.notifier)
          .restoreFromDatabaseCopy('/db/copy');

      final state = container.read(backupOperationProvider);
      expect(state.status, BackupOperationStatus.error);
      expect(state.message, contains('newer build'));
    });

    test('reports a vanished copy as nothing restored', () async {
      final container = makeContainer();
      service.sourceMissing = true;

      await container
          .read(backupOperationProvider.notifier)
          .restoreFromDatabaseCopy('/db/copy');

      final state = container.read(backupOperationProvider);
      expect(state.status, BackupOperationStatus.error);
      expect(state.isRestoring, isFalse, reason: 'the barrier must come down');
      expect(state.message, startsWith('Nothing was restored'));
    });
  });

  // Issue #5347: the Restore Complete screen names the file that went in, so
  // the finished state carries it from every restore entry point.
  test('a failed restore reads the set-aside databases again for a page that '
      'holds them', () async {
    var reads = 0;
    final container = makeContainer(
      readSetAside: () async {
        reads++;
        return const [];
      },
    );
    container.listen(quarantinedDatabasesProvider, (_, _) {});
    await container.read(quarantinedDatabasesProvider.future);
    expect(reads, 1);

    service.sourceMissing = true;
    await container
        .read(backupOperationProvider.notifier)
        .restoreFromFilePath('gone.db');
    await container.read(quarantinedDatabasesProvider.future);

    expect(
      container.read(backupOperationProvider).status,
      BackupOperationStatus.error,
    );
    expect(reads, 2);
  });

  group('the finished state names the restored file', () {
    test('a history restore names the record and its time', () async {
      final container = makeContainer();
      final made = DateTime(2026, 12, 3, 9, 30);
      final record = BackupRecord(
        id: 'r-name',
        filename: 'submersion_backup_2026-12-03.db',
        timestamp: made,
        sizeBytes: 1,
        location: BackupLocation.local,
      );

      await container
          .read(backupOperationProvider.notifier)
          .restoreFromBackup(record);

      final restored = container.read(backupOperationProvider).restoredFrom;
      expect(restored?.fileName, 'submersion_backup_2026-12-03.db');
      expect(restored?.madeAt, made);
    });

    test('a file restore names what the caller says it picked', () async {
      final container = makeContainer();
      final path = await tempBackupPath('named');
      final modified = DateTime(2026, 11, 30, 18);

      await container
          .read(backupOperationProvider.notifier)
          .restoreFromFilePath(
            path,
            restoredFrom: RestoredBackup(
              fileName: 'Picked backup.db',
              madeAt: modified,
            ),
          );

      final restored = container.read(backupOperationProvider).restoredFrom;
      expect(restored?.fileName, 'Picked backup.db');
      expect(restored?.madeAt, modified);
    });

    test('a file restore with no name given names the path', () async {
      final container = makeContainer();
      final path = await tempBackupPath('unnamed');

      await container
          .read(backupOperationProvider.notifier)
          .restoreFromFilePath(path);

      final restored = container.read(backupOperationProvider).restoredFrom;
      expect(restored?.fileName, p.basename(path));
      expect(restored?.madeAt, isNull);
    });

    test('a set-aside copy restore names the copy', () async {
      final container = makeContainer();
      final copyPath = p.join(
        Directory.systemTemp.path,
        'submersion.db.replaced-1.db',
      );

      await container
          .read(backupOperationProvider.notifier)
          .restoreFromDatabaseCopy(copyPath);

      expect(
        container.read(backupOperationProvider).restoredFrom?.fileName,
        'submersion.db.replaced-1.db',
      );
    });

    test('a failed restore names nothing', () async {
      final container = makeContainer();
      service.sourceMissing = true;
      final path = await tempBackupPath('failed');

      await container
          .read(backupOperationProvider.notifier)
          .restoreFromFilePath(path);

      expect(container.read(backupOperationProvider).restoredFrom, isNull);
    });
  });

  test('backup encryption providers wire their real dependencies', () async {
    final container = makeContainer(overrideService: false);
    // Reading the real provider bodies constructs each service with its
    // injected key store (issue #580 wiring).
    expect(container.read(backupEncryptionKeyStoreProvider), isNotNull);
    expect(container.read(backupEncryptionServiceProvider), isNotNull);
    expect(container.read(backupServiceProvider), isNotNull);
  });

  test('a failed restore shows the safety backup it made to a page that '
      'holds the history', () async {
    final container = makeContainer();
    container.listen(backupHistoryProvider, (_, _) {});
    expect(await container.read(backupHistoryProvider.future), isEmpty);
    expect(container.read(backupSettingsProvider).lastBackupTime, isNull);

    final at = DateTime(2026, 1, 2);
    BackupRecord record(String id) => BackupRecord(
      id: id,
      filename: '$id.db',
      timestamp: at,
      sizeBytes: 1,
      location: BackupLocation.local,
    );
    service
      ..safetyBackup = record('safety')
      ..sourceMissing = true;
    await container
        .read(backupOperationProvider.notifier)
        .restoreFromBackup(record('chosen'));

    expect(
      container.read(backupOperationProvider).status,
      BackupOperationStatus.error,
    );
    final history = await container.read(backupHistoryProvider.future);
    expect([for (final r in history) r.id], ['safety']);
    expect(container.read(backupSettingsProvider).lastBackupTime, at);
  });
}
