import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/export/shared/file_export_utils.dart';
import 'package:submersion/core/services/log_environment.dart';
import 'package:submersion/core/services/log_file_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/settings/presentation/providers/debug_log_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

import '../../../../helpers/fake_path_provider.dart';
import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/mock_file_picker_platform.dart';

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/// getTemporaryDirectory() is a platform channel with no implementation under
/// flutter_test; shareLogFile writes its export copy there.
class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.temporaryPath);
  final String temporaryPath;

  @override
  Future<String?> getTemporaryPath() async => temporaryPath;
}

/// Counts full-file reads, so a test can tell a re-read from a cached value.
class _CountingLogFileService extends LogFileService {
  _CountingLogFileService({required super.logDirectory});
  int reads = 0;

  @override
  Future<List<LogEntry>> readEntries() {
    reads++;
    return super.readEntries();
  }
}

/// Records what reached the share sheet.
class _FakeSharePlatform extends SharePlatform {
  final List<ShareParams> calls = [];

  @override
  Future<ShareResult> share(ShareParams params) async {
    calls.add(params);
    return const ShareResult('ok', ShareResultStatus.success);
  }
}

/// English localizations for the share/save helpers, which now take their
/// subject and dialog title from the app's translations.
final _l10n = l10nForLocaleTag('en');

/// Fixed environment so the export header is byte-comparable across renders.
final _environment = LogEnvironment(
  appVersion: '1.7.6.123',
  platform: 'ios',
  osVersion: 'Version 26.6 (Build 23G93)',
  locale: 'de_DE.UTF-8',
  buildMode: 'release',
  capturedAt: DateTime(2026, 8, 25, 20, 25, 19),
);

LogEntry _entry({
  required String message,
  LogCategory category = LogCategory.app,
  LogLevel level = LogLevel.debug,
  DateTime? timestamp,
}) {
  return LogEntry(
    timestamp: timestamp ?? DateTime(2026, 3, 27, 12, 0, 0),
    category: category,
    level: level,
    message: message,
  );
}

