import 'package:flutter/foundation.dart';

/// Whether something the diver is using now needs the device more than a
/// scan carried on in the background does (issue #5334): a video playing in
/// the viewer, the Identify camera naming live, an Identify session open.
/// Each takes a hold while it lasts; background scans wait while any is
/// open, and listeners hear when that changes.
class BackgroundHolds extends ChangeNotifier {
  var _open = 0;
  var _disposed = false;

  /// Whether any hold is open.
  bool get held => _open > 0;

  /// Opens a hold. The function returned lets go of it; calling it again
  /// does nothing.
  void Function() hold() {
    var released = false;
    _open++;
    if (_open == 1) notifyListeners();
    return () {
      if (released) return;
      released = true;
      _open--;
      if (_open == 0 && !_disposed) notifyListeners();
    };
  }

  /// A hold let go after this does nothing.
  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
