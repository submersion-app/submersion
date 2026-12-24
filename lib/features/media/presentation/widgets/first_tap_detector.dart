import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Takes a tap on [child] even under a layer that wants every tap.
///
/// The full-size viewers lay such a layer over the photo, to show and hide
/// their controls. It is hit first, and of several taps on one spot Flutter
/// picks the first, so an ordinary button on the photo never fires. This one
/// claims the tap as the finger lifts, before that choice is made. A swipe
/// or a pinch has ruled a tap out by then, so both still reach the pager.
class FirstTapDetector extends StatelessWidget {
  const FirstTapDetector({
    super.key,
    required this.onTap,
    this.excludeFromSemantics = false,
    required this.child,
  });

  final VoidCallback onTap;

  /// For a [child] that already tells screen readers it is a button.
  final bool excludeFromSemantics;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final detector = RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      gestures: {
        _FirstTapRecognizer:
            GestureRecognizerFactoryWithHandlers<_FirstTapRecognizer>(
              _FirstTapRecognizer.new,
              (recognizer) => recognizer.onTap = onTap,
            ),
      },
      child: child,
    );
    if (excludeFromSemantics) return detector;
    // Said here: a recognizer of its own type gives screen readers no tap.
    return Semantics(button: true, onTap: onTap, child: detector);
  }
}

class _FirstTapRecognizer extends TapGestureRecognizer {
  @override
  void handlePrimaryPointer(PointerEvent event) {
    super.handlePrimaryPointer(event);
    if (event is PointerUpEvent) resolve(GestureDisposition.accepted);
  }
}
