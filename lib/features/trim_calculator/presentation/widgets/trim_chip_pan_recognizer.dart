import 'package:flutter/gestures.dart';

/// A pan that wins at once when the finger lands on a chip, so dragging a
/// chip never scrolls the page, and leaves every other touch to the scroll
/// (issue #5028). The side view and the behind view share it.
class TrimChipPanRecognizer extends PanGestureRecognizer {
  TrimChipPanRecognizer({required this.onChip, required this.onPointerCancel});

  final bool Function(Offset localPosition) onChip;

  /// A pan reports a cancelled pointer through onEnd, like a lift; this
  /// tells the two apart.
  final void Function() onPointerCancel;

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerCancelEvent) onPointerCancel();
    super.handleEvent(event);
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (!onChip(event.localPosition)) return;
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}
