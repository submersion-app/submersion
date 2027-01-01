import 'dart:async';

import 'package:submersion_vision/submersion_vision.dart';

/// Memory the system still lets this app use before it ends it, read once
/// per [interval] while [start]ed: on an iPhone or iPad,
/// `os_proc_available_memory` through the app's own memory reading. The
/// lake map's tile budget has no other memory brake there (issue #5327).
///
/// [bytes] is the last reading, null before the first one, after a failed
/// one and where the platform reports none (Android, desktops, an iPhone
/// app running on a Mac).
class AvailableMemory {
  AvailableMemory({
    Future<int?> Function()? read,
    this.interval = const Duration(seconds: 1),
  }) : _read = read ?? _readPlatform;

  final Future<int?> Function() _read;
  final Duration interval;

  int? bytes;
  Timer? _timer;
  bool _reading = false;

  /// Starts reading now and once per [interval]; a second call does nothing.
  void start() {
    if (_timer != null) return;
    _timer = Timer.periodic(interval, (_) => _poll());
    _poll();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _poll() async {
    // A reading still on its way is not asked for twice.
    if (_reading) return;
    _reading = true;
    try {
      bytes = await _read();
    } on Object {
      bytes = null;
    } finally {
      _reading = false;
    }
  }

  static Future<int?> _readPlatform() async {
    // Taken at once, not behind the vision work the plugin queues: a video
    // scan would hold a queued reading for minutes, the budget acting on
    // the last one meanwhile.
    final reading = await SubmersionVision.memoryNow();
    final available = reading?['available'];
    return available is int ? available : null;
  }
}
