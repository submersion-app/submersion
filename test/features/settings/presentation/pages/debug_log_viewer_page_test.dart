import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/export/shared/file_export_utils.dart';
import 'package:submersion/core/services/log_file_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/presentation/providers/media_health_providers.dart';
import 'package:submersion/features/settings/presentation/pages/debug_log_viewer_page.dart';
import 'package:submersion/features/settings/presentation/providers/debug_log_providers.dart';
import 'package:submersion/features/settings/presentation/providers/debug_mode_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/log_entry_tile.dart';
import 'package:submersion/features/settings/presentation/widgets/log_filter_bar.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/fake_path_provider.dart';
import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/mock_file_picker_platform.dart';

/// shareLogFile writes its export copy to the temporary directory.
class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.temporaryPath);
  final String temporaryPath;

  @override
  Future<String?> getTemporaryPath() async => temporaryPath;
}

void main() {
  // The stamp's month names are formatted by intl against the process-global
  // Intl.defaultLocale. Pin it so the expected text does not depend on test
  // order, and restore it so the global stays contained. Setting the global
  // makes intl demand real symbol data, so load it first.
  late String? previousLocale;
  setUpAll(() => initializeDateFormatting('en'));
  setUp(() {
    previousLocale = Intl.defaultLocale;
    Intl.defaultLocale = 'en';
  });
  tearDown(() => Intl.defaultLocale = previousLocale);

  late Directory tempDir;
  late LogFileService service;
  late SharedPreferences prefs;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('debug_log_viewer_test_');
    service = LogFileService(logDirectory: tempDir.path);
    await service.initialize();

    SharedPreferences.setMockInitialValues({'debug_mode_enabled': true});
    prefs = await SharedPreferences.getInstance();
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  Widget buildTestWidget() {
    return ProviderScope(
      overrides: [
        logFileServiceProvider.overrideWithValue(service),
        mediaReportBuilderProvider.overrideWithValue(() async => null),
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale('en'),
        home: DebugLogViewerPage(),
      ),
    );
  }

  group('DebugLogViewerPage', () {
    testWidgets('shows "Debug Logs" title in app bar', (tester) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.text('Debug Logs'), findsOneWidget);
    });

    testWidgets('shows LogFilterBar widget', (tester) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.byType(LogFilterBar), findsOneWidget);
    });

    testWidgets('shows action bar with Share, Copy, Save buttons', (
      tester,
    ) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.text('Share'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
    });

    testWidgets('shows empty state message when no log entries exist', (
      tester,
    ) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(
        find.text('No log entries match the current filters'),
        findsOneWidget,
      );
    });

    testWidgets('shows CircularProgressIndicator while loading', (
      tester,
    ) async {
      // Override filteredLogEntriesProvider directly with AsyncValue.loading()
      // so the UI shows the loading indicator without any pending timer.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            logFileServiceProvider.overrideWithValue(service),
            mediaReportBuilderProvider.overrideWithValue(() async => null),
            sharedPreferencesProvider.overrideWithValue(prefs),
            filteredLogEntriesProvider.overrideWithValue(
              const AsyncValue.loading(),
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('en'),
            home: DebugLogViewerPage(),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('shows log entries as LogEntryTile widgets', (tester) async {
      final entries = [
        LogEntry(
          timestamp: DateTime(2026, 3, 27, 10, 0, 0),
          category: LogCategory.app,
          level: LogLevel.info,
          message: 'App started',
        ),
        LogEntry(
          timestamp: DateTime(2026, 3, 27, 10, 0, 0),
          category: LogCategory.bluetooth,
          level: LogLevel.debug,
          message: 'Scanning for devices',
        ),
      ];

      // Override logEntriesProvider to avoid real file I/O, which cannot
      // resolve inside fakeAsync and causes pumpAndSettle to loop forever
      // while CircularProgressIndicator keeps scheduling frames.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            logFileServiceProvider.overrideWithValue(service),
            mediaReportBuilderProvider.overrideWithValue(() async => null),
            sharedPreferencesProvider.overrideWithValue(prefs),
            logEntriesProvider.overrideWith((ref) async => entries),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('en'),
            home: DebugLogViewerPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(LogEntryTile), findsNWidgets(2));
      expect(find.text('App started'), findsOneWidget);
      expect(find.text('Scanning for devices'), findsOneWidget);
      // Each row carries its date through the real settings chain, in the
      // default date format (#4993).
      expect(find.text('Mar 27, 2026 10:00:00.000'), findsNWidgets(2));
    });

    testWidgets('search toggle shows TextField with hint "Search logs..."', (
      tester,
    ) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      // Initially no search field
      expect(find.byType(TextField), findsNothing);

      // Tap the search icon
      await tester.tap(find.byIcon(Icons.search));
      // Use pump() instead of pumpAndSettle() because autofocus on the
      // TextField triggers an animation that never fully settles.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Search logs...'), findsOneWidget);
    });

    testWidgets('search close icon hides the search field', (tester) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      // Open search
      await tester.tap(find.byIcon(Icons.search));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(TextField), findsOneWidget);

      // Close search
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(TextField), findsNothing);
      // Title text should be visible again
      expect(find.text('Debug Logs'), findsOneWidget);
    });

    testWidgets('clear logs removes entries via popup menu', (tester) async {
      // Provide entries via override (not file) so both the initial load and
      // the post-clear re-read avoid real file I/O inside fakeAsync.
      // Because no file is written, clearLog() returns immediately (file
      // doesn't exist), and ref.invalidate re-triggers the override which
      // then returns [].
      final entries = [
        LogEntry(
          timestamp: DateTime(2026, 3, 27, 10, 0, 0),
          category: LogCategory.app,
          level: LogLevel.error,
          message: 'Something went wrong',
        ),
      ];
      var cleared = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            logFileServiceProvider.overrideWithValue(service),
            mediaReportBuilderProvider.overrideWithValue(() async => null),
            sharedPreferencesProvider.overrideWithValue(prefs),
            logEntriesProvider.overrideWith(
              (ref) async => cleared ? <LogEntry>[] : entries,
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('en'),
            home: DebugLogViewerPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify entry is visible
      expect(find.byType(LogEntryTile), findsOneWidget);

      // Open popup menu
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();

      // Mark cleared before tapping so the re-triggered provider returns []
      cleared = true;

      // Tap "Clear Logs"
      await tester.tap(find.text('Clear Logs'));
      await tester.pumpAndSettle();

      // Entries should be cleared
      expect(find.byType(LogEntryTile), findsNothing);
      expect(
        find.text('No log entries match the current filters'),
        findsOneWidget,
      );
    });

    testWidgets('disable debug mode popup item turns off debug mode', (
      tester,
    ) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      // Verify the popup menu contains the "Disable Debug Mode" item.
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      expect(find.text('Disable Debug Mode'), findsOneWidget);

      // Dismiss the popup menu (tapping the menu item would call
      // context.go('/settings') which requires GoRouter, unavailable in
      // this plain MaterialApp test).
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();

      // Exercise the disable action directly via the provider.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DebugLogViewerPage)),
      );
      // disable() keeps the static logger attached to this test's file at
      // warning level (#1826); detach it so later tests do not write into a
      // deleted directory.
      addTearDown(() {
        LoggerService.setFileService(null);
        LoggerService.setMinimumFileLevel(LogLevel.debug);
      });
      await container.read(debugModeNotifierProvider.notifier).disable();

      // SharedPreferences value should have been updated to false.
      expect(prefs.getBool('debug_mode_enabled'), isFalse);
    });

    testWidgets('omits "Disable Debug Mode" when debug mode is off (#1826)', (
      tester,
    ) async {
      // The viewer is now reachable from Settings > About > Diagnostics with
      // debug mode off, where offering to disable it would make no sense.
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();

      expect(find.text('Disable Debug Mode'), findsNothing);
      expect(find.text('Clear Logs'), findsOneWidget);
    });

    group('detail-off notice (#5462)', () {
      const notice =
          'Only warnings, errors, and backup and media activity are kept. '
          'Turn on debug mode to keep everything from now on.';

      testWidgets('says what the log keeps while debug mode is off', (
        tester,
      ) async {
        SharedPreferences.setMockInitialValues({});
        prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(buildTestWidget());
        await tester.pumpAndSettle();

        expect(find.text(notice), findsOneWidget);
        expect(find.text('Turn on'), findsOneWidget);
      });

      testWidgets('Turn on enables debug mode and hides the notice', (
        tester,
      ) async {
        SharedPreferences.setMockInitialValues({});
        prefs = await SharedPreferences.getInstance();
        // enable() attaches this test's file to the static logger; detach it
        // so later tests do not write into a deleted directory.
        addTearDown(() {
          LoggerService.setFileService(null);
          LoggerService.setMinimumFileLevel(LogLevel.debug);
        });

        await tester.pumpWidget(buildTestWidget());
        await tester.pumpAndSettle();
        await tester.tap(find.text('Turn on'));
        await tester.pumpAndSettle();

        expect(prefs.getBool('debug_mode_enabled'), isTrue);
        expect(LoggerService.minimumFileLevel, LogLevel.debug);
        expect(find.text(notice), findsNothing);
      });

      testWidgets('is absent while debug mode is on', (tester) async {
        await tester.pumpWidget(buildTestWidget());
        await tester.pumpAndSettle();

        expect(find.text(notice), findsNothing);
      });
    });

    testWidgets('shows error message when loading fails', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            logFileServiceProvider.overrideWithValue(service),
            mediaReportBuilderProvider.overrideWithValue(() async => null),
            sharedPreferencesProvider.overrideWithValue(prefs),
            filteredLogEntriesProvider.overrideWithValue(
              AsyncValue.error('Test error', StackTrace.current),
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('en'),
            home: DebugLogViewerPage(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Error loading logs: Test error'), findsOneWidget);
    });

    testWidgets('search text input updates the filter query', (tester) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      // Open search
      await tester.tap(find.byIcon(Icons.search));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Enter text in the search field
      await tester.enterText(find.byType(TextField), 'test query');
      await tester.pump();

      expect(find.text('test query'), findsOneWidget);

      // Verify the filter was updated via the provider
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DebugLogViewerPage)),
      );
      expect(
        container.read(logFilterNotifierProvider).searchQuery,
        'test query',
      );
    });

    testWidgets('copy button copies filtered entries and shows snackbar', (
      tester,
    ) async {
      // Set up clipboard mock
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (
            MethodCall call,
          ) async {
            if (call.method == 'Clipboard.setData') return null;
            if (call.method == 'Clipboard.getData') {
              return <String, dynamic>{'text': ''};
            }
            return null;
          });

      final entries = [
        LogEntry(
          timestamp: DateTime(2026, 3, 27, 10, 0, 0),
          category: LogCategory.app,
          level: LogLevel.info,
          message: 'Test entry for copy',
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            logFileServiceProvider.overrideWithValue(service),
            mediaReportBuilderProvider.overrideWithValue(() async => null),
            sharedPreferencesProvider.overrideWithValue(prefs),
            logEntriesProvider.overrideWith((ref) async => entries),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('en'),
            home: DebugLogViewerPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // copyFilteredLogs prefixes the export header, which reads the app
      // version (issue #1246). PackageInfo.fromPlatform NEVER completes under
      // testWidgets, so without this mock the handler stays suspended and the
      // snackbar is never scheduled. Production is covered by the timeout in
      // LogEnvironment.capture; here the normal path is what we want to test.
      PackageInfo.setMockInitialValues(
        appName: 'Submersion',
        packageName: 'app.submersion',
        version: '1.7.6',
        buildNumber: '123',
        buildSignature: '',
      );

      // Tap the Copy button
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();

      // Verify snackbar
      expect(find.text('Filtered logs copied to clipboard'), findsOneWidget);

      // Clean up
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    testWidgets('share button taps without error when no log file exists', (
      tester,
    ) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      // Tap share - should not crash (file doesn't exist, early return)
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();

      // Page should still be visible
      expect(find.text('Debug Logs'), findsOneWidget);
    });

    /// Issue #3606: share_plus takes no files on Linux, so Share saves.
    group('Share where the share sheet takes no files', () {
      late Directory target;
      late MockFilePickerPlatform picker;
      late FilePickerPlatform originalPicker;

      setUp(() async {
        target = Directory(p.join(tempDir.path, 'to'))..createSync();
        final shareTemp = Directory(p.join(tempDir.path, 'tmp'))..createSync();
        useFakePathProvider(_FakePathProvider(shareTemp.path));
        originalPicker = FilePickerPlatform.instance;
        picker = MockFilePickerPlatform();
        FilePickerPlatform.instance = picker;
        debugCanShareFiles = false;
        PackageInfo.setMockInitialValues(
          appName: 'Submersion',
          packageName: 'app.submersion',
          version: '1.7.6',
          buildNumber: '123',
          buildSignature: '',
        );
        await service.writeLine('[2026-03-27T10:00:00.000] [APP] [INFO] hi');
      });
      tearDown(() {
        applyGlobalTestDefaults();
        FilePickerPlatform.instance = originalPicker;
      });

      Future<void> tapShare(
        WidgetTester tester, {
        required bool Function() done,
      }) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              logFileServiceProvider.overrideWithValue(service),
              mediaReportBuilderProvider.overrideWithValue(() async => null),
              sharedPreferencesProvider.overrideWithValue(prefs),
              // The page's own read is real IO, which fakeAsync never ends.
              logEntriesProvider.overrideWith((ref) async => const []),
            ],
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('en'),
              home: DebugLogViewerPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Share'));
        for (var i = 0; i < 100 && !done(); i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();
      }

      bool snackShown() => find.byType(SnackBar).evaluate().isNotEmpty;

      testWidgets('says the logs were saved', (tester) async {
        picker.directoryPathResult = target.path;
        await tapShare(tester, done: snackShown);
        expect(find.text('Saved'), findsOneWidget);
        expect(target.listSync(), hasLength(1));
      });

      testWidgets('says nothing when the picker is cancelled', (tester) async {
        await tapShare(tester, done: () => picker.directoryPicks > 0);
        expect(picker.directoryPicks, 1);
        expect(find.byType(SnackBar), findsNothing);
      });

      testWidgets('says when the logs could not be saved', (tester) async {
        picker.directoryPathResult = p.join(tempDir.path, 'missing');
        await tapShare(tester, done: snackShown);
        expect(find.textContaining("Couldn't save: "), findsOneWidget);
      });
    });

    testWidgets('save button taps without error when no log file exists', (
      tester,
    ) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      // Tap save - should not crash (file doesn't exist, returns null)
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      // Page should still be visible, no snackbar since path is null
      expect(find.text('Debug Logs'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('copy button does nothing when entries are empty', (
      tester,
    ) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      // Tap copy with no entries - should not crash or show snackbar
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
    });
  });
}
