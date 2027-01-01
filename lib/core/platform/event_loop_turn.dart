/// Letting the event loop run between slices of long work on the UI thread.
///
/// `eventLoopTurn` completes once events and timers have had a turn, which a
/// microtask does not give them. In a browser it does not wait on a timer
/// (`event_loop_turn_web.dart`).
library;

export 'package:submersion/core/platform/event_loop_turn_io.dart'
    if (dart.library.js_interop) 'package:submersion/core/platform/event_loop_turn_web.dart';
