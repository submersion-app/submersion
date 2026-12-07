import 'dart:math' as math;

import 'package:flutter/gestures.dart';

import 'package:submersion/core/ui/trackpad_zoom.dart';

/// Recognizes a trackpad two-finger gesture (pan-zoom) and reports a zoom-level
/// delta, anchored at the pointer: vertical scroll for a two-finger scroll,
/// the scale change for a pinch (see [isTrackpadPinch]).
///
/// Install it via a `RawGestureDetector` around any zoomable widget (a map, the
/// dive profile chart). It accepts the gesture *eagerly*, so it wins the gesture
/// arena. Winning does two jobs at once:
///
///  1. the host widget's own scale recognizer (e.g. flutter_map's) is rejected,
///     so it cannot fight the zoom we apply, and
///  2. an enclosing scrollable is rejected, so a scroll over the widget zooms it
///     instead of scrolling the page ("capture the gesture when hovered").
///
/// It claims only trackpad pan-zoom: [addAllowedPointer] is intentionally a
/// no-op, so ordinary pointers (mouse, touch, and even a trackpad click-drag)
/// are left to other recognizers. Touch pinch (two ordinary pointers) and the
/// mouse wheel (a pointer signal) are therefore unaffected.
class TrackpadZoomGestureRecognizer extends OneSequenceGestureRecognizer {
  TrackpadZoomGestureRecognizer({super.debugOwner})
    : super(supportedDevices: const {PointerDeviceKind.trackpad});

  /// Called per update with the pointer's local position and an additive
  /// zoom-level delta (positive = zoom in). Map consumers add it to
  /// `camera.zoom`; the dive profile chart applies `pow(2, delta)` as a factor.
  void Function(Offset localPosition, double zoomDelta)? onZoom;

  /// Called per update with the pointer's local position and the swipe's
  /// horizontal movement in logical pixels. Null leaves a sideways swipe
  /// inert, which is what the maps and the dive profile chart want.
  void Function(Offset localPosition, double dx)? onPan;

  /// Whether a gesture starting at [localPosition] is this recognizer's to
  /// take. One it declines never enters the arena, so an enclosing scrollable
  /// gets it instead: a chart passes its plot rect here so a scroll over an
  /// axis scrolls the page rather than zooming (issue #5478). Asked once, at
  /// the gesture's start. Null takes every gesture.
  bool Function(Offset localPosition)? claimsGestureAt;

  double _lastScale = 1.0;

  /// Whether this gesture has turned out to be a pinch. Once it has, its pan
  /// is the pinch's own by-product (see [isTrackpadPinch]) and is ignored for
  /// the rest of the gesture.
  bool _isPinch = false;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    // Do not claim ordinary pointers (e.g. trackpad click-drag) — those should
    // pan via the host widget.
  }

  @override
  bool isPointerPanZoomAllowed(PointerPanZoomStartEvent event) =>
      super.isPointerPanZoomAllowed(event) &&
      (claimsGestureAt?.call(event.localPosition) ?? true);

  @override
  void addAllowedPointerPanZoom(PointerPanZoomStartEvent event) {
    super.addAllowedPointerPanZoom(event);
    _lastScale = 1.0;
    _isPinch = false;
    startTrackingPointer(event.pointer, event.transform);
    resolve(GestureDisposition.accepted);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerPanZoomUpdateEvent) {
      // Scroll contribution (vertical pan) plus pinch contribution (the change
      // in cumulative scale since the previous update, expressed in zoom levels).
      // A pinch contributes no scroll or pan of its own.
      _isPinch = _isPinch || isTrackpadPinch(event.scale);
      final scrollDelta = _isPinch
          ? 0.0
          : trackpadScrollZoomDelta(event.panDelta.dy);
      final scaleRatio = _lastScale == 0 ? 1.0 : event.scale / _lastScale;
      _lastScale = event.scale;
      final pinchDelta = math.log(scaleRatio) / math.ln2;
      onZoom?.call(event.localPosition, scrollDelta + pinchDelta);
      final dx = event.panDelta.dx;
      if (dx != 0 && !_isPinch) onPan?.call(event.localPosition, dx);
    } else if (event is PointerPanZoomEndEvent) {
      stopTrackingPointer(event.pointer);
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'trackpadZoom';
}
