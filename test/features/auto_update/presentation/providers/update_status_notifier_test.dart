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
  Future<UpdateStatus> checkForUpdateInteractively() async {
    interactiveCalls++;
    return const UpToDate();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
