import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:submersion/core/providers/provider.dart';

/// UIKit's current bar placement, independent of device model and window size.
class SystemBarLayout {
  const SystemBarLayout({
    required this.edge,
    this.top = 0,
    this.bottom = 0,
    this.width = defaultWidth,
  });

  static const double defaultWidth = 72;

  /// Physical edge, so language direction does not move the controls.
  final String edge;

  /// What the status area and camera take from each end of the column.
  final double top;
  final double bottom;
  final double width;
  bool get isVertical => edge == 'left' || edge == 'right';

  /// The same bar in the app's own coordinates. UIKit measures it in screen
  /// points, which Display Zoom scales everything else away from.
  SystemBarLayout atZoom(double zoom) => SystemBarLayout(
    edge: edge,
    top: top / zoom,
    bottom: bottom / zoom,
    width: width / zoom,
  );

  factory SystemBarLayout.fromMap(Map<Object?, Object?> value) =>
      SystemBarLayout(
        edge: value['edge'] as String,
        top: (value['top'] as num).toDouble(),
        bottom: (value['bottom'] as num).toDouble(),
        width: (value['width'] as num).toDouble(),
      );
}

/// Only a vertical edge overrides the width breakpoint. UIKit also reports
/// a horizontal layout on ordinary iPhones in landscape.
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
  } on PlatformException {
    yield null;
  }
});
