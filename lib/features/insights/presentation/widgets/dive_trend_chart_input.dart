import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:submersion/core/ui/chart_viewport.dart';
import 'package:submersion/core/ui/trackpad_zoom_recognizer.dart';
import 'package:submersion/features/dive_log/presentation/widgets/chart_touch_recognizer.dart';

/// Axis gutters `DiveTrendChart` reserves around its plot. A gesture's focal
/// point is taken against the inner plot rect, not the whole widget. A value
/// axis name adds its own gutter left of these (see
/// [TrendChartInputLayer.plotInsets]).
const trendChartPlotInsets = (left: 50.0, right: 0.0, top: 0.0, bottom: 30.0);

/// Every pointer input a `DiveTrendChart` understands: mouse drag and wheel,
/// touch drag and pinch, and trackpad pan-zoom.
///
/// Owns gesture bookkeeping only. The viewport belongs to the chart, which
/// hands the current one in and takes each new one back through
/// [onViewportChanged], so the zoom buttons and the overview strip edit the
/// same value.
class TrendChartInputLayer extends StatefulWidget {
  const TrendChartInputLayer({
    super.key,
    required this.box,
    required this.viewport,
    required this.onViewportChanged,
    required this.child,
    this.onNavigationEnd,
    this.plotInsets = trendChartPlotInsets,
  });

  final Size box;

  /// The gutters the chart reserves around its plot this frame: zoom is
  /// anchored on the plot rect inside them, and scroll-to-zoom acts only
  /// there (issue #5478).
  final ({double left, double right, double top, double bottom}) plotInsets;
  final ChartViewport viewport;
  final ValueChanged<ChartViewport> onViewportChanged;
  final Widget child;

  /// Fires once a navigation settles: pointer up after a pan or pinch, the
  /// end of a trackpad gesture, and each wheel or arrow-key step. Not called
  /// when the viewport did not change.
  final VoidCallback? onNavigationEnd;

  @override
  State<TrendChartInputLayer> createState() => _TrendChartInputLayerState();
}

class _TrendChartInputLayerState extends State<TrendChartInputLayer> {
  /// The latest viewport this layer emitted or was given. Several pointer
  /// events can land in one frame, before the chart rebuilds with the value
  /// emitted for the first, so deltas must build on this rather than on
  /// `widget.viewport`.
  late ChartViewport _current = widget.viewport;

  ChartViewport _gestureStartViewport = ChartViewport.reset;
  PointerDeviceKind _activePointerKind = PointerDeviceKind.mouse;
  int _activePointerCount = 0;
  Offset? _lastPointerLocal;
  bool _touchDragClaimed = false;
  final Map<int, Offset> _touchPositions = {};
  List<int> _pinchPointers = const [];
  double _pinchStartDistance = 1;
  Offset _pinchStartFocal = Offset.zero;

  final FocusNode _focusNode = FocusNode(debugLabel: 'trend-chart');

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(TrendChartInputLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _current = widget.viewport;
  }

  /// Whether the viewport moved since navigation last settled.
  bool _navigated = false;

  /// Emits [next] unless it shows the same window as the current viewport,
  /// so a step clamped to a no-op (a wheel out at zoom 1, a pan past an
  /// edge) does not rebuild the chart.
  void _emit(ChartViewport next) {
    if (next.sameWindowAs(_current)) return;
    _current = next;
    _navigated = true;
    widget.onViewportChanged(next);
  }

  void _settle() {
    if (!_navigated) return;
    _navigated = false;
    widget.onNavigationEnd?.call();
  }

  double _focalX(Offset localPos) => chartFocalFraction(
    localPos,
    widget.box,
    left: widget.plotInsets.left,
    right: widget.plotInsets.right,
    top: widget.plotInsets.top,
    bottom: widget.plotInsets.bottom,
  ).fx;

