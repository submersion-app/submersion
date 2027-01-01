import 'dart:async';

import 'package:flutter/widgets.dart';

/// Holds the exaggeration a lake view is built with until the setting rests:
/// each new value meshes the whole view again. A drag of the slider writes it
/// once, on release, but steps from the keyboard and synced changes can
/// follow each other closely.
mixin SettledExaggeration<T extends StatefulWidget> on State<T> {
  static const Duration settle = Duration(milliseconds: 400);

  double? _exaggeration;
  Timer? _timer;

  /// Runs inside the [setState] that adopts a new value.
  void onExaggerationSettled();

  double settledExaggeration(double wanted) {
    final current = _exaggeration;
    if (current == null) return _exaggeration = wanted;
    // Any new value restarts the wait; one back at the current value drops
    // the pending change.
    _timer?.cancel();
    _timer = null;
    if (current != wanted) {
      _timer = Timer(settle, () {
        if (!mounted) return;
        setState(() {
          _exaggeration = wanted;
          onExaggerationSettled();
        });
      });
    }
    return current;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
