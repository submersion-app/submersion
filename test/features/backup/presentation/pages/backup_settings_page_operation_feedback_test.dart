// Issue #5463: starting a manual backup inserted a "Backing up..." line at
// the top of the Backups page, which pushed every row down in one frame, so
// the diver felt they had mistapped. The row that started the work now shows
// a spinner, and the result arrives as a snack bar, so no row moves.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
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
import 'package:submersion/features/backup/presentation/widgets/backup_history_tile.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_operation_feedback.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_file_picker_platform.dart';
import '../../../../support/haptics_recorder.dart';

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

  Widget buildApp() => withHaptics(
    ProviderScope(
      overrides: [
        localeProvider.overrideWithValue('en'),
        sharedPreferencesProvider.overrideWithValue(prefs),
        backupServiceProvider.overrideWithValue(service),
        cloudStorageProviderProvider.overrideWithValue(null),
        quarantinedDatabasesProvider.overrideWith((ref) async => const []),
        backupHistoryProvider.overrideWith((ref) async => const []),
      ],
      child: const MaterialApp(
        // English labels are asserted, so the locale is pinned.
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BackupSettingsPage(),
      ),
    ),
  );

  List<Override> overrides({List<BackupRecord> history = const []}) => [
    localeProvider.overrideWithValue('en'),
    sharedPreferencesProvider.overrideWithValue(prefs),
    backupServiceProvider.overrideWithValue(service),
    cloudStorageProviderProvider.overrideWithValue(null),
    quarantinedDatabasesProvider.overrideWith((ref) async => const []),
    backupHistoryProvider.overrideWith((ref) async => history),
  ];

  /// The page in [container], or a blank screen when [showPage] is false,
  /// as when the diver has left it.
  Widget buildIn(ProviderContainer container, {bool showPage = true}) =>
      withHaptics(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: showPage
                ? const BackupSettingsPage()
                : const Scaffold(body: SizedBox()),
          ),
        ),
      );

  /// Unmounts the page, then disposes [container], which stops the backup
  /// notifier's desktop timer before the test ends.
  Future<void> disposeContainer(
    WidgetTester tester,
    ProviderContainer container,
  ) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  }

  void closeSnackBar(WidgetTester tester) => tester
      .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
      .removeCurrentSnackBar();

  Finder snackBarText(String text) => find.descendant(
    of: find.byType(SnackBar),
    matching: find.textContaining(text),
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
    final haptics = recordHaptics();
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
    // Watched to the end, so it closes with the success taps (#5715).
    expect(haptics, [Haptic.light, Haptic.light]);
  });

  testWidgets('a failed backup stays up in a snack bar the diver closes', (
    tester,
  ) async {
    usePhoneView(tester);
    final haptics = recordHaptics();
    service.backupFailure = StateError('disk full');
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await confirmBackUpNow(tester);
    await tester.pumpAndSettle();

    final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(snackBar.showCloseIcon, isTrue);
    expect(snackBar.persist, isTrue);
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.textContaining('Backup failed'),
      ),
      findsOneWidget,
    );
    expect(haptics, [Haptic.heavy]);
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

  testWidgets('a backup that ended while the page was closed is reported '
      'when it opens, once', (tester) async {
    usePhoneView(tester);
    final haptics = recordHaptics();
    final container = ProviderContainer(overrides: overrides());
    await tester.pumpWidget(buildIn(container, showPage: false));
    service.backupFailure = StateError('disk full');
    await container.read(backupOperationProvider.notifier).performBackup();

    await tester.pumpWidget(buildIn(container));
    await tester.pumpAndSettle();
    expect(snackBarText('Backup failed'), findsOneWidget);
    // Not watched while it ran, so no haptic when it is told (#5715).
    expect(haptics, isEmpty);
    closeSnackBar(tester);
    await tester.pumpAndSettle();

    // Leave and come back: the same result is not told again.
    await tester.pumpWidget(buildIn(container, showPage: false));
    await tester.pumpAndSettle();
    await tester.pumpWidget(buildIn(container));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);

    await disposeContainer(tester, container);
  });

  testWidgets('a state put back after a scheduled run is not told again', (
    tester,
  ) async {
    usePhoneView(tester);
    final container = ProviderContainer(overrides: overrides());
    await tester.pumpWidget(buildIn(container));
    await tester.pumpAndSettle();
    await confirmBackUpNow(tester);
    await tester.pumpAndSettle();
    expect(snackBarText('Backup created'), findsOneWidget);
    final told = container.read(backupOperationProvider);
    closeSnackBar(tester);
    await tester.pumpAndSettle();

    // What checkDesktopBackup does: in progress, then the same state back.
    final notifier = container.read(backupOperationProvider.notifier);
    notifier.state = const BackupOperationState(
      status: BackupOperationStatus.inProgress,
      message: 'Backing up...',
    );
    await tester.pump();
    notifier.state = told;
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);

    await disposeContainer(tester, container);
  });

  testWidgets('Back up now confirmed during a running backup waits and then '
      'makes the diver\'s own', (tester) async {
    usePhoneView(tester);
    final container = ProviderContainer(overrides: overrides());
    await tester.pumpWidget(buildIn(container));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back up now'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Before the trip');

    service.backupGate = Completer<void>();
    final other = container
        .read(backupOperationProvider.notifier)
        .performBackup(note: 'scheduled');
    await tester.tap(find.text('Back Up'));
    await tester.pump();
    expect(spinnerIn(backUpNowRow()), findsOneWidget);
    expect(service.notes, ['scheduled']);

    service.backupGate!.complete();
    await other;
    await tester.pumpAndSettle();
    expect(service.notes, ['scheduled', 'Before the trip']);
    expect(spinnerIn(backUpNowRow()), findsNothing);

    await disposeContainer(tester, container);
  });

  testWidgets('a history row spins in its menu button while its own '
      'operation runs, and keeps its size', (tester) async {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final record = BackupRecord(
      id: 'hist-1',
      filename: 'hist-1.db',
      timestamp: DateTime(2026, 12, 1),
      sizeBytes: 2048,
      location: BackupLocation.local,
      diveCount: 3,
      siteCount: 1,
    );
    final container = ProviderContainer(
      overrides: overrides(history: [record]),
    );
    await tester.pumpWidget(buildIn(container));
    await tester.pumpAndSettle();
    final row = find.byType(BackupHistoryTile);
    await tester.scrollUntilVisible(row, 200);
    final size = tester.getSize(row);
    expect(spinnerIn(row), findsNothing);

    container.read(backupRecordInProgressProvider.notifier).state = 'other';
    await tester.pump();
    expect(spinnerIn(row), findsNothing);

    container.read(backupRecordInProgressProvider.notifier).state = 'hist-1';
    await tester.pump();
    expect(spinnerIn(row), findsOneWidget);
    expect(tester.getSize(row), size);

    await disposeContainer(tester, container);
  });

  testWidgets('deleting a history backup spins its row until it is gone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final record = BackupRecord(
      id: 'hist-1',
      filename: 'hist-1.db',
      timestamp: DateTime(2026, 12, 1),
      sizeBytes: 2048,
      location: BackupLocation.local,
      diveCount: 3,
      siteCount: 1,
    );
    service.deleteGate = Completer<void>();
    final container = ProviderContainer(
      overrides: overrides(history: [record]),
    );
    await tester.pumpWidget(buildIn(container));
    await tester.pumpAndSettle();
    final row = find.byType(BackupHistoryTile);
    await tester.scrollUntilVisible(row, 200);

    await tester.tap(
      find.descendant(of: row, matching: find.byType(PopupMenuButton<String>)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pump();
    await tester.pump();
    expect(spinnerIn(row), findsOneWidget);

    service.deleteGate!.complete();
    await tester.pumpAndSettle();
    expect(container.read(backupRecordInProgressProvider), isNull);
    expect(snackBarText('Backup deleted'), findsOneWidget);

    await disposeContainer(tester, container);
  });

  test("a second row's action leaves the running row's mark alone", () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final busy = container.read(backupRecordInProgressProvider.notifier);
    final gate = Completer<void>();
    final first = runForBackupRecord(busy, 'row-a', () => gate.future);
    expect(busy.state, 'row-a');

    // Row B's action, turned away at once because row A's still runs.
    await runForBackupRecord(busy, 'row-b', () async {
      expect(busy.state, 'row-a');
    });
    expect(busy.state, 'row-a');

    gate.complete();
    await first;
    expect(busy.state, isNull);
  });

  group('snackBarFor', () {
    const done = BackupOperationState(
      status: BackupOperationStatus.success,
      message: 'Backup created: 2 KB',
    );

    test('tells a result once', () {
      expect(BackupOperationSnackBars.snackBarFor(done), isNotNull);
      expect(
        BackupOperationSnackBars.snackBarFor(done, reported: done),
        isNull,
      );
    });

    test('says nothing while running, when idle or for a quiet message', () {
      expect(
        BackupOperationSnackBars.snackBarFor(
          const BackupOperationState(
            status: BackupOperationStatus.inProgress,
            message: 'Backing up...',
          ),
        ),
        isNull,
      );
      expect(
        BackupOperationSnackBars.snackBarFor(const BackupOperationState()),
        isNull,
      );
      expect(
        BackupOperationSnackBars.snackBarFor(
          done,
          quietMessages: {'Backup created: 2 KB'},
        ),
        isNull,
      );
    });

    test('a long result can be closed and stays longer', () {
      final long = BackupOperationSnackBars.snackBarFor(
        BackupOperationState(
          status: BackupOperationStatus.success,
          message: 'Backup created: 2 KB. ${'It was saved here only. ' * 4}',
        ),
      )!;
      expect(long.showCloseIcon, isTrue);
      expect(long.duration, const Duration(seconds: 10));
      final short = BackupOperationSnackBars.snackBarFor(done)!;
      expect(short.showCloseIcon, isNot(isTrue));
    });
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

  /// Each backup's note, in the order they started.
  final notes = <String?>[];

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
    notes.add(note);
    await backupGate?.future;
    if (backupFailure case final failure?) throw failure;
    return _record('now');
  }

  @override
  Future<bool> isCloudBackupBlockedByEncryptionLock() async => false;

  Completer<void>? deleteGate;

  @override
  Future<bool> mayBeAnotherDevicesCopy(BackupRecord record) async => false;

  @override
  Future<void> deleteBackup(BackupRecord record) async {
    await deleteGate?.future;
  }

  @override
  Future<BackupRecord> exportBackupToPath(
    String destinationPath, {
    String? note,
  }) async {
    await exportGate?.future;
    return _record('exported');
  }
}