  /// Whether [localPos] is over the plot rather than an axis. Wheel and
  /// trackpad scrolls act only here; over an axis they belong to the page.
  bool _inPlot(Offset localPos) => chartPlotContains(
    localPos,
    widget.box,
    left: widget.plotInsets.left,
    right: widget.plotInsets.right,
    top: widget.plotInsets.top,
    bottom: widget.plotInsets.bottom,
  );

  double _plotWidth() =>
      (widget.box.width - widget.plotInsets.left - widget.plotInsets.right)
          .clamp(1.0, double.infinity);

  /// The window [_current] zoomed by [factor] about [localPosition].
  ChartViewport _zoomedAt(Offset localPosition, double factor) =>
      _current.zoomedAt(_focalX(localPosition), 0, factor);

  /// The window a wheel step over the plot moves to. A horizontal wheel, or
  /// shift with a vertical one, scrolls through time; a plain vertical wheel
  /// zooms at the pointer.
  ChartViewport _wheelStep(PointerScrollEvent event) {
    final horizontal = event.scrollDelta.dx != 0
        ? event.scrollDelta.dx
        : HardwareKeyboard.instance.isShiftPressed
        ? event.scrollDelta.dy
        : 0.0;
    if (horizontal != 0) {
      return _current.pannedBy(horizontal / _plotWidth() / _current.zoom, 0);
    }
    return _zoomedAt(
      event.localPosition,
      event.scrollDelta.dy < 0 ? 1.1 : 1 / 1.1,
    );
  }

  void _onWheel(PointerScrollEvent event) {
    _activePointerKind = PointerDeviceKind.mouse;
    _emit(_wheelStep(event));
    _settle();
  }

  void _zoomAt(Offset localPosition, double zoomDelta) {
    if (zoomDelta == 0) return;
    _activePointerKind = PointerDeviceKind.trackpad;
    _emit(_zoomedAt(localPosition, math.pow(2, zoomDelta).toDouble()));
  }

  /// Whether a trackpad move would change the window: a zoom out of the
  /// whole range, or a pan of it, has nothing to do and is left to the page.
  bool _trackpadWouldAct(Offset localPosition, double zoomDelta, double dx) =>
      (zoomDelta != 0 &&
          !_zoomedAt(
            localPosition,
            math.pow(2, zoomDelta).toDouble(),
          ).sameWindowAs(_current)) ||
      (dx != 0 && !_pannedByPixels(dx).sameWindowAs(_current));

  void _beginPinch() {
    _pinchPointers = _touchPositions.keys.take(2).toList(growable: false);
    final p0 = _touchPositions[_pinchPointers[0]]!;
    final p1 = _touchPositions[_pinchPointers[1]]!;
    _pinchStartDistance = (p0 - p1).distance.clamp(1.0, double.infinity);
    _pinchStartFocal = (p0 + p1) / 2;
    _gestureStartViewport = _current;
  }

  void _updatePinch() {
    if (_pinchPointers.length < 2) return;
    final p0 = _touchPositions[_pinchPointers[0]];
    final p1 = _touchPositions[_pinchPointers[1]];
    if (p0 == null || p1 == null) return;
    final scale =
        (p0 - p1).distance.clamp(1.0, double.infinity) / _pinchStartDistance;
    var vp = _gestureStartViewport.zoomedAt(
      _focalX(_pinchStartFocal),
      0,
      scale,
    );
    final panPx = (p0 + p1) / 2 - _pinchStartFocal;
    vp = vp.pannedBy(-panPx.dx / _plotWidth() / vp.zoom, 0);
    _emit(vp);
  }

  /// Pans by a pointer movement of [dxPixels], the way a drag does: content
  /// follows the movement, so the window moves the other way.
  ChartViewport _pannedByPixels(double dxPixels) =>
      _current.pannedBy(-dxPixels / _plotWidth() / _current.zoom, 0);

