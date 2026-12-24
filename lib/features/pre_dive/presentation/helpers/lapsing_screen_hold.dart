import 'dart:async';

import 'package:submersion/core/services/screen_awake.dart';

/// Keeps the screen on while the diver keeps acting, and lets go once they
/// stop: a phone left on the bench mid-checklist must still go to sleep
/// (issue #6075). The owner must call [release] when it goes away.
class LapsingScreenHold {
  ScreenAwakeHold? _hold;
  Timer? _lapse;

  /// Holds the screen from now until [bound] passes without another call.
  void touch(Duration bound) {
    _hold ??= ScreenAwake.acquire();
    _lapse?.cancel();
    _lapse = Timer(bound, release);
  }

  void release() {
    _lapse?.cancel();
    _lapse = null;
    _hold?.release();
    _hold = null;
  }
}
