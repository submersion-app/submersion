// Issue #5463: starting a manual backup inserted a "Backing up..." line at
// the top of the Backups page, which pushed every row down in one frame, so
// the diver felt they had mistapped. The row that started the work now shows
// a spinner, and the result arrives as a snack bar, so no row moves.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/backup/data/repositories/backup_preferences.dart';
import 'package:submersion/features/backup/data/services/backup_service.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/presentation/pages/backup_settings_page.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/backup/presentation/providers/quarantined_database_providers.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_actions.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_file_picker_platform.dart';

void main() {
  late Directory tempDir;
  late SharedPreferences prefs;
  late _GatedBackupService service;
  late FilePickerPlatform originalPicker;
  late MockFilePickerPlatform mockPicker;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('bsp_feedback_');
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    service = _GatedBackupService(
      dbAdapter: _FakeBackupDatabaseAdapter(),
      preferences: BackupPreferences(prefs),
    );
    originalPicker = FilePickerPlatform.instance;
    mockPicker = MockFilePickerPlatform();
    FilePickerPlatform.instance = mockPicker;
  });

  tearDown(() async {
    FilePickerPlatform.instance = originalPicker;
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  Widget buildApp() => ProviderScope(
    overrides: [
      localeProvider.overrideWithValue('en'),
      sharedPreferencesProvider.overrideWithValue(prefs),
      backupServiceProvider.overrideWithValue(service),
      cloudStorageProviderProvider.overrideWithValue(null),
      quarantinedDatabasesProvider.overrideWith((ref) async => const []),
      backupHistoryProvider.overrideWith((ref) async => const []),
    ],
    child: const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: BackupSettingsPage(),
    ),
  );

  /// A phone held upright, as in the report.
  void usePhoneView(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  Finder spinnerIn(Finder row) => find.descendant(
    of: row,
    matching: find.byType(CircularProgressIndicator),
  );

  Finder backUpNowRow() => find.byType(BackupNowTile);

  Future<void> confirmBackUpNow(WidgetTester tester) async {
    await tester.tap(find.text('Back up now'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back Up'));
  }

  testWidgets('no row moves while a manual backup runs and finishes', (
    tester,
  ) async {
    usePhoneView(tester);
    service.backupGate = Completer<void>();
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    final before = tester.getTopLeft(backUpNowRow()).dy;

    await confirmBackUpNow(tester);
    await tester.pump();
    expect(tester.getTopLeft(backUpNowRow()).dy, before);

    service.backupGate!.complete();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(backUpNowRow()).dy, before);
  });

  testWidgets('Back up now shows a spinner on its row while it runs', (
    tester,
  ) async {
    usePhoneView(tester);
    service.backupGate = Completer<void>();
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    expect(spinnerIn(backUpNowRow()), findsNothing);
    final height = tester.getSize(backUpNowRow()).height;

    await confirmBackUpNow(tester);
    await tester.pump();
    expect(spinnerIn(backUpNowRow()), findsOneWidget);
    expect(tester.getSize(backUpNowRow()).height, height);
    expect(find.text('Backing up...'), findsNothing);

    service.backupGate!.complete();
    await tester.pumpAndSettle();
    expect(spinnerIn(backUpNowRow()), findsNothing);
  });

  testWidgets('a finished backup is reported in a snack bar', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await confirmBackUpNow(tester);
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.textContaining('Backup created'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a failed backup stays up in a snack bar the diver closes', (
    tester,
  ) async {
    usePhoneView(tester);
    service.backupFailure = StateError('disk full');
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await confirmBackUpNow(tester);
    await tester.pumpAndSettle();

    final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(snackBar.showCloseIcon, isTrue);
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.textContaining('Backup failed'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Save a backup file spins on its row, then reports in a snack '
      'bar', (tester) async {
    usePhoneView(tester);
    mockPicker.directoryPathResult = tempDir.path;
    service.exportGate = Completer<void>();
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    final saveRow = find.ancestor(
      of: find.text('Save a backup file'),
      matching: find.byType(ListTile),
    );
    await tester.scrollUntilVisible(saveRow, 200);
    // Closing the export sheet hands focus back to this row, which may
    // scroll it into view, so the row's size is what must hold.
    final before = tester.getSize(saveRow).height;

    await tester.tap(saveRow);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Save to a folder'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(spinnerIn(saveRow), findsOneWidget);
    expect(tester.getSize(saveRow).height, before);

    service.exportGate!.complete();
    await tester.pumpAndSettle();
    expect(spinnerIn(saveRow), findsNothing);
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.textContaining('Backup exported'),
      ),
      findsOneWidget,
    );
  });
}

class _FakeBackupDatabaseAdapter implements BackupDatabaseAdapter {
  @override
  Future<void> backup(String destinationPath, {String? note}) async =>
      throw UnimplementedError('not used');

  @override
  Future<void> restore(
    String backupPath, {
    void Function(int, int)? onMigrationProgress,
  }) async => throw UnimplementedError('not used');

  @override
  Future<String> get databasePath async => '/fake/db/path';

  @override
  AppDatabase get database => throw UnimplementedError('not used');

  @override
  String? get databaseKeyHex => null;
}

/// Backs up and exports without IO; a gate holds the work open so the page
/// can be read while it runs.
class _GatedBackupService extends BackupService {
  _GatedBackupService({required super.dbAdapter, required super.preferences});

  Completer<void>? backupGate;
  Completer<void>? exportGate;
  Object? backupFailure;

  BackupRecord _record(String id) => BackupRecord(
    id: id,
    filename: '$id.db',
    timestamp: DateTime(2026, 12, 7),
    sizeBytes: 2048,
    location: BackupLocation.local,
    diveCount: 0,
    siteCount: 0,
  );

  @override
  Future<BackupRecord> performBackup({
    bool isAutomatic = false,
    String? note,
    bool pin = false,
  }) async {
    await backupGate?.future;
    if (backupFailure case final failure?) throw failure;
    return _record('now');
  }

  @override
  Future<bool> isCloudBackupBlockedByEncryptionLock() async => false;

  @override
  Future<BackupRecord> exportBackupToPath(
    String destinationPath, {
    String? note,
  }) async {
    await exportGate?.future;
    return _record('exported');
  }
}
