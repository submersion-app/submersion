@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/database/background_database_connection.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_location_service.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/log_file_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/problem_report/data/debug_log/log_sealer.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';
import 'package:submersion/features/settings/presentation/providers/debug_log_providers.dart';
import 'package:submersion/features/settings/presentation/providers/debug_mode_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../features/problem_report/support/open_sealed_log.dart';
import '../web_test_assets.dart';

/// The providers behind a report's debug log import libraries that reach
/// dart:io. That compiles for the web and throws only where it is called, so
/// this takes a log all the way in a browser: read from the page's memory,
/// masked with the names of a library the browser stores, and sealed.
void main() {
  final previousAssetBase = BackgroundDatabaseConnection.assetBase;
  setUpAll(() => BackgroundDatabaseConnection.assetBase = kWebTestAssetBase);
  tearDownAll(() => BackgroundDatabaseConnection.assetBase = previousAssetBase);

  late ProviderContainer container;
  late LogFileService log;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await DatabaseService.instance.initialize(
      locationService: DatabaseLocationService(prefs),
    );
    log = LogFileService(logDirectory: '');
    await log.initialize();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        logFileServiceProvider.overrideWithValue(log),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    LoggerService.setFileService(null);
    LoggerService.setMinimumFileLevel(LogLevel.debug);
    await DatabaseService.instance.close();
    DatabaseService.instance.resetForTesting();
    for (final name
        in await BackgroundDatabaseConnection.storedDatabaseNames()) {
      await BackgroundDatabaseConnection.deleteStoredDatabases(
        '/opfs/Submersion/$name.db',
      );
    }
  });

  test('a browser masks and seals the log of a report', () async {
    await DatabaseService.instance.database.customStatement(
      'INSERT INTO buddies (id, name, created_at, updated_at) '
      "VALUES ('b1', 'Zebulon Quartermain', 0, 0)",
    );
    await log.writeLine(
      LogEntry(
        timestamp: DateTime(2026, 12, 30, 10),
        category: LogCategory.app,
        level: LogLevel.warning,
        message: 'Saved Zebulon Quartermain',
      ).toLogLine(),
    );

    final snapshot = await container.read(debugLogSnapshotProvider.future);

    expect(snapshot.text, contains('Saved'));
    expect(snapshot.text, isNot(contains('Zebulon')));
    expect(snapshot.text, isNot(contains('Quartermain')));

    final key = await newTestLogKey();
    final sealed = await sealLog(
      text: snapshot.text,
      reportId: 'report-1',
      publicKeys: [key.public],
    );
    expect(
      await openSealedLog(sealed, reportId: 'report-1', key: key),
      snapshot.text,
    );
  });

  test('a browser turns debug mode on from the report form', () async {
    expect(container.read(debugModeNotifierProvider), isFalse);

    await container.read(debugModeNotifierProvider.notifier).enable();

    expect(container.read(debugModeNotifierProvider), isTrue);
  });
}
