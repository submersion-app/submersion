import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/log_file_service.dart';
import 'package:submersion/core/services/logger_service.dart';

Future<void> flushLogs() => LoggerService.flushPendingWrites();

/// Logs from wherever it runs, and says where that was.
String? _logAndNameIsolate() {
  const LoggerService('Worker')
    ..debug('worker chatter')
    ..warning('worker warning for https://x.test/cb?access_token=leak3');
  return Isolate.current.debugName;
}

Never _failOnWorker() => throw const FormatException('bad input');

void _logSessionMarker() =>
    const LoggerService('Worker').info('worker marker', alwaysPersist: true);

void main() {
  group('LoggerService', () {
    late Directory tempDir;
    late LogFileService fileService;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('logger_service_test_');
      fileService = LogFileService(logDirectory: tempDir.path);
      await fileService.initialize();
      LoggerService.setFileService(fileService);
    });

    tearDown(() async {
      await flushLogs();
      LoggerService.setFileService(null);
      tempDir.deleteSync(recursive: true);
    });

    group('forClass', () {
      test('creates a LoggerService instance', () {
        final logger = LoggerService.forClass(LoggerService);
        expect(logger, isA<LoggerService>());
      });

      test('can pin a default category for every call', () async {
        final seen = <LogEntry>[];
        final sub = LoggerService.logStream.listen(seen.add);
        addTearDown(sub.cancel);

        final logger = LoggerService.forClass(
          Object,
          category: LogCategory.media,
        );
        logger.info('pinned');
        logger.warning('overridden', category: LogCategory.database);
        await Future<void>.delayed(Duration.zero);

        expect(
          seen.map((e) => (e.message, e.category)),
          containsAll([
            ('pinned', LogCategory.media),
            ('overridden', LogCategory.database),
          ]),
        );
      });

      test('created logger does not throw when logging', () {
        final logger = LoggerService.forClass(String);
        expect(() => logger.info('test'), returnsNormally);
      });
    });

    group('log methods — no file service — do not throw', () {
      // We cannot set _fileService to null from outside, so we verify the
      // public methods complete normally even without a usable file backend by
      // testing with a completely fresh LoggerService before setUp wires one up.
      // Because setUp already sets the file service, we instead just confirm
      // that all four public methods complete without error.

      test('debug does not throw', () {
        const logger = LoggerService('TestLogger');
        expect(() => logger.debug('debug message'), returnsNormally);
      });

      test('info does not throw', () {
        const logger = LoggerService('TestLogger');
        expect(() => logger.info('info message'), returnsNormally);
      });

      test('warning does not throw', () {
        const logger = LoggerService('TestLogger');
        expect(() => logger.warning('warning message'), returnsNormally);
      });

      test('error does not throw', () {
        const logger = LoggerService('TestLogger');
        expect(() => logger.error('error message'), returnsNormally);
      });
    });

    group('with file service — writes to log file', () {
      test('debug writes entry with debug level', () async {
        const logger = LoggerService('TestLogger');
        logger.debug('debug message');
        await flushLogs();

        final entries = await fileService.readEntries();
        expect(entries, hasLength(1));
        expect(entries.first.level, LogLevel.debug);
        expect(entries.first.message, 'debug message');
      });

      test('info writes entry with info level', () async {
        const logger = LoggerService('TestLogger');
        logger.info('info message');
        await flushLogs();

        final entries = await fileService.readEntries();
        expect(entries, hasLength(1));
        expect(entries.first.level, LogLevel.info);
        expect(entries.first.message, 'info message');
      });

      test('warning writes entry with warning level', () async {
        const logger = LoggerService('TestLogger');
        logger.warning('warning message');
        await flushLogs();

        final entries = await fileService.readEntries();
        expect(entries, hasLength(1));
        expect(entries.first.level, LogLevel.warning);
        expect(entries.first.message, 'warning message');
      });

      test('error writes entry with error level', () async {
        const logger = LoggerService('TestLogger');
        logger.error('error message');
        await flushLogs();

        final entries = await fileService.readEntries();
        expect(entries, hasLength(1));
        expect(entries.first.level, LogLevel.error);
        expect(entries.first.message, 'error message');
      });
    });

    group('default category is LogCategory.app', () {
      test('debug defaults to app category', () async {
        const logger = LoggerService('TestLogger');
        logger.debug('msg');
        await flushLogs();

        final entries = await fileService.readEntries();
        expect(entries.first.category, LogCategory.app);
      });

      test('info defaults to app category', () async {
        const logger = LoggerService('TestLogger');
        logger.info('msg');
        await flushLogs();

        final entries = await fileService.readEntries();
        expect(entries.first.category, LogCategory.app);
      });

      test('warning defaults to app category', () async {
        const logger = LoggerService('TestLogger');
        logger.warning('msg');
        await flushLogs();

        final entries = await fileService.readEntries();
        expect(entries.first.category, LogCategory.app);
      });

      test('error defaults to app category', () async {
        const logger = LoggerService('TestLogger');
        logger.error('msg');
        await flushLogs();

        final entries = await fileService.readEntries();
        expect(entries.first.category, LogCategory.app);
      });
    });

    group('custom category', () {
      test('debug respects LogCategory.bluetooth', () async {
        const logger = LoggerService('TestLogger');
        logger.debug('ble msg', category: LogCategory.bluetooth);
        await flushLogs();

        final entries = await fileService.readEntries();
        expect(entries.first.category, LogCategory.bluetooth);
      });

      test('info respects LogCategory.database', () async {
        const logger = LoggerService('TestLogger');
        logger.info('db msg', category: LogCategory.database);
        await flushLogs();

        final entries = await fileService.readEntries();
        expect(entries.first.category, LogCategory.database);
      });

      test('warning respects LogCategory.serial', () async {
        const logger = LoggerService('TestLogger');
        logger.warning('serial msg', category: LogCategory.serial);
        await flushLogs();

        final entries = await fileService.readEntries();
        expect(entries.first.category, LogCategory.serial);
      });

      test('error respects LogCategory.libdc', () async {
        const logger = LoggerService('TestLogger');
        logger.error('libdc msg', category: LogCategory.libdc);
        await flushLogs();

        final entries = await fileService.readEntries();
        expect(entries.first.category, LogCategory.libdc);
      });
    });

    group('error message formatting', () {
      test(
        'message contains "| error:" when error param is provided',
        () async {
          const logger = LoggerService('TestLogger');
          final exception = Exception('something went wrong');
          logger.info('operation failed', error: exception);
          await flushLogs();

          final entries = await fileService.readEntries();
          expect(entries.first.message, contains('operation failed'));
          expect(entries.first.message, contains('| error:'));
        },
      );

      test('message includes error.toString() after "| error:"', () async {
        const logger = LoggerService('TestLogger');
        const testError = 'my error string';
        logger.debug('base msg', error: testError);
        await flushLogs();

        final entries = await fileService.readEntries();
        expect(
          entries.first.message,
          equals('base msg | error: my error string'),
        );
      });

      test('message is plain when no error param is provided', () async {
        const logger = LoggerService('TestLogger');
        logger.warning('plain message');
        await flushLogs();

        final entries = await fileService.readEntries();
        expect(entries.first.message, equals('plain message'));
        expect(entries.first.message, isNot(contains('| error:')));
      });

      test('null error param results in plain message', () async {
        const logger = LoggerService('TestLogger');
        // ignore: avoid_passing_async_when_sync_expected
        logger.error('error without cause', error: null);
        await flushLogs();

        final entries = await fileService.readEntries();
        expect(entries.first.message, equals('error without cause'));
        expect(entries.first.message, isNot(contains('| error:')));
      });

      test(
        'stackTrace param is persisted in bounded diagnostic text',
        () async {
          const logger = LoggerService('TestLogger');
          final trace = StackTrace.current;
          logger.info('msg with stack', stackTrace: trace);
          await flushLogs();

          final entries = await fileService.readEntries();
          expect(entries.first.message, startsWith('msg with stack | stack:'));
        },
      );

      test('diagnostic text removes URLs and is bounded', () async {
        const logger = LoggerService('TestLogger');
        logger.error(
          'request failed',
          error:
              'GET https://example.test/path?token=secret '
              '${List.filled(600, 'x').join()}',
        );
        await flushLogs();

        final message = (await fileService.readEntries()).first.message;
        expect(message, isNot(contains('https://example.test')));
        expect(message, isNot(contains('token=secret')));
        expect(message, endsWith('…'));
      });
    });

    group('setFileService', () {
      test('routes writes to the newly set service', () async {
        final secondDir = Directory.systemTemp.createTempSync(
          'logger_service_test_second_',
        );
        try {
          final secondService = LogFileService(logDirectory: secondDir.path);
          await secondService.initialize();

          LoggerService.setFileService(secondService);

          const logger = LoggerService('TestLogger');
          logger.info('routed to second service');
          await flushLogs();

          final firstEntries = await fileService.readEntries();
          final secondEntries = await secondService.readEntries();

          expect(firstEntries, isEmpty);
          expect(secondEntries, hasLength(1));
          expect(secondEntries.first.message, 'routed to second service');
        } finally {
          secondDir.deleteSync(recursive: true);
          // Restore original service for other tests
          LoggerService.setFileService(fileService);
        }
      });

      test('multiple log calls each write an entry', () async {
        // Fire each log call and flush after each one to avoid concurrent
        // file appends racing against each other (writeLine is unawaited).
        const logger = LoggerService('TestLogger');

        logger.debug('first');
        await flushLogs();

        logger.info('second');
        await flushLogs();

        logger.warning('third');
        await flushLogs();

        logger.error('fourth');
        await flushLogs();

        final entries = await fileService.readEntries();
        expect(entries, hasLength(4));
        final levels = entries.map((e) => e.level).toList();
        expect(levels, contains(LogLevel.debug));
        expect(levels, contains(LogLevel.info));
        expect(levels, contains(LogLevel.warning));
        expect(levels, contains(LogLevel.error));
      });
    });
  });

  group('LoggerService file logging level (#1826)', () {
    late Directory tempDir;
    late LogFileService fileService;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('logger_level_test_');
      fileService = LogFileService(logDirectory: tempDir.path);
      await fileService.initialize();
    });

    tearDown(() async {
      await flushLogs();
      LoggerService.setFileService(null);
      LoggerService.setMinimumFileLevel(LogLevel.debug);
      tempDir.deleteSync(recursive: true);
    });

    test('configureFileLogging(verbose: false) persists only warnings '
        'and errors', () async {
      LoggerService.configureFileLogging(fileService, verbose: false);

      const logger = LoggerService('TestLogger');
      logger.debug('debug line');
      logger.info('info line');
      logger.warning('warning line');
      logger.error('error line');
      await flushLogs();

      final entries = await fileService.readEntries();
      expect(entries.map((e) => e.message), ['warning line', 'error line']);
    });

    test('configureFileLogging(verbose: true) persists every level', () async {
      LoggerService.configureFileLogging(fileService, verbose: true);

      const logger = LoggerService('TestLogger');
      logger.debug('debug line');
      logger.info('info line');
      logger.warning('warning line');
      logger.error('error line');
      await flushLogs();

      final entries = await fileService.readEntries();
      expect(entries.map((e) => e.level), [
        LogLevel.debug,
        LogLevel.info,
        LogLevel.warning,
        LogLevel.error,
      ]);
    });

    test('filtered levels still reach live listeners', () async {
      LoggerService.configureFileLogging(fileService, verbose: false);
      final seen = <LogEntry>[];
      final sub = LoggerService.logStream.listen(seen.add);
      addTearDown(sub.cancel);

      const LoggerService('TestLogger').debug('only on the stream');
      await flushLogs();
      await Future<void>.delayed(Duration.zero);

      expect(seen.map((e) => e.message), contains('only on the stream'));
      expect(await fileService.readEntries(), isEmpty);
    });

    test('keeps says whether a line would reach the file now', () async {
      LoggerService.setFileService(null);
      LoggerService.setMinimumFileLevel(LogLevel.debug);
      expect(LoggerService.keeps(LogLevel.error), isFalse);

      LoggerService.configureFileLogging(fileService, verbose: false);
      expect(LoggerService.keeps(LogLevel.info), isFalse);
      expect(LoggerService.keeps(LogLevel.warning), isTrue);
      expect(
        LoggerService.keeps(LogLevel.info, category: LogCategory.media),
        isTrue,
      );
      expect(
        LoggerService.keeps(LogLevel.info, category: LogCategory.backup),
        isTrue,
      );

      LoggerService.configureFileLogging(fileService, verbose: true);
      expect(LoggerService.keeps(LogLevel.debug), isTrue);
    });

    test('info(alwaysPersist: true) is written below the floor', () async {
      LoggerService.configureFileLogging(fileService, verbose: false);

      const logger = LoggerService('TestLogger');
      logger.info('session marker', alwaysPersist: true);
      logger.info('ordinary info');
      await flushLogs();

      final entries = await fileService.readEntries();
      expect(entries.map((e) => e.message), ['session marker']);
    });

    test('secrets in a message or its error are redacted before the '
        'line is written', () async {
      LoggerService.configureFileLogging(fileService, verbose: false);

      const LoggerService('TestLogger').error(
        'Token refresh failed for https://x.test/cb?access_token=leak1',
        error: 'Authorization: Bearer leak2',
      );
      await flushLogs();

      final raw = File(fileService.logFilePath).readAsStringSync();
      expect(raw, contains('Token refresh failed'));
      expect(raw, isNot(contains('leak1')));
      expect(raw, isNot(contains('leak2')));
    });

    test('lines logged before a file is attached are written once '
        'startup buffering is on', () async {
      LoggerService.bufferUntilFileAttached();
      const logger = LoggerService('TestLogger');
      logger.error('startup failure');
      logger.debug('startup chatter');

      LoggerService.configureFileLogging(fileService, verbose: false);
      await flushLogs();

      final entries = await fileService.readEntries();
      expect(entries.map((e) => e.message), ['startup failure']);
    });

    test('without startup buffering, earlier lines are not replayed', () async {
      const LoggerService('TestLogger').error('logged with no file');

      LoggerService.configureFileLogging(fileService, verbose: false);
      await flushLogs();

      expect(await fileService.readEntries(), isEmpty);
    });

    test('the startup buffer keeps only the newest lines', () async {
      LoggerService.bufferUntilFileAttached();
      const logger = LoggerService('TestLogger');
      for (var i = 0; i < LoggerService.startupBufferLimit + 5; i++) {
        logger.error('line $i');
      }

      LoggerService.configureFileLogging(fileService, verbose: false);
      await flushLogs();

      final messages = (await fileService.readEntries()).map((e) => e.message);
      expect(messages, hasLength(LoggerService.startupBufferLimit));
      expect(messages.first, 'line 5');
    });

    group('isolateRunKeepingLogs', () {
      test('runs on another isolate and hands back the value', () async {
        final name = await LoggerService.isolateRunKeepingLogs(
          _logAndNameIsolate,
        );

        expect(name, isNot(Isolate.current.debugName));
      });

      test('writes a worker line here, filtered and redacted', () async {
        LoggerService.configureFileLogging(fileService, verbose: false);

        await LoggerService.isolateRunKeepingLogs(_logAndNameIsolate);
        await flushLogs();

        final raw = File(fileService.logFilePath).readAsStringSync();
        expect(raw, contains('worker warning'));
        expect(raw, isNot(contains('leak3')));
        expect(raw, isNot(contains('worker chatter')));
      });

      test('shows every worker line to live listeners', () async {
        LoggerService.configureFileLogging(fileService, verbose: false);
        final seen = <String>[];
        final sub = LoggerService.logStream.listen((e) => seen.add(e.message));
        addTearDown(sub.cancel);

        await LoggerService.isolateRunKeepingLogs(_logAndNameIsolate);
        await Future<void>.delayed(Duration.zero);

        expect(seen, hasLength(2));
        expect(seen.first, 'worker chatter');
      });

      test('keeps a worker line that must always persist', () async {
        LoggerService.configureFileLogging(fileService, verbose: false);

        await LoggerService.isolateRunKeepingLogs(_logSessionMarker);
        await flushLogs();

        final entries = await fileService.readEntries();
        expect(entries.map((e) => e.message), ['worker marker']);
      });

      test('holds a worker line until startup attaches a file', () async {
        LoggerService.setFileService(null);
        LoggerService.bufferUntilFileAttached();

        await LoggerService.isolateRunKeepingLogs(_logAndNameIsolate);
        LoggerService.configureFileLogging(fileService, verbose: false);
        await flushLogs();

        final entries = await fileService.readEntries();
        expect(entries, hasLength(1));
        expect(entries.single.message, contains('worker warning'));
      });

      test('passes a worker error to the caller', () async {
        await expectLater(
          LoggerService.isolateRunKeepingLogs<void>(_failOnWorker),
          throwsFormatException,
        );
      });
    });

    test('persistedLogStream fires after a line is written, and only for '
        'lines that reach the file', () async {
      LoggerService.configureFileLogging(fileService, verbose: false);
      final persisted = <String>[];
      final onDisk = <bool>[];
      final sub = LoggerService.persistedLogStream.listen((entry) {
        persisted.add(entry.message);
        onDisk.add(
          File(
            fileService.logFilePath,
          ).readAsStringSync().contains(entry.message),
        );
      });
      addTearDown(sub.cancel);

      const logger = LoggerService('TestLogger');
      logger.debug('not persisted');
      logger.error('persisted');
      await flushLogs();
      await Future<void>.delayed(Duration.zero);

      expect(persisted, ['persisted']);
      expect(onDisk, [true]);
    });

    test(
      'infoInOrder holds its place ahead of lines logged after it',
      () async {
        LoggerService.configureFileLogging(fileService, verbose: false);
        final marker = Completer<String>();

        const logger = LoggerService('TestLogger');
        logger.infoInOrder(marker.future, alwaysPersist: true);
        logger.error('logged after the marker');
        marker.complete('session marker');
        await flushLogs();

        final entries = await fileService.readEntries();
        expect(entries.map((e) => e.message), [
          'session marker',
          'logged after the marker',
        ]);
      },
    );

    group('per-category file floor', () {
      test(
        'media info lines reach the file when verbose logging is off',
        () async {
          LoggerService.configureFileLogging(fileService, verbose: false);
          const logger = LoggerService('TestLogger');
          logger.info('resolver breadcrumb', category: LogCategory.media);
          logger.info('app breadcrumb');
          await flushLogs();

          final messages = (await fileService.readEntries())
              .map((e) => e.message)
              .toList();
          expect(messages, contains('resolver breadcrumb'));
          expect(messages, isNot(contains('app breadcrumb')));
        },
      );

      test(
        'media debug lines stay out of the file when verbose is off',
        () async {
          LoggerService.configureFileLogging(fileService, verbose: false);
          const logger = LoggerService('TestLogger');
          logger.debug('media chatter', category: LogCategory.media);
          await flushLogs();

          final messages = (await fileService.readEntries())
              .map((e) => e.message)
              .toList();
          expect(messages, isNot(contains('media chatter')));
        },
      );

      test('a category floor never raises the verbose floor', () async {
        LoggerService.configureFileLogging(fileService, verbose: true);
        const logger = LoggerService('TestLogger');
        logger.debug('media debug', category: LogCategory.media);
        await flushLogs();

        final messages = (await fileService.readEntries())
            .map((e) => e.message)
            .toList();
        expect(messages, contains('media debug'));
      });

      test(
        'backup info lines reach the file when verbose logging is off (#5462)',
        () async {
          LoggerService.configureFileLogging(fileService, verbose: false);
          const logger = LoggerService('TestLogger');
          logger.info('backup finished', category: LogCategory.backup);
          logger.debug('backup chatter', category: LogCategory.backup);
          await flushLogs();

          final messages = (await fileService.readEntries())
              .map((e) => e.message)
              .toList();
          expect(messages, contains('backup finished'));
          expect(messages, isNot(contains('backup chatter')));
        },
      );

      test('infoInOrder honours the media floor too', () async {
        LoggerService.configureFileLogging(fileService, verbose: false);
        const logger = LoggerService('TestLogger');
        logger.infoInOrder(
          Future.value('ordered media line'),
          category: LogCategory.media,
        );
        logger.infoInOrder(Future.value('ordered app line'));
        await flushLogs();

        final messages = (await fileService.readEntries())
            .map((e) => e.message)
            .toList();
        expect(messages, contains('ordered media line'));
        expect(messages, isNot(contains('ordered app line')));
      });
    });

    test('minimumFileLevel reports the configured floor', () {
      LoggerService.configureFileLogging(fileService, verbose: false);
      expect(LoggerService.minimumFileLevel, LogLevel.warning);
      LoggerService.configureFileLogging(fileService, verbose: true);
      expect(LoggerService.minimumFileLevel, LogLevel.debug);
    });
  });

  group('RepositoryException', () {
    test('toString includes message and operation', () {
      final ex = RepositoryException(
        message: 'Record not found',
        operation: 'fetchDive',
      );
      expect(
        ex.toString(),
        'RepositoryException: Record not found (operation: fetchDive)',
      );
    });

    test('toString format with another message and operation', () {
      final ex = RepositoryException(
        message: 'Unique constraint violated',
        operation: 'insertDive',
      );
      expect(
        ex.toString(),
        'RepositoryException: Unique constraint violated (operation: insertDive)',
      );
    });

    test('originalError is accessible', () {
      final original = Exception('underlying cause');
      final ex = RepositoryException(
        message: 'Wrapped error',
        operation: 'op',
        originalError: original,
      );
      expect(ex.originalError, same(original));
    });

    test('stackTrace is accessible', () {
      final trace = StackTrace.current;
      final ex = RepositoryException(
        message: 'Error with trace',
        operation: 'op',
        stackTrace: trace,
      );
      expect(ex.stackTrace, same(trace));
    });

    test('originalError defaults to null', () {
      final ex = RepositoryException(message: 'minimal', operation: 'op');
      expect(ex.originalError, isNull);
    });

    test('stackTrace defaults to null', () {
      final ex = RepositoryException(message: 'minimal', operation: 'op');
      expect(ex.stackTrace, isNull);
    });

    test('implements Exception', () {
      final ex = RepositoryException(message: 'test', operation: 'op');
      expect(ex, isA<Exception>());
    });

    test('message field is accessible', () {
      final ex = RepositoryException(
        message: 'Test message',
        operation: 'testOp',
      );
      expect(ex.message, 'Test message');
      expect(ex.operation, 'testOp');
    });
  });
}
