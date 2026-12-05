import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:submersion/core/providers/provider.dart';

/// UIKit's current bar placement, independent of device model and window size.
class SystemBarLayout {
  const SystemBarLayout({
    required this.edge,
    this.top = 0,
    this.bottom = 0,
    this.width = 72,
  });

  /// Physical edge, so language direction does not move the controls.
  final String edge;
  final double top;
  final double bottom;
  final double width;
  bool get isVertical => edge == 'left' || edge == 'right';

  factory SystemBarLayout.fromMap(Map<Object?, Object?> value) =>
      SystemBarLayout(
        edge: value['edge'] as String,
        top: (value['top'] as num).toDouble(),
        bottom: (value['bottom'] as num).toDouble(),
        width: (value['width'] as num).toDouble(),
      );
}

/// A null value leaves other platforms and older iOS versions on their usual
/// responsive layout. A horizontal value explicitly keeps phone navigation
/// horizontal, including the Duo's inner display in portrait.
final systemBarLayoutProvider = StreamProvider<SystemBarLayout?>((ref) async* {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
    yield null;
    return;
  }
  try {
    await for (final event in const EventChannel(
      'app.submersion/system_bar_layout',
    ).receiveBroadcastStream()) {
      yield event == null
          ? null
          : SystemBarLayout.fromMap(event as Map<Object?, Object?>);
    }
  } on MissingPluginException {
    yield null;
  } on PlatformException {
    yield null;
  }
});
