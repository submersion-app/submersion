import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Browser variant: a message to itself. A hidden tab gets its chained timers
/// about once a second, and later once a minute, so work sliced by timers all
/// but stops when the diver switches tabs. Messages are not held back so.
Future<void> eventLoopTurn() {
  final turn = Completer<void>();
  final channel = web.MessageChannel();
  channel.port1.onmessage = ((web.Event _) {
    channel.port1.close();
    turn.complete();
  }).toJS;
  channel.port2.postMessage(null);
  return turn.future;
}
