import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite3;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/backup/data/services/backup_note_stamp.dart';
import 'package:submersion/features/backup/domain/entities/restore_mode.dart';
import 'package:submersion/features/backup/domain/exceptions/backup_encrypted_exception.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/backup/presentation/widgets/restore_confirmation_dialog.dart';
import 'package:submersion/features/setup_wizard/presentation/widgets/steps/restore_step.dart';

import '../../../../../helpers/mock_file_picker_platform.dart';
import '../../../../../helpers/pump_until.dart';
import '../../../../../helpers/test_app.dart';

class _FakeBackupOp extends StateNotifier<BackupOperationState>
    implements BackupOperationNotifier {
  _FakeBackupOp(super.state);

  void push(BackupOperationState next) => state = next;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Mimics the real provider's encrypted-restore contract: the first attempt
/// (no secret) throws [BackupEncryptedException]; a retry with a secret
/// succeeds. Records the secrets it was called with.
class _EncryptedBackupOp extends StateNotifier<BackupOperationState>
    implements BackupOperationNotifier {
  _EncryptedBackupOp() : super(const BackupOperationState());

  final secretsSeen = <String?>[];
  final namesSeen = <String?>[];

  @override
  Future<void> restoreFromFilePath(
    String filePath, {
    RestoreMode mode = RestoreMode.merge,
    String? encryptionSecret,
    RestoredBackup? restoredFrom,
  }) async {
    secretsSeen.add(encryptionSecret);
    namesSeen.add(restoredFrom?.fileName);
    if (encryptionSecret == null) throw const BackupEncryptedException();
    state = const BackupOperationState(
      status: BackupOperationStatus.restoreComplete,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Widget build(_FakeBackupOp fake) => testApp(
    overrides: [backupOperationProvider.overrideWith((ref) => fake)],
    child: const RestoreStep(),
  );

  testWidgets('idle shows the choose-file button', (tester) async {
    await tester.pumpWidget(build(_FakeBackupOp(const BackupOperationState())));
    expect(find.text('Choose backup file'), findsOneWidget);
  });

  testWidgets('cancelled picker returns to idle without crashing', (
    tester,
  ) async {
    await tester.pumpWidget(build(_FakeBackupOp(const BackupOperationState())));
    // file_picker 12's default platform throws UnimplementedError for every
    // method (the real ones come from the per-platform packages, which do
    // not register in unit tests), so a cancelled pick has to be stubbed
    // rather than assumed. An empty pickFilesResult means "cancelled".
    final original = FilePickerPlatform.instance;
    FilePickerPlatform.instance = MockFilePickerPlatform();
    addTearDown(() => FilePickerPlatform.instance = original);
    await tester.tap(find.text('Choose backup file'));
    await tester.pumpAndSettle();
    expect(find.text('Restore backup'), findsOneWidget);
    expect(find.text('Choose backup file'), findsOneWidget);
  });

  testWidgets('in-progress shows a spinner and message', (tester) async {
    await tester.pumpWidget(
      build(
        _FakeBackupOp(
          const BackupOperationState(
            status: BackupOperationStatus.inProgress,
            message: 'Restoring backup...',
          ),
        ),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Restoring backup...'), findsOneWidget);
    expect(find.text('Choose backup file'), findsNothing);
  });

  testWidgets('error state shows the message and keeps the button', (
    tester,
  ) async {
    await tester.pumpWidget(
      build(
        _FakeBackupOp(
          const BackupOperationState(
            status: BackupOperationStatus.error,
            message: 'Restore failed: bad file',
          ),
        ),
      ),
    );
    expect(find.text('Restore failed: bad file'), findsOneWidget);
    expect(find.text('Choose backup file'), findsOneWidget);
  });

  testWidgets('picking a file opens the restore confirmation dialog', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('restore_step_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final backup = File('${dir.path}/backup.db')..writeAsBytesSync([1, 2, 3]);

    await tester.pumpWidget(
      testApp(
        overrides: [
          backupOperationProvider.overrideWith(
            (ref) => _FakeBackupOp(const BackupOperationState()),
          ),
        ],
        child: RestoreStep(
          pickBackupFile: () async => (path: backup.path, name: 'backup.db'),
        ),
      ),
    );

    await tester.tap(find.text('Choose backup file'));
    await pumpUntilRealAsync(
      tester,
      () => find.byType(RestoreConfirmationDialog).evaluate().isNotEmpty,
      reason: 'the pick reads the file before the dialog opens',
    );
    await tester.pumpAndSettle();

    expect(find.byType(RestoreConfirmationDialog), findsOneWidget);
  });

  testWidgets('the confirmation shows the note inside the picked file', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('restore_step_note');
    addTearDown(() => dir.deleteSync(recursive: true));
    final backup = p.join(dir.path, 'noted.db');
    final db = sqlite3.sqlite3.open(backup);
    db.execute('CREATE TABLE dives (id TEXT)');
    db.close();
    stampBackupNote(backup, 'Before the Cozumel trip');

    await tester.pumpWidget(
      testApp(
        overrides: [
          backupOperationProvider.overrideWith(
            (ref) => _FakeBackupOp(const BackupOperationState()),
          ),
        ],
        child: RestoreStep(
          pickBackupFile: () async => (path: backup, name: 'noted.db'),
        ),
      ),
    );

    await tester.tap(find.text('Choose backup file'));
    await pumpUntilRealAsync(
      tester,
      () => find.byType(RestoreConfirmationDialog).evaluate().isNotEmpty,
      reason: 'the pick reads the file before the dialog opens',
    );
    await tester.pumpAndSettle();

    expect(find.text('Before the Cozumel trip'), findsOneWidget);
  });

  testWidgets('encrypted backup prompts for the passphrase and retries', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('restore_step_enc_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final backup = File('${dir.path}/backup.sbe')..writeAsBytesSync([1, 2, 3]);
    final fake = _EncryptedBackupOp();

    await tester.pumpWidget(
      testApp(
        overrides: [backupOperationProvider.overrideWith((ref) => fake)],
        child: RestoreStep(
          pickBackupFile: () async => (path: backup.path, name: 'backup.sbe'),
        ),
      ),
    );

    await tester.tap(find.text('Choose backup file'));
    await pumpUntilRealAsync(
      tester,
      () => find.byType(RestoreConfirmationDialog).evaluate().isNotEmpty,
      reason: 'the pick reads the file before the dialog opens',
    );
    await tester.pumpAndSettle();
    expect(find.byType(RestoreConfirmationDialog), findsOneWidget);

    // Confirm the restore (merge). The restore then throws
    // BackupEncryptedException, which must surface a passphrase prompt rather
    // than vanishing into an unhandled async error.
    await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
    await pumpUntilRealAsync(
      tester,
      () => find.text('Unlock encrypted backup').evaluate().isNotEmpty,
      reason: 'the refused restore prompts for the passphrase',
    );
    await tester.pumpAndSettle();
    expect(find.text('Unlock encrypted backup'), findsOneWidget);

    // Entering the secret retries the restore with it.
    await tester.enterText(find.byType(TextField), 'correct horse');
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
    await pumpUntilRealAsync(
      tester,
      () => fake.secretsSeen.length == 2,
      reason: 'the secret retries the restore',
    );
    await tester.pumpAndSettle();
    expect(fake.secretsSeen, [null, 'correct horse']);
    // Both attempts name the picked file for the Restore Complete screen
    // (issue #5347), not the picker's cached path.
    expect(fake.namesSeen, ['backup.sbe', 'backup.sbe']);
  });

  // Restore completion (RestoreCompletePage + restartApp) is now handled at the
  // app root (SubmersionApp), so it fires even if this wizard step is disposed
  // mid-restore. That hand-off is covered in test/app_test.dart.
}
