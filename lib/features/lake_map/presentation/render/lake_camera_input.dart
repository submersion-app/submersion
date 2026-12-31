import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_scene/scene.dart';

import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';

/// Feeds the pointer, wheel and key input over [child] to [camera].
///
/// On its own page the view takes every gesture ([CameraControls]). With
/// [insideScrollingPage] a trackpad swipe belongs to the page and only the
/// pinch is the camera's, as in the seascape (issue #3393): the scale
/// recognizer of [CameraControls] takes trackpad gestures too, and wins a
/// quick swipe from the page.
class LakeCameraInput extends StatefulWidget {
  const LakeCameraInput({
    super.key,
    required this.camera,
    required this.child,
    this.insideScrollingPage = false,
  });

  final LakeCameraController camera;
  final bool insideScrollingPage;
  final Widget child;

  @override
  State<LakeCameraInput> createState() => _LakeCameraInputState();
}

class _LakeCameraInputState extends State<LakeCameraInput> {
  /// The scale of the running gesture at its last event; both report it
  /// from the gesture's start.
  double _touchScale = 1;
  double _trackpadScale = 1;

  LakeCameraController get _camera => widget.camera;

  void _onScaleUpdate(ScaleUpdateDetails details) {
    if (details.pointerCount < 2) {
      _camera.handleDragUpdate(details.focalPointDelta);
      return;
    }
    final factor = _factor(details.scale, _touchScale);
    _touchScale = details.scale;
    _camera.handleScaleUpdate(factor, details.focalPointDelta);
  }

  void _onPinch(PointerPanZoomUpdateEvent event) {
    final factor = _factor(event.scale, _trackpadScale);
    _trackpadScale = event.scale;
    // A plain swipe scrolls the page: the camera, a flight of it included,
    // is left alone.
    if (factor == 1) return;
    _camera
      ..zoomFocus = event.localPosition
      ..handleScaleUpdate(factor, Offset.zero);
  }

  static double _factor(double scale, double last) =>
      last <= 0 ? 1 : scale / last;

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) _camera.handleScroll(event.scrollDelta.dy);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.insideScrollingPage) {
      return CameraControls(
        controller: _camera,
        autofocus: true,
        child: widget.child,
      );
    }
    return Focus(
      // The keys belong to the page until the diver clicks the view or moves
      // the focus here.
      onKeyEvent: (_, event) => _camera.handleKeyEvent(event)
          ? KeyEventResult.handled
          : KeyEventResult.ignored,
      onFocusChange: (focused) {
        if (!focused) _camera.releaseInput();
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerSignal: _onPointerSignal,
        onPointerPanZoomStart: (_) => _trackpadScale = 1,
        onPointerPanZoomUpdate: _onPinch,
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.biggest.isFinite) {
              _camera.viewportSize = constraints.biggest;
            }
            return RawGestureDetector(
              behavior: HitTestBehavior.translucent,
              gestures: {
                _PageScaleGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      _PageScaleGestureRecognizer
                    >(
                      _PageScaleGestureRecognizer.new,
                      (recognizer) => recognizer
                        ..onStart = ((_) => _touchScale = 1)
                        ..onUpdate = _onScaleUpdate,
                    ),
              },
              child: widget.child,
            );
          },
        ),
      ),
    );
  }
}

/// A scale recognizer that leaves trackpad gestures to the page around it;
/// `supportedDevices` would not, since it filters pointer-down events only.
class _PageScaleGestureRecognizer extends ScaleGestureRecognizer {
  @override
  bool isPointerPanZoomAllowed(PointerPanZoomStartEvent event) => false;
}
