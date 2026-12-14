import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/shared/haptics/app_haptics.dart';

/// Records the haptic feedback the app asks the platform for.
///
/// Returns the growing list of feedback types, e.g.
/// `'HapticFeedbackType.selectionClick'`; a plain `HapticFeedback.vibrate()`
/// is recorded as `'vibrate'`. Other `SystemChannels.platform` calls answer
/// null. The mock handler is cleared at teardown, so call this from inside a
/// test body rather than a bare `setUp`.
List<String> recordHaptics() {
  final haptics = <String>[];
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add((call.arguments as String?) ?? 'vibrate');
        }
        return null;
      });
  addTearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return haptics;
}

/// The feedback type names `recordHaptics` records.
abstract final class Haptic {
  static const selection = 'HapticFeedbackType.selectionClick';
  static const light = 'HapticFeedbackType.lightImpact';
  static const medium = 'HapticFeedbackType.mediumImpact';
  static const heavy = 'HapticFeedbackType.heavyImpact';
  static const vibrate = 'vibrate';
}

/// [child] under a [HapticsScope] that allows feedback, as the app shell puts
/// it above every screen. Without one `AppHaptics.of` stays silent.
Widget withHaptics(Widget child) => HapticsScope(enabled: true, child: child);
