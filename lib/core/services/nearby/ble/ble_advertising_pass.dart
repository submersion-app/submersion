/// Brings the radio in line with whether this device should be advertising,
/// where that changes with every link that opens or closes (issue #3732).
///
/// One pass runs at a time and looks again after every step, so a link that
/// opens while advertising is still starting withdraws it.
class BleAdvertisingPass {
  BleAdvertisingPass({
    required bool Function() isDue,
    required Future<void> Function() advertise,
    required Future<void> Function() withdraw,
  }) : _isDue = isDue,
       _advertise = advertise,
       _withdraw = withdraw;

  final bool Function() _isDue;
  final Future<void> Function() _advertise;
  final Future<void> Function() _withdraw;

  /// Advertising was last asked for rather than withdrawn.
  bool _asked = false;
  bool _again = false;
  bool _stopped = false;
  Future<void>? _running;

  /// Advertises when it is due, also when it was already asked for: the
  /// system may have dropped it since. Withdraws it otherwise. Fails if the
  /// last start did.
  Future<void> run() {
    _again = true;
    return _running ??= _run();
  }

  /// Starts nothing from now on. What is on the air is still withdrawn when
  /// [run] finds it no longer due: a link being shut down may say so late.
  void stop() => _stopped = true;

  Future<void> _run() async {
    // Never done before the assignment in [run] has kept it.
    await null;
    (Object, StackTrace)? failure;
    while (_again) {
      _again = false;
      failure = null;
      try {
        if (_isDue()) {
          if (_stopped) continue;
          _asked = true;
          await _advertise();
        } else if (_asked) {
          _asked = false;
          await _withdraw();
        }
      } on Object catch (e, stack) {
        failure = (e, stack);
      }
    }
    _running = null;
    if (failure case (final e, final stack)) {
      Error.throwWithStackTrace(e, stack);
    }
  }
}
