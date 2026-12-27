/// Which drag directions a `Dive3dInteractiveViewport` reverses. By default
/// none: the scene follows the finger.
class ViewportDrag {
  const ViewportDrag({
    this.reverseX = false,
    this.reverseY = false,
    this.reversePan = false,
  });

  /// Turning the scene left/right and up/down.
  final bool reverseX;
  final bool reverseY;

  /// Dragging the scene across the screen.
  final bool reversePan;

  @override
  bool operator ==(Object other) =>
      other is ViewportDrag &&
      other.reverseX == reverseX &&
      other.reverseY == reverseY &&
      other.reversePan == reversePan;

  @override
  int get hashCode => Object.hash(reverseX, reverseY, reversePan);
}
