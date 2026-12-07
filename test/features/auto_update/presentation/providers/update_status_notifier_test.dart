import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/auto_update/data/services/update_service.dart';
import 'package:submersion/features/auto_update/domain/entities/update_status.dart';
import 'package:submersion/features/auto_update/presentation/providers/update_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// A service whose background check stays running until the test ends it.
class _HangingBackgroundService extends UpdateService {
  final background = Completer<UpdateStatus>();
  int backgroundCalls = 0;
  int interactiveCalls = 0;

  @override
  Future<UpdateStatus> checkForUpdate() {
    backgroundCalls++;
    return background.future;
  }

  @override
  Future<UserUpdateCheck> checkForUpdateInteractively() async {
    interactiveCalls++;
    return const UserUpdateCheck(UpToDate());
  }
}

/// A service like Sparkle's: its check calls return at once and the outcome
/// arrives later on [statusChanges].
class _EventReportingService extends UpdateService {
  final statuses = StreamController<UpdateStatus>.broadcast();
  UpdateStatus callResult = const UpToDate();

  /// Whether the updater holds a user check behind a background download.
  bool holdsUserChecks = false;

  @override
  Stream<UpdateStatus> get statusChanges => statuses.stream;

  @override
  Future<UpdateStatus> checkForUpdate() async => callResult;

  @override
  Future<UserUpdateCheck> checkForUpdateInteractively() async =>
      UserUpdateCheck(callResult, heldForBackgroundSession: holdsUserChecks);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('a service that reports its outcome as events', () {
    late SharedPreferences prefs;
    late _EventReportingService service;
    late ProviderContainer container;

    setUp(() async {
      SharedPreferences.setMockInitialValues({'auto_update_enabled': false});
      prefs = await SharedPreferences.getInstance();
      service = _EventReportingService();
      container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          updateServiceProvider.overrideWith((ref) async => service),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(service.statuses.close);
      container.read(updateStatusProvider);
      await pumpEventQueue();
    });

    UpdateStatus status() => container.read(updateStatusProvider);
    DateTime? lastCheck() =>
        container.read(updatePreferencesProvider).lastCheckTime;

    test('shows what the platform updater reports', () async {
      service.statuses.add(const UpdateAvailable(version: '1.8.9'));
      await pumpEventQueue();
      expect(status(), const UpdateAvailable(version: '1.8.9'));

      service.statuses.add(const ReadyToInstall(version: '1.8.9'));
      await pumpEventQueue();
      expect(status(), const ReadyToInstall(version: '1.8.9'));
    });

    test('stamps the check time only when a check finishes', () async {
      service.statuses.add(const ReadyToInstall(version: '1.8.9'));
      service.statuses.add(const UpdateError(message: 'offline'));
      await pumpEventQueue();
      expect(lastCheck(), isNull);

      service.statuses.add(const UpToDate());
      await pumpEventQueue();
      expect(lastCheck(), isNotNull);
    });

    test('a found update stamps the check time too', () async {
      service.statuses.add(const UpdateAvailable(version: '1.8.9'));
      await pumpEventQueue();

      expect(lastCheck(), isNotNull);
    });

    /// Sparkle's check call returns before the check is done, and may be held
    /// behind a background session (#5346), so its "up to date" says nothing.
    test('a check call does not overwrite the reported status', () async {
      service.statuses.add(const UpdateAvailable(version: '1.8.9'));
      await pumpEventQueue();

      await container
          .read(updateStatusProvider.notifier)
          .checkForUpdateInteractively();

      expect(status(), const UpdateAvailable(version: '1.8.9'));
    });

    /// Sparkle shows nothing while its silent download runs, so the caller
    /// says the update is still downloading (#5472).
    test('a held user check says so and keeps the status', () async {
      service.statuses.add(const UpdateAvailable(version: '1.8.9'));
      await pumpEventQueue();
      service.holdsUserChecks = true;

      final held = await container
          .read(updateStatusProvider.notifier)
          .checkForUpdateInteractively();

      expect(held, isTrue);
      expect(status(), const UpdateAvailable(version: '1.8.9'));
    });

    test('a user check the updater starts is not held', () async {
      final held = await container
          .read(updateStatusProvider.notifier)
          .checkForUpdateInteractively();

      expect(held, isFalse);
    });

    test('a user check that fails to start shows its error', () async {
      service.callResult = const UpdateError(message: 'no feed');

      final held = await container
          .read(updateStatusProvider.notifier)
          .checkForUpdateInteractively();

      expect(held, isFalse);
      expect(status(), const UpdateError(message: 'no feed'));
    });

    test('a check call does not stamp the check time itself', () async {
      await container.read(updateStatusProvider.notifier).checkForUpdate();

      expect(lastCheck(), isNull);
    });

    test('a check call that fails to start still shows its error', () async {
      service.callResult = const UpdateError(message: 'no feed');

      await container.read(updateStatusProvider.notifier).checkForUpdate();

      expect(status(), const UpdateError(message: 'no feed'));
    });
  });

  /// A user check runs fire-and-forget from a click, so a service that
  /// cannot be built must show as an error, not escape as an uncaught one.
  test('a service that cannot be built shows as an error', () async {
    SharedPreferences.setMockInitialValues({'auto_update_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        updateServiceProvider.overrideWith(
          (ref) async => throw Exception('no package info'),
        ),
      ],
      // Riverpod retries a failed provider by default, and its future waits
      // for the retries to give up.
      retry: (_, _) => null,
    );
    addTearDown(container.dispose);
    final notifier = container.read(updateStatusProvider.notifier);

    final held = await notifier.checkForUpdateInteractively();
    expect(held, isFalse);
    expect(container.read(updateStatusProvider), isA<UpdateError>());

    container.read(updateStatusProvider.notifier).state = const UpToDate();
    await notifier.checkForUpdate();
    expect(container.read(updateStatusProvider), isA<UpdateError>());
  });

  /// Check for Updates while a background check runs (issue #5346). The
  /// platform updater decides when its window can show (the macOS plugin
  /// holds the request until Sparkle's session ends), so the notifier hands
  /// the click over at once rather than guessing a wait of its own.
  test(
    'a user check reaches the platform at once during a background check',
    () async {
      SharedPreferences.setMockInitialValues({'auto_update_enabled': false});
      final prefs = await SharedPreferences.getInstance();
      final service = _HangingBackgroundService();

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          updateServiceProvider.overrideWith((ref) async => service),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(updateStatusProvider.notifier);

      final background = notifier.checkForUpdate();
      await pumpEventQueue();
      expect(service.backgroundCalls, 1);

      // Zero-delay turns only: a timed wait before the hand-over fails here.
      final interactive = notifier.checkForUpdateInteractively();
      await pumpEventQueue();
      expect(service.interactiveCalls, 1);

      await interactive;
      service.background.complete(const UpToDate());
      await background;
    },
  );
}
