import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite3;
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/database_version_exception.dart';
import 'package:submersion/core/presentation/pages/startup_page.dart';
import 'package:submersion/core/presentation/pages/lock_screen_view.dart';
import 'package:submersion/core/presentation/widgets/version_mismatch_view.dart';
import 'package:submersion/core/services/database_location_service.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/log_file_service.dart';
import 'package:submersion/core/services/security/database_security_key_store.dart';
import 'package:submersion/core/services/security/database_security_service.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/demo_mode/data/demo_paths.dart';
import 'package:submersion/features/demo_mode/data/demo_startup.dart';
import 'package:submersion/features/demo_mode/data/demo_state_store.dart';
import 'package:submersion/features/demo_mode/domain/demo_state.dart';

import '../../../helpers/global_test_defaults.dart';
import '../../../helpers/security_test_kdf.dart';
import '../../../support/fake_keychain_storage.dart';

class _PathLocationService extends DatabaseLocationService {
  _PathLocationService(super.prefs, this._path);

  final String _path;

  @override
  Future<String> getDatabasePath() async => _path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late String realPath;
  late String demoPath;
  late SharedPreferences prefs;
  late LogFileService logFileService;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('startup_demo');
    realPath = p.join(tmp.path, 'submersion.db');
    demoPath = p.join(tmp.path, 'demo_mode', 'submersion_demo.db');
    Directory(p.dirname(demoPath)).createSync(recursive: true);
    // A plaintext SQLite header, as the sample logbook has.
    File(demoPath).writeAsBytesSync([
      ...'SQLite format 3'.codeUnits,
      0,
      ...List.filled(84, 0),
    ]);
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    logFileService = LogFileService(logDirectory: p.join(tmp.path, 'logs'));
    DatabaseSecurityService.instance.resetForTesting();
    DatabaseService.instance.resetForTesting();
  });

  tearDown(() async {
    applyGlobalTestDefaults();
    DatabaseSecurityService.instance.resetForTesting();
    DatabaseService.instance.resetForTesting();
    await tmp.delete(recursive: true);
  });

  Future<void> settleRealAsync(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }
  }

  /// Moves both clocks until [done] holds, then lets what startup still does
  /// land, so a step too many shows as well.
  ///
  /// Each run of startup waits out a one-second splash on the fake clock
  /// alongside the open, and leaving demo mode writes and deletes files on
  /// the real one. How long the files take depends on the machine: a fixed
  /// wait was over too soon in CI now and then (issue #6279).
  Future<void> settleUntil(
    WidgetTester tester,
    bool Function() done, {
    required String reason,
  }) async {
    const maxRounds = 1000;
    for (var round = 0; round < maxRounds && !done(); round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    if (!done()) fail('startup: not within $maxRounds rounds ($reason)');
    await settleRealAsync(tester);
  }

  Widget wrapper({
    required List<String> probed,
    required void Function() onInitializeStarted,
  }) => StartupWrapper(
    prefs: prefs,
    logFileService: logFileService,
    locationService: _PathLocationService(prefs, realPath),
    demoStartupOverride: () async {
      DemoModeGate.instance.markActive(true);
      return DemoStartupDecision(demoPath);
    },
    initializerOverride: (_) {
      onInitializeStarted();
      return Completer<void>().future;
    },
    schemaVersionProbeOverride: (path) {
      probed.add(path);
      return (needsMigration: false, totalSteps: 0);
    },
  );

  testWidgets('demo mode active: the schema probe targets the demo file', (
    tester,
  ) async {
    final probed = <String>[];
    var started = false;

    await tester.pumpWidget(
      wrapper(probed: probed, onInitializeStarted: () => started = true),
    );
    await settleUntil(tester, () => started, reason: 'startup goes on');

    expect(probed, [demoPath]);
    expect(started, isTrue);
    expect(DatabaseService.instance.databaseKeyHex, isNull);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets(
    'demo mode with encryption and app lock on: the lock still prompts, the '
    'encryption flag stays on, and the demo file opens without the key',
    (tester) async {
      await tester.runAsync(() async {
        await DatabaseSecurityService.instance.configure(
          prefs: prefs,
          keyStore: DatabaseSecurityKeyStore(storage: InMemoryKeychain()),
        );
        await DatabaseSecurityService.instance.enableSecurity(
          password: 'hunter2',
          dbPath: realPath,
          kdf: testKdf,
        );
        final security = DatabaseSecurityService.instance;
        await security.preferences.setDbEncryptionEnabled(true);
        await security.refreshDerivedKey();
        final real = DatabaseService.openRaw(
          realPath,
          mode: sqlite3.OpenMode.readWriteCreate,
          keyHex: security.databaseKeyHex,
        );
        real.execute('CREATE TABLE placeholder (x)');
        real.execute(
          'PRAGMA user_version = ${AppDatabase.currentSchemaVersion}',
        );
        real.close();
        await security.setAppLockEnabled(true);
        DatabaseSecurityService.instance.resetForTesting();
        await DatabaseSecurityService.instance.configure(
          prefs: prefs,
          keyStore: DatabaseSecurityKeyStore(storage: InMemoryKeychain()),
        );
      });
      final probed = <String>[];
      var started = false;

      await tester.pumpWidget(
        wrapper(probed: probed, onInitializeStarted: () => started = true),
      );
      await settleUntil(
        tester,
        () => find.byType(LockScreenView).evaluate().isNotEmpty,
        reason: 'the lock prompts',
      );

      expect(find.byType(LockScreenView), findsOneWidget);
      expect(started, isFalse);

      await tester.enterText(find.byType(TextField), 'hunter2');
      await tester.tap(find.text('Unlock'));
      await settleUntil(tester, () => started, reason: 'startup goes on');

      expect(started, isTrue);
      expect(probed, [demoPath]);
      expect(prefs.getBool('db_encryption_enabled'), isTrue);
      expect(DatabaseService.instance.databaseKeyHex, isNull);
      expect(DatabaseSecurityService.instance.databaseKeyHex, isNotNull);
      await tester.pump(const Duration(seconds: 2));
    },
  );

  group('a sample logbook this build cannot open', () {
    const tooNew = DatabaseVersionMismatchException(
      storedSchemaVersion: AppDatabase.currentSchemaVersion + 1,
      supportedSchemaVersion: AppDatabase.currentSchemaVersion,
    );

    Future<void> settleToOwnLogbook(WidgetTester tester, List<String> probed) =>
        settleUntil(
          tester,
          () => probed.contains(realPath),
          reason: 'the user\'s own logbook is opened',
        );

    Future<void> settleToMismatchScreen(WidgetTester tester) => settleUntil(
      tester,
      () => find.byType(VersionMismatchView).evaluate().isNotEmpty,
      reason: 'the mismatch screen shows',
    );

    /// Startup in demo mode whose open of the n-th database (1-based) runs
    /// [open]. Records which files the schema probe saw and how often demo
    /// mode was abandoned. [abandonError] makes leaving demo mode throw;
    /// [realDemoPaths] leaves it through the real [DemoStartup.abandon].
    Widget failingWrapper({
      required List<String> probed,
      required List<int> abandoned,
      required Future<void> Function(int attempt) open,
      Object? abandonError,
      Object? closeError,
      bool realDemoPaths = false,
    }) {
      var attempt = 0;
      return StartupWrapper(
        prefs: prefs,
        logFileService: logFileService,
        locationService: _PathLocationService(prefs, realPath),
        demoPaths: realDemoPaths ? DemoPaths(tmp.path) : null,
        demoStartupOverride: () async {
          DemoModeGate.instance.markActive(true);
          return DemoStartupDecision(demoPath);
        },
        demoAbandonOverride: realDemoPaths
            ? null
            : () async {
                abandoned.add(attempt);
                if (abandonError != null) throw abandonError;
                DemoModeGate.instance.markActive(false);
              },
        closeDatabaseOverride: closeError == null
            ? null
            : () async => throw closeError,
        initializerOverride: (_) => open(++attempt),
        schemaVersionProbeOverride: (path) {
          probed.add(path);
          return (needsMigration: false, totalSteps: 0);
        },
      );
    }

    testWidgets('one too new after a downgrade leaves demo mode and opens '
        'the user\'s own logbook, with no mismatch screen', (tester) async {
      final probed = <String>[];
      final abandoned = <int>[];

      await tester.pumpWidget(
        failingWrapper(
          probed: probed,
          abandoned: abandoned,
          open: (attempt) =>
              attempt == 1 ? Future.error(tooNew) : Completer<void>().future,
        ),
      );
      await settleToOwnLogbook(tester, probed);

      expect(probed, [demoPath, realPath]);
      expect(abandoned, [1]);
      expect(find.byType(VersionMismatchView), findsNothing);
      expect(DemoModeGate.instance.isActive, isFalse);
      expect(find.textContaining('DemoModeSealedException'), findsNothing);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('one that fails to open for another reason also leaves demo '
        'mode rather than offering recovery for the sample', (tester) async {
      final probed = <String>[];
      final abandoned = <int>[];

      await tester.pumpWidget(
        failingWrapper(
          probed: probed,
          abandoned: abandoned,
          open: (attempt) => attempt == 1
              ? Future.error(StateError('sample logbook is corrupt'))
              : Completer<void>().future,
        ),
      );
      await settleToOwnLogbook(tester, probed);

      expect(probed, [demoPath, realPath]);
      expect(abandoned, [1]);
      expect(DemoModeGate.instance.isActive, isFalse);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('when the user\'s own logbook is too new as well, its own '
        'mismatch screen shows, outside demo mode', (tester) async {
      final probed = <String>[];
      final abandoned = <int>[];

      await tester.pumpWidget(
        failingWrapper(
          probed: probed,
          abandoned: abandoned,
          open: (_) => Future.error(tooNew),
        ),
      );
      await settleToMismatchScreen(tester);

      expect(probed, [demoPath, realPath]);
      expect(abandoned, [1]);
      expect(find.byType(VersionMismatchView), findsOneWidget);
      expect(DemoModeGate.instance.isActive, isFalse);
      await tester.pump(const Duration(seconds: 2));
    });
    testWidgets('one SQLite refuses to open also leaves demo mode', (
      tester,
    ) async {
      final probed = <String>[];
      final abandoned = <int>[];

      await tester.pumpWidget(
        failingWrapper(
          probed: probed,
          abandoned: abandoned,
          open: (attempt) => attempt == 1
              ? Future.error(
                  sqlite3.SqliteException(
                    extendedResultCode: 776,
                    message: 'attempt to write a readonly database',
                  ),
                )
              : Completer<void>().future,
        ),
      );
      await settleToOwnLogbook(tester, probed);

      expect(probed, [demoPath, realPath]);
      expect(abandoned, [1]);
      expect(DemoModeGate.instance.isActive, isFalse);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('leaving clears the demo state on disk, so the next launch '
        'opens the user\'s logbook', (tester) async {
      final probed = <String>[];
      final store = DemoStateStore(DemoPaths(tmp.path));
      await tester.runAsync(
        () => store.write(
          DemoState(
            phase: DemoPhase.active,
            fromFirstRun: false,
            enteredAt: DateTime.utc(2026, 11, 10),
          ),
        ),
      );

      await tester.pumpWidget(
        failingWrapper(
          probed: probed,
          abandoned: [],
          realDemoPaths: true,
          open: (attempt) =>
              attempt == 1 ? Future.error(tooNew) : Completer<void>().future,
        ),
      );
      await settleToOwnLogbook(tester, probed);

      expect(probed, [demoPath, realPath]);
      expect(Directory(p.dirname(demoPath)).existsSync(), isFalse);
      expect(DemoModeGate.instance.isActive, isFalse);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('when demo mode cannot be left, startup keeps the sample\'s '
        'own screen rather than opening the user\'s logbook with demo '
        'preferences', (tester) async {
      final probed = <String>[];
      final abandoned = <int>[];

      await tester.pumpWidget(
        failingWrapper(
          probed: probed,
          abandoned: abandoned,
          abandonError: const FileSystemException('snapshot unreadable'),
          open: (attempt) =>
              attempt == 1 ? Future.error(tooNew) : Completer<void>().future,
        ),
      );
      await settleToMismatchScreen(tester);

      expect(probed, [demoPath]);
      expect(abandoned, [1]);
      expect(find.byType(VersionMismatchView), findsOneWidget);
      expect(DemoModeGate.instance.isActive, isTrue);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('a sample connection that will not close is not swapped for '
        'the user\'s logbook', (tester) async {
      final probed = <String>[];
      final abandoned = <int>[];

      await tester.pumpWidget(
        failingWrapper(
          probed: probed,
          abandoned: abandoned,
          closeError: TimeoutException('close never acknowledged'),
          open: (attempt) =>
              attempt == 1 ? Future.error(tooNew) : Completer<void>().future,
        ),
      );
      await settleToMismatchScreen(tester);

      expect(probed, [demoPath]);
      expect(abandoned, isEmpty);
      expect(find.byType(VersionMismatchView), findsOneWidget);
      expect(DemoModeGate.instance.isActive, isTrue);
      await tester.pump(const Duration(seconds: 2));
    });
  });
}