  void _panByPixels(double dxPixels) => _emit(_pannedByPixels(dxPixels));

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (!_current.isZoomed) return KeyEventResult.ignored;
    final step = _current.visibleWidth / 4;
    final double dx;
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      dx = -step;
    } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      dx = step;
    } else {
      return KeyEventResult.ignored;
    }
    _emit(_current.pannedBy(dx, 0));
    _settle();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(focusNode: _focusNode, onKeyEvent: _onKey, child: _gestures());
  }

  Widget _gestures() {
    return RawGestureDetector(
      gestures: {
        TrackpadZoomGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<TrackpadZoomGestureRecognizer>(
              () => TrackpadZoomGestureRecognizer(debugOwner: this),
              (recognizer) => recognizer
                ..onZoom = _zoomAt
                ..claimsGestureAt = _inPlot
                ..wouldAct = _trackpadWouldAct
                ..onPan = (_, dx) => _panByPixels(dx),
            ),
      },
      child: Listener(
        onPointerDown: (event) {
          _focusNode.requestFocus();
          _activePointerCount++;
          _activePointerKind = event.kind;
          _lastPointerLocal = event.localPosition;
          if (event.kind == PointerDeviceKind.touch) {
            _touchPositions[event.pointer] = event.localPosition;
            if (_touchPositions.length == 2) _beginPinch();
          }
        },
        onPointerMove: (event) {
          final prev = _lastPointerLocal;
          _lastPointerLocal = event.localPosition;
          if (event.kind == PointerDeviceKind.touch) {
            _touchPositions[event.pointer] = event.localPosition;
          }
          if (prev == null) return;
          final intent = chartDragIntent(
            kind: _activePointerKind,
            pointerCount: _activePointerCount,
            isZoomed: _current.isZoomed,
          );
          if (intent == ChartDragIntent.zoomPan &&
              _activePointerKind == PointerDeviceKind.touch) {
            _updatePinch();
            return;
          }
          if (intent != ChartDragIntent.pan) return;
          // A touch drag only pans once the claim recognizer has won the
          // arena, so a scrub is never fought by a pan.
          if (_activePointerKind == PointerDeviceKind.touch &&
              !_touchDragClaimed) {
            return;
          }
          final d = event.localPosition - prev;
          _emit(_current.pannedBy(-d.dx / _plotWidth() / _current.zoom, 0));
        },
        onPointerUp: (event) {
          if (_activePointerCount > 0) _activePointerCount--;
          _lastPointerLocal = null;
          _touchPositions.remove(event.pointer);
          if (_pinchPointers.contains(event.pointer)) {
            _touchPositions.length >= 2
                ? _beginPinch()
                : _pinchPointers = const [];
          }
          if (_activePointerCount == 0) _settle();
        },
        onPointerCancel: (event) {
          if (_activePointerCount > 0) _activePointerCount--;
          _lastPointerLocal = null;
          _touchPositions.remove(event.pointer);
          _pinchPointers = const [];
          _settle();
        },
        onPointerPanZoomEnd: (_) => _settle(),
        // Trackpad pan-zoom is claimed by the recognizer above, and the
        // wheel over the plot through the pointer signal resolver, so
        // neither also scrolls the enclosing page. A step that would change
        // nothing (zooming out the whole range) is left to the page.
        onPointerSignal: (event) {
          if (event is! PointerScrollEvent ||
              !_inPlot(event.localPosition) ||
              _wheelStep(event).sameWindowAs(_current)) {
            return;
          }
          GestureBinding.instance.pointerSignalResolver.register(
            event,
            (signal) => _onWheel(signal as PointerScrollEvent),
          );
        },
        child: Stack(
          children: [
            widget.child,
            Positioned.fill(
              child: RawGestureDetector(
                behavior: HitTestBehavior.translucent,
                gestures: {
                  ChartTouchClaimRecognizer:
                      GestureRecognizerFactoryWithHandlers<
                        ChartTouchClaimRecognizer
                      >(
                        () => ChartTouchClaimRecognizer(
                          isZoomed: () => _current.isZoomed,
                          debugOwner: this,
                        ),
                        (recognizer) {
                          recognizer.onClaimed = () {
                            _touchDragClaimed = true;
                          };
                          recognizer.onReleased = () {
                            _touchDragClaimed = false;
                          };
                        },
                      ),
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
