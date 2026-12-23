import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show
        GestureBinding,
        PointerDeviceKind,
        PointerSignalEvent,
        kMiddleMouseButton;
import 'package:flutter/widgets.dart';

import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_camera_input.dart';
import 'package:submersion/features/lake_map/presentation/render/two_finger_turn.dart';

/// Feeds touch, mouse and keyboard over [child] to the lake map's [camera].
class LakePointerInput extends StatefulWidget {
  const LakePointerInput({
    super.key,
    required this.camera,
    required this.child,
    this.insideScrollingPage = false,
  });

  final LakeCameraController camera;
  final Widget child;

  /// The page around the view keeps the plain wheel, a trackpad swipe and
  /// the keys; see [LakeCameraInput].
  final bool insideScrollingPage;

  @override
  State<LakePointerInput> createState() => _LakePointerInputState();
}

class _LakePointerInputState extends State<LakePointerInput> {
  LakeCameraController get _camera => widget.camera;

  // Touch points on screen, for the pinch focus and the rotation.
  final Map<int, Offset> _touches = {};
  final TwoFingerTurn _turn = TwoFingerTurn();

  void _trackPointer(PointerEvent e) {
    _camera.grabPan = (e.buttons & kMiddleMouseButton) != 0;
    if (e.kind == PointerDeviceKind.mouse) {
      // The middle-button grab holds the spot under the pointer.
      _camera.zoomFocus = e.localPosition;
      return;
    }
    if (e.kind != PointerDeviceKind.touch) return;
    final isNew = !_touches.containsKey(e.pointer);
    _touches[e.pointer] = e.localPosition;
    _updateZoomFocus();
    _updateRotation(restart: isNew);
  }

  void _releasePointer(PointerEvent e) {
    _camera.grabPan = false;
    if (_touches.remove(e.pointer) != null) {
      _updateZoomFocus();
      _updateRotation(restart: true);
    }
  }

  /// Turning two fingers around each other turns the map once past the snap
  /// threshold; zoom and grab pause while it turns.
  void _updateRotation({required bool restart}) {
    if (_touches.length != 2 || restart) {
      _turn.reset();
      _camera
        ..rotating = false
        ..endRotation();
      if (_touches.length != 2) return;
    }
    final pts = _touches.values.toList();
    final v = pts[1] - pts[0];
    final delta = _turn.update(math.atan2(v.dy, v.dx));
    _camera.rotating = _turn.snapped;
    if (delta != 0) _camera.rotateMap(delta);
  }

  /// A pinch zooms towards the middle of the fingers.
  void _updateZoomFocus() {
    if (_touches.length < 2) return; // keep the last focus for the fade-out
    var sum = Offset.zero;
    for (final p in _touches.values) {
      sum += p;
    }
    _camera.zoomFocus = sum / _touches.length.toDouble();
  }

  /// Inside a scrolling page a wheel event with Ctrl or Cmd held zooms the
  /// view (the camera checks the keys) and must not scroll the page too.
  void _onPointerSignal(PointerSignalEvent e) {
    if (!widget.insideScrollingPage) return;
    if (LakeCameraController.zoomModifierHeld()) {
      // Claimed first (this view is deeper than the page's scrollable), so
      // the page stays where it is.
      GestureBinding.instance.pointerSignalResolver.register(e, (_) {});
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    // The buttons are read on every event, so pressing the left button and
    // releasing the middle one mid-drag switches back to looking, and a
    // lost button-up cannot leave the grab on.
    onPointerDown: _trackPointer,
    onPointerMove: _trackPointer,
    onPointerHover: (e) {
      _camera
        ..grabPan = false
        // The wheel zooms towards the mouse pointer.
        ..zoomFocus = e.localPosition;
    },
    onPointerUp: _releasePointer,
    onPointerCancel: _releasePointer,
    onPointerSignal: _onPointerSignal,
    child: LakeCameraInput(
      camera: _camera,
      insideScrollingPage: widget.insideScrollingPage,
      // Inside the controls, so the focus found is theirs. An arrow key or
      // Tab moves it to a button of the page; a click on the map brings the
      // flying keys back. In a scrolling page they stay with the page.
      child: widget.insideScrollingPage
          ? widget.child
          : Builder(
              builder: (context) => Listener(
                onPointerDown: (_) => Focus.maybeOf(
                  context,
                  createDependency: false,
                )?.requestFocus(),
                child: widget.child,
              ),
            ),
    ),
  );
}
