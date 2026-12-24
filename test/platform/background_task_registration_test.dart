import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/services/background_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:workmanager/workmanager.dart';
import 'package:xml/xml.dart';

import 'plist_test_helpers.dart';

/// Guards the names background tasks are scheduled under (issue #6088).
///
/// iOS runs a task only when three places name it alike: the Dart
/// registration, `BGTaskSchedulerPermittedIdentifiers` in Info.plist, and the
/// launch handler in AppDelegate.swift. A name missing from the plist is
/// refused without an error reaching Dart; a permitted name with no handler
/// crashes the app when it is submitted. The registrations are captured from
/// the real code, so a name typed anywhere in it is compared.

final _info = p.join('ios', 'Runner', 'Info.plist');
final _appDelegate = p.join('ios', 'Runner', 'AppDelegate.swift');

typedef _Registration = ({
  String kind,
  String uniqueName,
  String taskName,
  Duration? initialDelay,
});

class _RecordingWorkmanager extends WorkmanagerPlatform {
  final registrations = <_Registration>[];
  bool failing = false;

  @override
  Future<void> registerPeriodicTask(
    String uniqueName,
    String taskName, {
    Duration? frequency,
    Duration? flexInterval,
    Map<String, dynamic>? inputData,
    Duration? initialDelay,
    Constraints? constraints,
    ExistingPeriodicWorkPolicy? existingWorkPolicy,
    BackoffPolicy? backoffPolicy,
    Duration? backoffPolicyDelay,
    String? tag,
    ForegroundServiceConfig? foregroundServiceConfig,
  }) async => _record('periodic', uniqueName, taskName, initialDelay);

  @override
  Future<void> registerProcessingTask(
    String uniqueName,
    String taskName, {
    Duration? initialDelay,
    Map<String, dynamic>? inputData,
    Constraints? constraints,
  }) async => _record('processing', uniqueName, taskName, initialDelay);

  void _record(
    String kind,
    String uniqueName,
    String taskName,
    Duration? initialDelay,
  ) {
    if (failing) throw StateError('refused');
    registrations.add((
      kind: kind,
      uniqueName: uniqueName,
      taskName: taskName,
      initialDelay: initialDelay,
    ));
  }
}

Set<String> _permittedIdentifiers() => plistValue(
  _info,
  'BGTaskSchedulerPermittedIdentifiers',
)!.findElements('string').map((e) => e.innerText.trim()).toSet();

Set<String> _launchHandlerIdentifiers() => RegExp(
  r'WorkmanagerPlugin\.register(?:PeriodicTask|BGProcessingTask)\(\s*'
  r'withIdentifier:\s*"([^"]+)"',
).allMatches(File(_appDelegate).readAsStringSync()).map((m) => m[1]!).toSet();

void main() {
  late _RecordingWorkmanager workmanager;

  setUp(() {
    // The first use of the singleton installs the host platform's own
    // implementation, so it has to come before the swap.
    Workmanager();
    final original = WorkmanagerPlatform.instance;
    addTearDown(() => WorkmanagerPlatform.instance = original);
    workmanager = _RecordingWorkmanager();
    WorkmanagerPlatform.instance = workmanager;
  });

  Set<String> uniqueNames() =>
      workmanager.registrations.map((r) => r.uniqueName).toSet();

  group('iOS', () {
    setUp(() => registerBackgroundTasks(isIOS: true));

    test('every task name is permitted by Info.plist, and nothing else is', () {
      expect(uniqueNames(), isNotEmpty);
      expect(_permittedIdentifiers(), uniqueNames());
    });

    test('every task name has a launch handler in AppDelegate.swift', () {
      expect(_launchHandlerIdentifiers(), uniqueNames());
    });

    test('a task is scheduled under the name the dispatcher looks for', () {
      // The plugin hands Dart the unique name as the task name on iOS.
      for (final task in workmanager.registrations) {
        expect(task.uniqueName, task.taskName);
      }
      expect(uniqueNames(), {kNotificationRefreshTask, kBackupTask});
    });

    test('at most one task is a refresh, all that iOS keeps pending', () {
      expect(
        workmanager.registrations.where((r) => r.kind == 'periodic'),
        hasLength(1),
      );
    });

    test('a launch asks for the backup check without a delay', () {
      // A delay here would push the check back on every launch, and an app
      // opened daily would never reach it.
      final backup = workmanager.registrations.singleWhere(
        (r) => r.uniqueName == kBackupTask,
      );
      expect(backup.initialDelay ?? Duration.zero, Duration.zero);
    });
  });

  test(
    'Android keeps the unique names its stored work is filed under',
    () async {
      // WorkManager persists periodic work by unique name: a new name would
      // leave the old task running beside the new one.
      await registerBackgroundTasks(isIOS: false);

      expect(
        workmanager.registrations.map(
          (r) => (r.kind, r.uniqueName, r.taskName),
        ),
        [
          ('periodic', 'notification-refresh', kNotificationRefreshTask),
          ('periodic', 'backup-task', kBackupTask),
        ],
      );
    },
  );

  test('a launch registers the tasks once the dispatcher is known', () {
    // The rest of initializeBackgroundService runs only on a phone, so the
    // call is read from the source: without it nothing here is scheduled.
    final source = File(
      p.join('lib', 'core', 'services', 'background_service.dart'),
    ).readAsStringSync();
    final start = source.indexOf('Future<void> initializeBackgroundService()');
    expect(start, isNonNegative);
    final body = source.substring(start, source.indexOf('\n}\n', start));
    final initialize = body.indexOf('initialize(callbackDispatcher)');
    expect(initialize, isNonNegative);
    expect(
      body.indexOf('registerBackgroundTasks(isIOS: HostPlatform.isIOS)'),
      greaterThan(initialize),
    );
  });

  group('scheduleNextBackupCheck', () {
    const log = LoggerService('test');

    test('asks iOS for another run, later than this one', () async {
      await scheduleNextBackupCheck(kBackupTask, isIOS: true, log: log);

      final next = workmanager.registrations.single;
      expect(next.kind, 'processing');
      expect(next.uniqueName, kBackupTask);
      expect(next.initialDelay, greaterThan(Duration.zero));
    });

    test('leaves the tasks the system repeats alone', () async {
      await scheduleNextBackupCheck(kBackupTask, isIOS: false, log: log);
      await scheduleNextBackupCheck(
        kNotificationRefreshTask,
        isIOS: true,
        log: log,
      );

      expect(workmanager.registrations, isEmpty);
    });

    test('a refusal does not cost the diver the backup', () async {
      workmanager.failing = true;

      await expectLater(
        scheduleNextBackupCheck(kBackupTask, isIOS: true, log: log),
        completes,
      );
    });

    test('runs before any check that can end the task early', () {
      final source = File(
        p.join('lib', 'core', 'services', 'background_service.dart'),
      ).readAsStringSync();
      final dispatcher = source.substring(
        source.indexOf('void callbackDispatcher()'),
      );
      final call = dispatcher.indexOf('scheduleNextBackupCheck(');
      expect(call, isNonNegative);
      expect(
        call,
        lessThan(dispatcher.indexOf('backgroundWorkBlockedByDemoMode(')),
      );
    });
  });
}
