import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderMetaData;
import 'package:flutter/widgets.dart';

/// Keeps a tap on [child] from being one on the terrain as well, where
/// [child] lies over a [LakeSpotInput] and lets every touch through to it
/// for the camera.
class LakeTapKeeper extends StatelessWidget {
  const LakeTapKeeper({super.key, required this.child});

  final Widget child;

  static const Object _mark = 'lakeTapKeeper';

  /// Whether the press [e] is on a kept [child].
  static bool _keeps(PointerDownEvent e) {
    final hit = HitTestResult();
    GestureBinding.instance.hitTestInView(hit, e.position, e.viewId);
    return hit.path.any(
      (entry) => switch (entry.target) {
        RenderMetaData(:final metaData) => identical(metaData, _mark),
        _ => false,
      },
    );
  }

  @override
  Widget build(BuildContext context) => MetaData(metaData: _mark, child: child);
}

/// Tells a short tap and the mouse pointer over [child] (issue #6220).
///
/// Reads the raw pointer events rather than recognizing a tap: a tap
/// recognizer over the whole scene would make every drag of the camera wait
/// until it is no tap. Belongs under the markers, whose own taps then never
/// reach it.
class LakeSpotInput extends StatefulWidget {
  const LakeSpotInput({
    super.key,
    required this.onPress,
    required this.onTap,
    required this.onHover,
    required this.child,
  });

  /// A press that may become a tap. The camera moves from the first pixel on,
  /// so what was touched is looked up now, not when the finger lifts.
  final ValueChanged<Offset> onPress;

  /// The last press was a tap.
  final VoidCallback onTap;

  /// Where the mouse pointer rests; null once it left or a button is down.
  final ValueChanged<Offset?> onHover;
  final Widget child;

  @override
  State<LakeSpotInput> createState() => _LakeSpotInputState();
}

class _LakeSpotInputState extends State<LakeSpotInput> {
  /// Every pointer that is down, wherever it is: a pinch may have its first
  /// finger on a marker, which never reaches the listener below.
  final Set<int> _down = {};

  static const double _touchSlop = 10;

  /// The press that may become a tap: its pointer, start and time.
  ({int pointer, Offset at, Duration time})? _press;

  @override
  void initState() {
    super.initState();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_track);
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_track);
    super.dispose();
  }

  /// Runs after the listener below was told of the same event.
  void _track(PointerEvent e) {
    if (e is PointerDownEvent) {
      _down.add(e.pointer);
      if (_press?.pointer != e.pointer) _press = null;
    } else if (e is PointerUpEvent || e is PointerCancelEvent) {
      _down.remove(e.pointer);
    }
  }

  void _onDown(PointerDownEvent e) {
    widget.onHover(null);
    // A second finger makes it a gesture of the camera.
    if (_down.isNotEmpty ||
        e.buttons != kPrimaryButton ||
        LakeTapKeeper._keeps(e)) {
      _press = null;
      return;
    }
    _press = (pointer: e.pointer, at: e.localPosition, time: e.timeStamp);
    widget.onPress(e.localPosition);
  }

  /// Less than a tap elsewhere may move: here the view already turns.
  static double _slop(PointerDeviceKind kind) =>
      kind == PointerDeviceKind.mouse ? kPrecisePointerPanSlop : _touchSlop;

  void _onMove(PointerMoveEvent e) {
    final press = _press;
    if (press == null || press.pointer != e.pointer) return;
    if ((e.localPosition - press.at).distance > _slop(e.kind)) _press = null;
  }

  void _onUp(PointerUpEvent e) {
    final press = _press;
    if (press == null || press.pointer != e.pointer) return;
    _press = null;
    if (e.timeStamp - press.time < kLongPressTimeout) widget.onTap();
  }

  void _onCancel(PointerCancelEvent e) {
    _press = null;
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    onExit: (_) => widget.onHover(null),
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onUp,
      onPointerCancel: _onCancel,
      onPointerHover: (e) {
        if (e.kind == PointerDeviceKind.mouse) widget.onHover(e.localPosition);
      },
      child: widget.child,
    ),
  );
}
