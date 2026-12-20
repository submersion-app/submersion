import 'package:flutter/services.dart';

/// The platform calls `restoreSystemBars` makes, in order: both overlays in
/// manual mode, then edge to edge (#5987).
const restoreSystemBarsCalls = [
  'SystemChrome.setEnabledSystemUIOverlays '
      '[SystemUiOverlay.top, SystemUiOverlay.bottom]',
  'SystemChrome.setEnabledSystemUIMode SystemUiMode.edgeToEdge',
];

/// The system UI mode and overlay calls among [calls], as `method arguments`
/// lines to compare with [restoreSystemBarsCalls].
List<String> systemUiCalls(Iterable<MethodCall> calls) => [
  for (final call in calls)
    if (call.method.startsWith('SystemChrome.setEnabledSystemUI'))
      '${call.method} ${call.arguments}',
];