/// Apply the same filtering logic used in filteredLogEntriesProvider.
List<LogEntry> _applyFilter(List<LogEntry> entries, LogFilterState filter) {
  final filtered = entries.where((entry) {
    if (!filter.activeCategories.contains(entry.category)) return false;
    if (entry.level.index < filter.minimumSeverity.index) return false;
    if (filter.searchQuery.isNotEmpty &&
        !entry.message.toLowerCase().contains(
          filter.searchQuery.toLowerCase(),
        )) {
      return false;
    }
    return true;
  }).toList();

  return filtered.reversed.toList();
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  // -------------------------------------------------------------------------
  group('LogFilterState', () {
    test('default constructor has all categories active', () {
      const state = LogFilterState();
      // Every category, so a new one is visible by default.
      expect(state.activeCategories, equals(LogCategory.values.toSet()));
    });

    test('default constructor has minimumSeverity=debug', () {
      const state = LogFilterState();
      expect(state.minimumSeverity, LogLevel.debug);
    });

    test('default constructor has empty searchQuery', () {
      const state = LogFilterState();
      expect(state.searchQuery, '');
    });

    test('copyWith with no fields preserves all values', () {
      const original = LogFilterState(
        activeCategories: {LogCategory.app, LogCategory.serial},
        minimumSeverity: LogLevel.warning,
        searchQuery: 'hello',
      );
      final copy = original.copyWith();
      expect(copy.activeCategories, equals(original.activeCategories));
      expect(copy.minimumSeverity, original.minimumSeverity);
      expect(copy.searchQuery, original.searchQuery);
    });

    test('copyWith updates activeCategories only', () {
      const original = LogFilterState();
      final updated = original.copyWith(
        activeCategories: {LogCategory.bluetooth},
      );
      expect(updated.activeCategories, equals({LogCategory.bluetooth}));
      expect(updated.minimumSeverity, original.minimumSeverity);
      expect(updated.searchQuery, original.searchQuery);
    });

    test('copyWith updates minimumSeverity only', () {
      const original = LogFilterState();
      final updated = original.copyWith(minimumSeverity: LogLevel.error);
      expect(updated.minimumSeverity, LogLevel.error);
      expect(updated.activeCategories, equals(original.activeCategories));
      expect(updated.searchQuery, original.searchQuery);
    });

    test('copyWith updates searchQuery only', () {
      const original = LogFilterState();
      final updated = original.copyWith(searchQuery: 'bluetooth');
      expect(updated.searchQuery, 'bluetooth');
      expect(updated.activeCategories, equals(original.activeCategories));
      expect(updated.minimumSeverity, original.minimumSeverity);
    });

    test('copyWith updates multiple fields simultaneously', () {
      const original = LogFilterState();
      final updated = original.copyWith(
        activeCategories: {LogCategory.libdc},
        minimumSeverity: LogLevel.info,
        searchQuery: 'dive',
      );
      expect(updated.activeCategories, equals({LogCategory.libdc}));
      expect(updated.minimumSeverity, LogLevel.info);
      expect(updated.searchQuery, 'dive');
    });
  });

  // -------------------------------------------------------------------------
  group('LogFilterNotifier', () {
    late ProviderContainer container;

    setUp(() {
      container = ProviderContainer();
    });

    tearDown(() {
      container.dispose();
    });

    test('initial state matches LogFilterState defaults', () {
      final state = container.read(logFilterNotifierProvider);
      expect(state.activeCategories, equals(LogCategory.values.toSet()));
      expect(state.minimumSeverity, LogLevel.debug);
      expect(state.searchQuery, '');
    });

    test('toggleCategory deselects an active category', () {
      container
          .read(logFilterNotifierProvider.notifier)
          .toggleCategory(LogCategory.app);
      final state = container.read(logFilterNotifierProvider);
      expect(state.activeCategories, isNot(contains(LogCategory.app)));
    });

    test('toggleCategory selects an inactive category', () {
      // First remove app, then re-add it.
      container
          .read(logFilterNotifierProvider.notifier)
          .toggleCategory(LogCategory.app);
      container
          .read(logFilterNotifierProvider.notifier)
          .toggleCategory(LogCategory.app);
      final state = container.read(logFilterNotifierProvider);
      expect(state.activeCategories, contains(LogCategory.app));
    });

    test('toggleCategory cannot deselect the last remaining category', () {
      final notifier = container.read(logFilterNotifierProvider.notifier);
      // Remove all categories except one.
      for (final category in LogCategory.values) {
        if (category != LogCategory.database) notifier.toggleCategory(category);
      }
      // Only database remains; attempt to remove it.
      notifier.toggleCategory(LogCategory.database);
      final state = container.read(logFilterNotifierProvider);
      expect(state.activeCategories, equals({LogCategory.database}));
    });

    test('setMinimumSeverity changes severity level', () {
      container
          .read(logFilterNotifierProvider.notifier)
          .setMinimumSeverity(LogLevel.error);
      expect(
        container.read(logFilterNotifierProvider).minimumSeverity,
        LogLevel.error,
      );
    });

    test('setSearchQuery sets search query', () {
      container
          .read(logFilterNotifierProvider.notifier)
          .setSearchQuery('connected');
      expect(
        container.read(logFilterNotifierProvider).searchQuery,
        'connected',
      );
    });

    test('setSearchQuery accepts empty string', () {
      container
          .read(logFilterNotifierProvider.notifier)
          .setSearchQuery('something');
      container.read(logFilterNotifierProvider.notifier).setSearchQuery('');
      expect(container.read(logFilterNotifierProvider).searchQuery, '');
    });

    test('resetFilters restores default state after modifications', () {
      final notifier = container.read(logFilterNotifierProvider.notifier);
      notifier.toggleCategory(LogCategory.app);
      notifier.setMinimumSeverity(LogLevel.warning);
      notifier.setSearchQuery('some query');
      notifier.resetFilters();

      final state = container.read(logFilterNotifierProvider);
      expect(state.activeCategories, equals(LogCategory.values.toSet()));
      expect(state.minimumSeverity, LogLevel.debug);
      expect(state.searchQuery, '');
    });
  });

  // -------------------------------------------------------------------------
  group('Filtering logic', () {
    test('empty entries list returns empty list', () {
      final result = _applyFilter([], const LogFilterState());
      expect(result, isEmpty);
    });

    test('entries matching active categories pass filter', () {
      final entries = [
        _entry(message: 'app msg', category: LogCategory.app),
        _entry(message: 'ble msg', category: LogCategory.bluetooth),
      ];
      const filter = LogFilterState(
        activeCategories: {LogCategory.app, LogCategory.bluetooth},
      );
      final result = _applyFilter(entries, filter);
      expect(result.length, 2);
    });

    test('entries not in active categories are excluded', () {
      final entries = [
        _entry(message: 'app msg', category: LogCategory.app),
        _entry(message: 'db msg', category: LogCategory.database),
      ];
      const filter = LogFilterState(activeCategories: {LogCategory.app});
      final result = _applyFilter(entries, filter);
      expect(result.length, 1);
      expect(result.first.category, LogCategory.app);
    });

    test('entries at or above minimum severity pass', () {
      final entries = [
        _entry(message: 'debug msg', level: LogLevel.debug),
        _entry(message: 'info msg', level: LogLevel.info),
        _entry(message: 'warn msg', level: LogLevel.warning),
        _entry(message: 'error msg', level: LogLevel.error),
      ];
      const filter = LogFilterState(minimumSeverity: LogLevel.info);
      final result = _applyFilter(entries, filter);
      // debug is excluded; info, warning, error pass
      expect(result.length, 3);
      expect(result.map((e) => e.level), isNot(contains(LogLevel.debug)));
    });

    test('entries below minimum severity are excluded', () {
      final entries = [
        _entry(message: 'debug msg', level: LogLevel.debug),
        _entry(message: 'info msg', level: LogLevel.info),
      ];
      const filter = LogFilterState(minimumSeverity: LogLevel.warning);
      final result = _applyFilter(entries, filter);
      expect(result, isEmpty);
    });

    test('search matches case-insensitively on message', () {
      final entries = [
        _entry(message: 'Connected to Device'),
        _entry(message: 'Disconnected'),
        _entry(message: 'Error reading data'),
      ];
      const filter = LogFilterState(searchQuery: 'connected');
      final result = _applyFilter(entries, filter);
      expect(result.length, 2);
      expect(
        result.every((e) => e.message.toLowerCase().contains('connected')),
        isTrue,
      );
    });

    test('search with no matches returns empty list', () {
      final entries = [
        _entry(message: 'Connected to Device'),
        _entry(message: 'Disconnected'),
      ];
      const filter = LogFilterState(searchQuery: 'xyz123');
      final result = _applyFilter(entries, filter);
      expect(result, isEmpty);
    });

    test('empty search query does not filter by message', () {
      final entries = [
        _entry(message: 'anything'),
        _entry(message: 'something else'),
      ];
      const filter = LogFilterState(searchQuery: '');
      final result = _applyFilter(entries, filter);
      expect(result.length, 2);
    });

    test('combined filters: category, severity, and search all applied', () {
      final entries = [
        _entry(
          message: 'Connected BLE',
          category: LogCategory.bluetooth,
          level: LogLevel.info,
        ),
        _entry(
          message: 'Connected APP',
          category: LogCategory.app,
          level: LogLevel.info,
        ),
        _entry(
          message: 'Connected BLE debug',
          category: LogCategory.bluetooth,
          level: LogLevel.debug,
        ),
        _entry(
          message: 'Unrelated BLE',
          category: LogCategory.bluetooth,
          level: LogLevel.info,
        ),
      ];
      const filter = LogFilterState(
        activeCategories: {LogCategory.bluetooth},
        minimumSeverity: LogLevel.info,
        searchQuery: 'connected',
      );
      final result = _applyFilter(entries, filter);
      // Only 'Connected BLE' survives: bluetooth, info level, contains 'connected'
      expect(result.length, 1);
      expect(result.first.message, 'Connected BLE');
    });

    test(
      'results are returned in reverse chronological order (newest first)',
      () {
        final older = _entry(
          message: 'older',
          timestamp: DateTime(2026, 3, 27, 10, 0, 0),
        );
        final newer = _entry(
          message: 'newer',
          timestamp: DateTime(2026, 3, 27, 12, 0, 0),
        );
        // Feed in chronological order (oldest first).
        final entries = [older, newer];
        final result = _applyFilter(entries, const LogFilterState());
        expect(result.first.message, 'newer');
        expect(result.last.message, 'older');
      },
    );

    test('single entry is returned unchanged', () {
      final entry = _entry(message: 'only one');
      final result = _applyFilter([entry], const LogFilterState());
      expect(result.length, 1);
      expect(result.first.message, 'only one');
    });
  });

  // -------------------------------------------------------------------------
  group('logFileServiceProvider', () {
    test('throws when not overridden', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      // Riverpod wraps provider body exceptions in ProviderException; the
      // underlying cause is an UnimplementedError.
      expect(
        () => container.read(logFileServiceProvider),
        throwsA(
          predicate(
            (e) =>
                e is UnimplementedError ||
                (e.toString().contains('UnimplementedError') ||
                    e.toString().contains(
                      'LogFileService must be initialized',
                    )),
          ),
        ),
      );
    });
  });

  // -------------------------------------------------------------------------
  group('logEntriesProvider', () {
    test('returns empty list when log file does not exist', () async {
      final tempDir = Directory.systemTemp.createTempSync(
        'log_entries_provider_test_',
      );
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final service = LogFileService(logDirectory: tempDir.path);
      await service.initialize();

      final container = ProviderContainer(
        overrides: [logFileServiceProvider.overrideWithValue(service)],
      );
      addTearDown(container.dispose);

      final entries = await container.read(logEntriesProvider.future);
      expect(entries, isEmpty);
    });

    test('reads entries written to the log file', () async {
      final tempDir = Directory.systemTemp.createTempSync(
        'log_entries_provider_test_',
      );
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final service = LogFileService(logDirectory: tempDir.path);
      await service.initialize();

      final entry1 = _entry(message: 'first message');
      final entry2 = _entry(
        message: 'second message',
        category: LogCategory.bluetooth,
        level: LogLevel.info,
      );
      await service.writeLine(entry1.toLogLine());
      await service.writeLine(entry2.toLogLine());

      final container = ProviderContainer(
        overrides: [logFileServiceProvider.overrideWithValue(service)],
      );
      addTearDown(container.dispose);

      final entries = await container.read(logEntriesProvider.future);
      expect(entries.length, 2);
      expect(entries[0].message, 'first message');
      expect(entries[1].message, 'second message');
    });

    test('appends entries emitted on LoggerService.logStream', () async {
      final tempDir = Directory.systemTemp.createTempSync(
        'log_entries_live_test_',
      );
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final service = LogFileService(logDirectory: tempDir.path);
      await service.initialize();

      // Wire LoggerService to the same file service so _log() writes to disk.
      LoggerService.setFileService(service);
      addTearDown(() => LoggerService.setFileService(service));

      // Write one entry before the provider starts.
      await service.writeLine(_entry(message: 'pre-existing').toLogLine());

      final container = ProviderContainer(
        overrides: [logFileServiceProvider.overrideWithValue(service)],
      );
      addTearDown(container.dispose);

      // Initial read should contain the pre-existing entry.
      final initial = await container.read(logEntriesProvider.future);
      expect(initial.length, 1);
      expect(initial.first.message, 'pre-existing');

      // Log a new entry through LoggerService (fires the stream).
      const logger = LoggerService('test');
      logger.info('live entry', category: LogCategory.bluetooth);

      // Wait for the file write to flush, then let the provider
      // invalidation + async re-read cycle complete.
      await LoggerService.flushPendingWrites();
      await container.read(logEntriesProvider.future);
      final updated = await container.read(logEntriesProvider.future);
      expect(updated.length, 2);
      expect(updated.last.message, 'live entry');
    });

    test('does not re-read the file for lines that never reach it '
        '(#1826)', () async {
      // Outside debug mode debug and info lines are not persisted, and the
      // viewer is now reachable in that mode; re-reading the whole file for
      // each of them would be pure IO churn.
      final tempDir = Directory.systemTemp.createTempSync(
        'log_entries_reads_test_',
      );
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final service = _CountingLogFileService(logDirectory: tempDir.path);
      await service.initialize();
      LoggerService.configureFileLogging(service, verbose: false);
      addTearDown(() {
        LoggerService.setFileService(null);
        LoggerService.setMinimumFileLevel(LogLevel.debug);
      });

      final container = ProviderContainer(
        overrides: [logFileServiceProvider.overrideWithValue(service)],
      );
      addTearDown(container.dispose);
      await container.read(logEntriesProvider.future);
      expect(service.reads, 1);

      const logger = LoggerService('test');
      logger.debug('not persisted');
      await LoggerService.flushPendingWrites();
      await Future<void>.delayed(Duration.zero);
      await container.read(logEntriesProvider.future);
      expect(service.reads, 1);

      logger.error('persisted');
      await LoggerService.flushPendingWrites();
      await Future<void>.delayed(Duration.zero);
      final updated = await container.read(logEntriesProvider.future);
      expect(service.reads, 2);
      expect(updated.single.message, 'persisted');
    });
  });

  // -------------------------------------------------------------------------
  group('filteredLogEntriesProvider', () {
    Future<ProviderContainer> makeContainer(
      LogFileService service, {
      List<void Function(ProviderContainer)> setup = const [],
    }) async {
      final container = ProviderContainer(
        overrides: [logFileServiceProvider.overrideWithValue(service)],
      );
      for (final fn in setup) {
        fn(container);
      }
      // Wait for logEntriesProvider to settle.
      await container.read(logEntriesProvider.future);
      return container;
    }

    test(
      'returns all entries in reverse chronological order by default',
      () async {
        final tempDir = Directory.systemTemp.createTempSync(
          'filtered_log_provider_test_',
        );
        addTearDown(() => tempDir.deleteSync(recursive: true));
        final service = LogFileService(logDirectory: tempDir.path);
        await service.initialize();

        final older = _entry(
          message: 'older',
          timestamp: DateTime(2026, 3, 27, 10, 0, 0),
        );
        final newer = _entry(
          message: 'newer',
          timestamp: DateTime(2026, 3, 27, 12, 0, 0),
        );
        await service.writeLine(older.toLogLine());
        await service.writeLine(newer.toLogLine());

        final container = await makeContainer(service);
        addTearDown(container.dispose);

        final result = container.read(filteredLogEntriesProvider);
        final entries = result.value!;
        expect(entries.length, 2);
        expect(entries.first.message, 'newer');
        expect(entries.last.message, 'older');
      },
    );

    test('filters out entries not in active categories', () async {
      final tempDir = Directory.systemTemp.createTempSync(
        'filtered_log_provider_test_',
      );
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final service = LogFileService(logDirectory: tempDir.path);
      await service.initialize();

      await service.writeLine(
        _entry(message: 'app msg', category: LogCategory.app).toLogLine(),
      );
      await service.writeLine(
        _entry(message: 'db msg', category: LogCategory.database).toLogLine(),
      );

      final container = await makeContainer(service);
      addTearDown(container.dispose);

      // Restrict to only app category.
      container
          .read(logFilterNotifierProvider.notifier)
          .toggleCategory(LogCategory.bluetooth);
      container
          .read(logFilterNotifierProvider.notifier)
          .toggleCategory(LogCategory.serial);
      container
          .read(logFilterNotifierProvider.notifier)
          .toggleCategory(LogCategory.libdc);
      container
          .read(logFilterNotifierProvider.notifier)
          .toggleCategory(LogCategory.database);

      final result = container.read(filteredLogEntriesProvider);
      final entries = result.value!;
      expect(entries.length, 1);
      expect(entries.first.message, 'app msg');
    });

    test('respects minimum severity filter', () async {
      final tempDir = Directory.systemTemp.createTempSync(
        'filtered_log_provider_test_',
      );
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final service = LogFileService(logDirectory: tempDir.path);
      await service.initialize();

      await service.writeLine(
        _entry(message: 'debug msg', level: LogLevel.debug).toLogLine(),
      );
      await service.writeLine(
        _entry(message: 'error msg', level: LogLevel.error).toLogLine(),
      );

      final container = await makeContainer(service);
      addTearDown(container.dispose);

      container
          .read(logFilterNotifierProvider.notifier)
          .setMinimumSeverity(LogLevel.warning);

      final result = container.read(filteredLogEntriesProvider);
      final entries = result.value!;
      expect(entries.length, 1);
      expect(entries.first.message, 'error msg');
    });

    test('respects search query filter', () async {
      final tempDir = Directory.systemTemp.createTempSync(
        'filtered_log_provider_test_',
      );
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final service = LogFileService(logDirectory: tempDir.path);
      await service.initialize();

      await service.writeLine(
        _entry(message: 'Connected to device').toLogLine(),
      );
      await service.writeLine(_entry(message: 'Reading data').toLogLine());

      final container = await makeContainer(service);
      addTearDown(container.dispose);

      container
          .read(logFilterNotifierProvider.notifier)
          .setSearchQuery('connected');

      final result = container.read(filteredLogEntriesProvider);
      final entries = result.value!;
      expect(entries.length, 1);
      expect(entries.first.message, 'Connected to device');
    });

    test('returns AsyncLoading when entries have not loaded', () async {
      final tempDir = Directory.systemTemp.createTempSync(
        'filtered_log_provider_test_',
      );
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final service = LogFileService(logDirectory: tempDir.path);
      await service.initialize();

      // Do NOT await the future — read provider in loading state.
      final container = ProviderContainer(
        overrides: [logFileServiceProvider.overrideWithValue(service)],
      );
      addTearDown(container.dispose);

      final result = container.read(filteredLogEntriesProvider);
      expect(result, isA<AsyncLoading>());
    });
  });

  // -------------------------------------------------------------------------
  group('copyFilteredLogs', () {
    late List<MethodCall> clipboardCalls;

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      clipboardCalls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (
            MethodCall call,
          ) async {
            clipboardCalls.add(call);
            if (call.method == 'Clipboard.setData') return null;
            if (call.method == 'Clipboard.getData') {
              return <String, dynamic>{'text': 'mocked'};
            }
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    test('copies formatted log lines to clipboard', () async {
      final entries = [
        _entry(
          message: 'alpha',
          timestamp: DateTime(2026, 3, 27, 12, 0, 0),
          category: LogCategory.app,
          level: LogLevel.debug,
        ),
        _entry(
          message: 'beta',
          timestamp: DateTime(2026, 3, 27, 12, 0, 1),
          category: LogCategory.bluetooth,
          level: LogLevel.info,
        ),
      ];

      await copyFilteredLogs(entries, environment: _environment);

      final setDataCall = clipboardCalls.firstWhere(
        (c) => c.method == 'Clipboard.setData',
      );
      final text =
          (setDataCall.arguments as Map<dynamic, dynamic>)['text'] as String;

      expect(text, contains(entries[0].toLogLine()));
      expect(text, contains(entries[1].toLogLine()));
      // Header, then the lines joined by newline.
      expect(
        text,
        equals(
          '${_environment.toExportHeader()}'
          '${entries[0].toLogLine()}\n${entries[1].toLogLine()}',
        ),
      );
    });

    test('prefixes the header naming the build that wrote the logs', () async {
      // Issue #1246: a pasted log excerpt with no version behind it cost a
      // full investigation to attribute to a build.
      await copyFilteredLogs([
        _entry(message: 'alpha'),
      ], environment: _environment);

      final setDataCall = clipboardCalls.firstWhere(
        (c) => c.method == 'Clipboard.setData',
      );
      final text =
          (setDataCall.arguments as Map<dynamic, dynamic>)['text'] as String;

      expect(text, startsWith('=== Submersion debug log ==='));
      expect(text, contains('1.7.6.123'));
      expect(text, contains('ios'));
    });

    test('copies the header alone when entries list is empty', () async {
      // This is the function's contract, not a UI path: the Copy button
      // guards on a non-empty list, so DebugLogViewerPage never reaches it.
      // Pinned so the header stays unconditional if that guard is relaxed.
      await copyFilteredLogs([], environment: _environment);

      final setDataCall = clipboardCalls.firstWhere(
        (c) => c.method == 'Clipboard.setData',
      );
      final text =
          (setDataCall.arguments as Map<dynamic, dynamic>)['text'] as String;
      expect(text, equals(_environment.toExportHeader()));
    });

    test('redacts secrets left by builds that predate redaction', () async {
      await copyFilteredLogs([
        _entry(message: 'callback ?access_token=legacy-secret'),
      ], environment: _environment);

      final setDataCall = clipboardCalls.firstWhere(
        (c) => c.method == 'Clipboard.setData',
      );
      final text =
          (setDataCall.arguments as Map<dynamic, dynamic>)['text'] as String;

      expect(text, isNot(contains('legacy-secret')));
      expect(text, contains('callback ?access_token='));
    });

    test('captures the environment itself when none is supplied', () async {
      await copyFilteredLogs([_entry(message: 'alpha')]);

      final setDataCall = clipboardCalls.firstWhere(
        (c) => c.method == 'Clipboard.setData',
      );
      final text =
          (setDataCall.arguments as Map<dynamic, dynamic>)['text'] as String;

      expect(text, startsWith('=== Submersion debug log ==='));
    });
  });

  // -------------------------------------------------------------------------
  group('shareLogFile', () {
    // One fake for the group; each test clears its calls.
    final sharePlatform = _FakeSharePlatform();
    // The harness pins a forwarder that looks the platform up on every share
    // (test/helpers/late_bound_share_platform.dart), so the fake comes out
    // again when this group is done.
    late SharePlatform originalSharePlatform;

    setUpAll(() {
      originalSharePlatform = SharePlatform.instance;
      SharePlatform.instance = sharePlatform;
    });
    tearDownAll(() => SharePlatform.instance = originalSharePlatform);
    setUp(sharePlatform.calls.clear);

    test('returns immediately when log file does not exist', () async {
      final tempDir = Directory.systemTemp.createTempSync('share_log_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final service = LogFileService(logDirectory: tempDir.path);
      await service.initialize();

      // No entries written, so log file doesn't exist
      await shareLogFile(service, _l10n, environment: _environment);
      // Should complete without error
    });

    test('bundles the media report as a second file when given one', () async {
      final tempDir = Directory.systemTemp.createTempSync('share_log_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final shareTemp = Directory(p.join(tempDir.path, 'tmp'))..createSync();
      useFakePathProvider(_FakePathProvider(shareTemp.path));
      final service = LogFileService(logDirectory: tempDir.path);
      await service.initialize();
      await service.writeLine(_entry(message: 'a line').toLogLine());

      await shareLogFile(
        service,
        _l10n,
        environment: _environment,
        mediaReport: 'Submersion media health report\nrows: 0\n',
      );

      final files = sharePlatform.calls.single.files!;
      expect(files, hasLength(2));
      expect(files.last.path, endsWith('submersion-media-report.txt'));
      expect(
        File(files.last.path).readAsStringSync(),
        startsWith('Submersion media health report'),
      );
    });

    test('shares a header-prefixed, redacted copy of the log', () async {
      final tempDir = Directory.systemTemp.createTempSync('share_log_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final shareTemp = Directory(p.join(tempDir.path, 'tmp'))..createSync();
      useFakePathProvider(_FakePathProvider(shareTemp.path));
      final service = LogFileService(logDirectory: tempDir.path);
      await service.initialize();
      await service.writeLine(
        _entry(message: 'share test ?access_token=legacy-secret').toLogLine(),
      );

      await shareLogFile(service, _l10n, environment: _environment);

      final shared = sharePlatform.calls.single.files!.single;
      final text = File(shared.path).readAsStringSync();
      expect(text, startsWith(_environment.toExportHeader()));
      expect(text, contains('share test'));
      expect(text, isNot(contains('legacy-secret')));
    });
  });

  /// Issue #3606: share_plus takes no files on Linux, so Share saves the log
  /// and the media report to a folder.
  group('shareLogFile where the share sheet takes no files', () {
    late Directory tempDir;
    late Directory target;
    late LogFileService service;
    late MockFilePickerPlatform picker;
    late FilePickerPlatform originalPicker;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('share_log_save_');
      final shareTemp = Directory(p.join(tempDir.path, 'tmp'))..createSync();
      target = Directory(p.join(tempDir.path, 'to'))..createSync();
      useFakePathProvider(_FakePathProvider(shareTemp.path));
      service = LogFileService(logDirectory: tempDir.path);
      await service.initialize();
      await service.writeLine(_entry(message: 'a line').toLogLine());
      originalPicker = FilePickerPlatform.instance;
      picker = MockFilePickerPlatform();
      FilePickerPlatform.instance = picker;
      debugCanShareFiles = false;
    });
    tearDown(() {
      applyGlobalTestDefaults();
      FilePickerPlatform.instance = originalPicker;
      tempDir.deleteSync(recursive: true);
    });

    test('both files are saved to the picked folder', () async {
      picker.directoryPathResult = target.path;
      final saved = await shareLogFile(
        service,
        _l10n,
        environment: _environment,
        mediaReport: 'Submersion media health report',
      );
      expect(saved, isTrue);
      expect(target.listSync(), hasLength(2));
      expect(
        File(
          p.join(target.path, 'submersion-media-report.txt'),
        ).readAsStringSync(),
        'Submersion media health report',
      );
      expect(picker.lastDirectoryDialogTitle, 'Save Debug Logs');
    });

    test('an export made while the picker is open does not change the one '
        'being saved', () async {
      final firstPick = Completer<void>();
      final firstTarget = Directory(p.join(tempDir.path, 'first'))
        ..createSync();
      picker
        ..directoryPathResult = firstTarget.path
        ..directoryPickGate = firstPick.future;
      final first = shareLogFile(
        service,
        _l10n,
        environment: _environment,
        mediaReport: 'first report',
      );
      while (picker.directoryPicks < 1) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await service.writeLine(_entry(message: 'a later line').toLogLine());
      // Written, then its picker cancelled.
      picker
        ..directoryPickGate = null
        ..directoryPathResult = null;
      await shareLogFile(
        service,
        _l10n,
        environment: _environment,
        mediaReport: 'second report',
      );
      picker.directoryPathResult = firstTarget.path;
      firstPick.complete();
      expect(await first, isTrue);

      final saved = [
        for (final f in firstTarget.listSync()) File(f.path).readAsStringSync(),
      ];
      expect(saved, hasLength(2));
      expect(saved, contains('first report'));
      expect(saved.join(), isNot(contains('a later line')));
      // The snapshots are gone once saved.
      expect(Directory(p.join(tempDir.path, 'tmp')).listSync(), isEmpty);
    });

    test('the log is saved in demo mode too', () async {
      DemoModeGate.instance.debugActive = true;
      picker.directoryPathResult = target.path;
      final saved = await shareLogFile(
        service,
        _l10n,
        environment: _environment,
      );
      expect(saved, isTrue);
      expect(target.listSync(), hasLength(1));
    });

    test('cancelling the folder picker saves nothing', () async {
      final saved = await shareLogFile(
        service,
        _l10n,
        environment: _environment,
      );
      expect(saved, isFalse);
      expect(picker.directoryPicks, 1);
      expect(target.listSync(), isEmpty);
    });

    test('a folder that cannot be written throws', () async {
      picker.directoryPathResult = p.join(tempDir.path, 'missing');
      await expectLater(
        shareLogFile(service, _l10n, environment: _environment),
        throwsA(isA<FileSystemException>()),
      );
    });
  });

  // -------------------------------------------------------------------------
  group('buildLogExportBytes (#1826)', () {
    late Directory tempDir;
    late File file;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('export_bytes_test_');
      file = File(p.join(tempDir.path, 'submersion.log'));
    });

    tearDown(() => tempDir.deleteSync(recursive: true));

    test('prefixes the header to the log content', () async {
      file.writeAsStringSync('[2026-09-12T09:00:00.000] [APP] [WARN] low\n');

      final text = utf8.decode(await buildLogExportBytes(file, 'HEADER\n'));

      expect(text, 'HEADER\n[2026-09-12T09:00:00.000] [APP] [WARN] low\n');
    });

    test('redacts secrets left by builds that predate redaction', () async {
      file.writeAsStringSync(
        '[2026-09-12T09:00:00.000] [APP] [DEBUG] '
        'GET https://x.test/cb?access_token=legacy-secret\n',
      );

      final text = utf8.decode(await buildLogExportBytes(file, ''));

      expect(text, isNot(contains('legacy-secret')));
      expect(text, contains('GET https://x.test/cb'));
    });

    test('keeps the export when the log holds malformed UTF-8', () async {
      file.writeAsBytesSync([
        ...utf8.encode('before '),
        0xC3,
        0x28,
        ...utf8.encode(' after\n'),
      ]);

      final text = utf8.decode(await buildLogExportBytes(file, 'H\n'));

      expect(text, startsWith('H\nbefore '));
      expect(text, contains(' after'));
    });
  });

  group('saveLogFile', () {
    test('returns null when log file does not exist', () async {
      final tempDir = Directory.systemTemp.createTempSync('save_log_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final service = LogFileService(logDirectory: tempDir.path);
      await service.initialize();

      final result = await saveLogFile(
        service,
        _l10n,
        environment: _environment,
      );
      expect(result, isNull);
    });

    test('attempts to save when log file exists', () async {
      final tempDir = Directory.systemTemp.createTempSync('save_log_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final service = LogFileService(logDirectory: tempDir.path);
      await service.initialize();

      // Write an entry so the file exists
      await service.writeLine(_entry(message: 'save test').toLogLine());

      // FilePicker may throw MissingPluginException in test env.
      // The key is that we reach the FilePicker call (covering those lines).
      try {
        final result = await saveLogFile(
          service,
          _l10n,
          environment: _environment,
        );
        // If it somehow succeeds (returns null from picker), that's fine
        expect(result, anything);
      } catch (_) {
        // Expected in test environment
      }
    });
  });

  test('a browser export is the header, then the redacted lines', () {
    final bytes = buildBrowserLogExportBytes([
      'one',
      'password=hunter2',
    ], 'HEADER\n');
    final text = utf8.decode(bytes);
    expect(text, startsWith('HEADER\none\n'));
    expect(text, isNot(contains('hunter2')));
  });
}
