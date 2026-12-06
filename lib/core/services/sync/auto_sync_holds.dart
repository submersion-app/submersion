import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The app's holds on auto sync, for the session.
final autoSyncHoldsProvider = Provider<AutoSyncHolds>((ref) {
  final holds = AutoSyncHolds();
  ref.onDispose(holds.dispose);
  return holds;
});

/// Holds on auto sync, taken by work that writes many rows in a row
/// (issue #5406).
///
/// Auto sync runs a sync a few seconds after every local change. Work that
/// changes something every second or two, such as finding species across
/// the logbook, would keep the device syncing for its whole length, next to
/// the work itself. While any hold is taken, [HeldAutoSync] defers those
/// syncs instead. A manual sync is never held.
class AutoSyncHolds extends ChangeNotifier {
  final _taken = <AutoSyncHold>{};
  var _disposed = false;

  /// Whether any hold is taken.
  bool get isHeld => _taken.isNotEmpty;

  /// Takes a hold, kept until [AutoSyncHold.release].
  AutoSyncHold hold() {
    final hold = AutoSyncHold._(this);
    _taken.add(hold);
    if (_taken.length == 1 && !_disposed) notifyListeners();
    return hold;
  }

  void _release(AutoSyncHold hold) {
    // Released by work that ends after the holds went with their container:
    // nobody is listening any more.
    if (_taken.remove(hold) && _taken.isEmpty && !_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// One hold on auto sync. Releasing it more than once does nothing.
class AutoSyncHold {
  AutoSyncHold._(this._holds);

  final AutoSyncHolds _holds;

  void release() => _holds._release(this);
}

/// One hold taken while some work is on: [set] it on every change of that
/// work's state, and [dispose] it with the work.
class AutoSyncHoldSwitch {
  AutoSyncHoldSwitch(this._holds);

  final AutoSyncHolds _holds;
  AutoSyncHold? _hold;

  void set(bool on) {
    if (on) {
      _hold ??= _holds.hold();
    } else {
      _hold?.release();
      _hold = null;
    }
  }

  void dispose() => set(false);
}

/// Auto sync's side of [AutoSyncHolds]: while held, a change is deferred,
/// and at most one sync runs per [interval] so other devices still see
/// progress on a long run. Once the last hold is released, a change deferred
/// since the last held sync goes to the normal auto sync ([resume]).
class HeldAutoSync {
  HeldAutoSync({
    required AutoSyncHolds holds,
    required void Function() runHeld,
    required void Function() resume,
    void Function()? onHeld,
    this.interval = defaultInterval,
  }) : _holds = holds,
       _runHeld = runHeld,
       _resume = resume,
       _onHeld = onHeld {
    _holds.addListener(_onHoldsChanged);
  }

  /// How often a held auto sync runs at most.
  static const defaultInterval = Duration(minutes: 10);

  final AutoSyncHolds _holds;
  final void Function() _runHeld;
  final void Function() _resume;

  /// Told when the first hold is taken: a sync auto sync had already
  /// scheduled is to be deferred too, not left to run into the work.
  final void Function()? _onHeld;
  final Duration interval;

  Timer? _timer;
  var _deferred = false;
  var _disposed = false;

  /// Whether the change just made is deferred: true while held, when the
  /// caller must not schedule its own sync.
  bool defer() {
    if (_disposed || !_holds.isHeld) return false;
    _deferred = true;
    _timer ??= Timer(interval, _onInterval);
    return true;
  }

  void _onInterval() {
    _timer = null;
    if (!_deferred) return;
    _deferred = false;
    _runHeld();
  }

  void _onHoldsChanged() {
    if (_holds.isHeld) {
      _onHeld?.call();
      return;
    }
    _timer?.cancel();
    _timer = null;
    if (!_deferred) return;
    _deferred = false;
    _resume();
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    _holds.removeListener(_onHoldsChanged);
  }
}
