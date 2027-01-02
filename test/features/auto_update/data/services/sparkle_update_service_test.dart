import 'dart:async';

import 'package:auto_updater/auto_updater.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/auto_update/data/services/sparkle_status_listener.dart';
import 'package:submersion/features/auto_update/data/services/sparkle_update_service.dart';
import 'package:submersion/features/auto_update/data/services/sparkle_updater_controls.dart';
import 'package:submersion/features/auto_update/data/services/update_service.dart';
import 'package:submersion/features/auto_update/domain/entities/update_status.dart';

/// Stands in for the auto_updater plugin, which tests cannot reach.
class _FakeEventSource implements UpdaterEventSource {
  final listeners = <UpdaterListener>[];

  @override
  void addListener(UpdaterListener listener) => listeners.add(listener);

  @override
  void removeListener(UpdaterListener listener) => listeners.remove(listener);
}

/// Stands in for the plugin's calls, which tests cannot reach.
class _FakeControls implements SparkleUpdaterControls {
  final configured = <String>[];
  int backgroundChecks = 0;
  int userChecks = 0;

  /// What the plugin answers a user check: false when it holds it.
  bool checkedNow = true;
  Object? failure;
  Object? backgroundFailure;

  @override
  Future<void> configure(String feedUrl) async {
    if (failure != null) throw failure!;
    configured.add(feedUrl);
  }

  @override
  Future<void> checkInBackground() async {
    if (backgroundFailure != null) throw backgroundFailure!;
    backgroundChecks++;
  }

  @override
  Future<bool> checkForUser() async {
    userChecks++;
    return checkedNow;
  }
}

void main() {
  late _FakeEventSource events;
  late _FakeControls controls;
  late SparkleUpdateService service;
  late List<LogEntry> logs;
  late StreamSubscription<LogEntry> logSubscription;

  setUp(() {
    logs = [];
    logSubscription = LoggerService.logStream.listen(logs.add);
    events = _FakeEventSource();
    controls = _FakeControls();
    service = SparkleUpdateService(
      feedUrl: 'https://example.invalid/appcast.xml',
      events: events,
      controls: controls,
      supported: true,
    );
  });

  tearDown(() async {
    await logSubscription.cancel();
    service.dispose();
  });

  group('a user check', () {
    test('starts the updater window once configured', () async {
      final check = await service.checkForUpdateInteractively();

      expect(controls.configured, ['https://example.invalid/appcast.xml']);
      expect(controls.userChecks, 1);
      expect(check, const UserUpdateCheck(UpToDate()));
    });

    /// Sparkle shows nothing while its silent download runs, so the app has
    /// to say the update is still downloading (#5472).
    test('says when the updater holds it behind a download', () async {
      controls.checkedNow = false;

      final check = await service.checkForUpdateInteractively();

      expect(
        check,
        const UserUpdateCheck(UpToDate(), heldForBackgroundSession: true),
      );
    });

    test('configures the updater only once', () async {
      await service.checkForUpdateInteractively();
      await service.checkForUpdate();

      expect(controls.configured, hasLength(1));
      expect(controls.backgroundChecks, 1);
    });

    test('reports a failure to start as an error', () async {
      controls.failure = Exception('no plugin');

      final check = await service.checkForUpdateInteractively();

      expect(check.status, isA<UpdateError>());
      expect(check.heldForBackgroundSession, isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(
        logs,
        contains(
          isA<LogEntry>().having(
            (entry) => entry.message,
            'message',
            contains(
              'Interactive update check failed while using Sparkle/WinSparkle',
            ),
          ),
        ),
      );
      expect(
        logs
            .singleWhere(
              (entry) =>
                  entry.message.startsWith('Interactive update check failed'),
            )
            .message,
        contains('stack:'),
      );
    });

    test('does nothing where there is no Sparkle', () async {
      final elsewhere = SparkleUpdateService(
        feedUrl: 'https://example.invalid/appcast.xml',
        events: events,
        controls: controls,
        supported: false,
      );

      final check = await elsewhere.checkForUpdateInteractively();

      expect(check, const UserUpdateCheck(UpToDate()));
      expect(controls.userChecks, 0);
    });
  });

  test('registers with the plugin only once someone listens', () async {
    expect(events.listeners, isEmpty);

    final sub = service.statusChanges.listen((_) {});
    expect(events.listeners, hasLength(1));

    await sub.cancel();
    expect(events.listeners, isEmpty);
  });

  test('passes the plugin events on as statuses', () async {
    final statuses = <UpdateStatus>[];
    final sub = service.statusChanges.listen(statuses.add);

    events.listeners.single.onUpdaterUpdateAvailable(
      const AppcastItem(displayVersionString: '1.8.9'),
    );
    events.listeners.single.onUpdaterUpdateNotAvailable(null);
    await pumpEventQueue();

    expect(statuses, [
      const UpdateAvailable(version: '1.8.9'),
      const UpToDate(),
    ]);
    await sub.cancel();
  });

  test('logs a background updater failure with its underlying error', () async {
    controls.backgroundFailure = Exception('background check failed');

    final status = await service.checkForUpdate();

    expect(status, isA<UpdateError>());
    await pumpEventQueue(times: 10);
    expect(
      logs,
      contains(
        isA<LogEntry>().having(
          (entry) => entry.message,
          'message',
          allOf(
            startsWith('Update check failed while using Sparkle/WinSparkle'),
            contains('background check failed'),
          ),
        ),
      ),
    );
  });

  test(
    'logs native updater errors, including missing WinSparkle details',
    () async {
      final sub = service.statusChanges.listen((_) {});
      final listener = events.listeners.single;

      listener.onUpdaterUpdateNotAvailable(UpdaterError('You are up to date'));
      listener.onUpdaterError(UpdaterError('DNS lookup failed'));
      listener.onUpdaterError(null);
      await pumpEventQueue(times: 10);

      expect(
        logs.where(
          (entry) => entry.message.startsWith('Native update check failed'),
        ),
        hasLength(2),
      );
      expect(
        logs.last.message,
        contains('native updater reported an error without details'),
      );
      await sub.cancel();
    },
  );

  test('dispose leaves the plugin with no listener', () {
    service.statusChanges.listen((_) {});

    service.dispose();

    expect(events.listeners, isEmpty);
  });
}
