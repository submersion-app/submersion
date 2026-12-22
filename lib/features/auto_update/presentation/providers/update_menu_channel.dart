import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/features/auto_update/presentation/providers/update_providers.dart';
import 'package:submersion/features/auto_update/presentation/user_update_check.dart';

const _channel = MethodChannel('app.submersion/updates');

/// Registers a method channel handler that allows native menu items
/// to trigger an interactive update check.
///
/// [messenger] is the app's root messenger, for the notice that the update
/// is still downloading when Sparkle holds the check (#5472).
void registerUpdateMenuChannel(
  WidgetRef ref, {
  required GlobalKey<ScaffoldMessengerState> messenger,
}) {
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'checkForUpdateInteractively') {
      await runUserUpdateCheck(
        ref.read(updateStatusProvider.notifier),
        messenger: () => messenger.currentState,
      );
    }
  });
}
