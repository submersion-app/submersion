import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Immutable description of a chart's visible window, expressed
/// as normalized fractions [0,1] of the total data range. Resolution- and
/// data-independent, so the anchor math is unit-testable with plain numbers.
///
/// `offsetX`/`offsetY` are the normalized left/top edges of the visible window
/// (`offsetY == 0` is the surface). The window spans `1/zoom` of the x axis
/// and `1/zoomY` of the y axis, so the offsets are valid in `[0, 1 - 1/zoom]`
/// and `[0, 1 - 1/zoomY]`. [zoomY] defaults to [zoom]: a chart that never
/// asks for a time-only zoom (#5069) keeps both axes at one factor.
@immutable
class ChartViewport {
  final double zoom; // >= 1.0, the x (time) zoom
  final double offsetX;
  final double offsetY;

  /// The y (depth) zoom, or null for "the same as [zoom]".
  final double? _zoomY;

  /// The deepest zoom this viewport allows. Defaults to [maxZoom]; a date
  /// chart over a long logbook raises it so a few weeks can fill the plot.
  final double zoomLimit;

  const ChartViewport({
    this.zoom = 1,
    double? zoomY,
    this.offsetX = 0,
    this.offsetY = 0,
    this.zoomLimit = maxZoom,
  }) : _zoomY = zoomY;

  /// A viewport showing [start]..[end] of the x range (fractions, 0..1).
  ///
  /// A window narrower than [zoomLimit] allows is widened about its centre,
  /// then shifted back inside 0..1, so a window ending at 1 still ends at 1.
  factory ChartViewport.forWindow(
    double start,
    double end, {
    double zoomLimit = maxZoom,
  }) {
    final width = (end - start).clamp(1.0 / zoomLimit, 1.0);
    final centre = (start + end) / 2;
    return ChartViewport(
      zoom: 1.0 / width,
      offsetX: centre - width / 2,
      zoomLimit: zoomLimit,
    )._clamped();
  }

  static const double minZoom = 1.0;
  static const double maxZoom = 10.0;
  static const ChartViewport reset = ChartViewport();

  /// The y (depth) zoom: its own factor when one was given, else [zoom].
  double get zoomY => _zoomY ?? zoom;

  bool get isZoomed => zoom > 1.0 || zoomY > 1.0;
  double get visibleWidth => 1.0 / zoom;
  double get visibleHeight => 1.0 / zoomY;

  /// Left edge of the visible x window, as a fraction of the full range.
  double get windowStart => offsetX;

  /// Right edge of the visible x window, as a fraction of the full range.
  double get windowEnd => offsetX + visibleWidth;

  /// Whether [other] shows the same window, whatever its zoom limit.
  bool sameWindowAs(ChartViewport other) =>
      zoom == other.zoom &&
      zoomY == other.zoomY &&
      offsetX == other.offsetX &&
      offsetY == other.offsetY;

  /// This viewport under a different [limit], zoomed out to it if needed.
  ChartViewport withZoomLimit(double limit) => ChartViewport(
    zoom: zoom.clamp(minZoom, limit),
    zoomY: zoomY.clamp(minZoom, limit),
    offsetX: offsetX,
    offsetY: offsetY,
    zoomLimit: limit,
  )._clamped();

  /// This viewport with the same x window and the whole y range: what a
  /// time-only zoom shows.
  ChartViewport withFullDepth() => ChartViewport(
    zoom: zoom,
    zoomY: 1,
    offsetX: offsetX,
    zoomLimit: zoomLimit,
  )._clamped();

  /// Zoom by [factor] (>1 = in, <1 = out) keeping the data point under the
  /// focal point fixed. [focalX]/[focalY] are fractions (0..1) of the visible
  /// plot area under the cursor/pinch (0 = left/top edge).
  ///
  /// Each axis scales by [factor] on its own and clamps to
  /// [minZoom]..[zoomLimit] on its own. With [timeOnly] the y axis is left
  /// exactly as it is.
  ChartViewport zoomedAt(
    double focalX,
    double focalY,
    double factor, {
    bool timeOnly = false,
  }) {
    final newZoom = (zoom * factor).clamp(minZoom, zoomLimit);
    final newZoomY = timeOnly
        ? zoomY
        : (zoomY * factor).clamp(minZoom, zoomLimit);
    if (newZoom == zoom && newZoomY == zoomY) return this;
    final anchorX =
        offsetX + focalX / zoom; // data fraction under focus, before
    final anchorY = offsetY + focalY / zoomY;
    return ChartViewport(
      zoom: newZoom,
      zoomY: newZoomY,
      offsetX: anchorX - focalX / newZoom, // keep it under focus, after
      offsetY: anchorY - focalY / newZoomY,
      zoomLimit: zoomLimit,
    )._clamped();
  }

  /// Pan by a normalized delta (fractions of the total range).
  ChartViewport pannedBy(double dx, double dy) => ChartViewport(
    zoom: zoom,
    zoomY: zoomY,
    offsetX: offsetX + dx,
    offsetY: offsetY + dy,
    zoomLimit: zoomLimit,
  )._clamped();

  /// This viewport at the same zoom with the point at fractions [x], [y] of
  /// the full range mid-window, or as near as the range allows.
  ChartViewport centredOn(double x, double y) => ChartViewport(
    zoom: zoom,
    zoomY: zoomY,
    offsetX: x - visibleWidth / 2,
    offsetY: y - visibleHeight / 2,
    zoomLimit: zoomLimit,
  )._clamped();

  /// The window [t] of the way from [a] to [b], moving each edge of the
  /// window steadily, so what the plot shows changes evenly with [t]. Keeps
  /// [a]'s zoom limit.
  static ChartViewport lerp(ChartViewport a, ChartViewport b, double t) {
    // Exactly the ends, not a rounding error away: a window rebuilt from its
    // edges can come back a hair off its own zoom.
    if (t <= 0) return a;
    if (t >= 1) return b.withZoomLimit(a.zoomLimit);
    double mix(double x, double y) => x + (y - x) * t;
    final start = mix(a.windowStart, b.windowStart);
    final end = mix(a.windowEnd, b.windowEnd);
    final top = mix(a.offsetY, b.offsetY);
    final bottom = mix(
      a.offsetY + a.visibleHeight,
      b.offsetY + b.visibleHeight,
    );
    return ChartViewport(
      zoom: 1.0 / (end - start),
      zoomY: 1.0 / (bottom - top),
      offsetX: start,
      offsetY: top,
      zoomLimit: a.zoomLimit,
    )._clamped();
  }

  ChartViewport _clamped() {
    final zoomX = zoom.clamp(minZoom, zoomLimit);
    final zoomYClamped = zoomY.clamp(minZoom, zoomLimit);
    return ChartViewport(
      zoom: zoomX,
      zoomY: zoomYClamped,
      offsetX: offsetX.clamp(0.0, 1.0 - 1.0 / zoomX),
      offsetY: offsetY.clamp(0.0, 1.0 - 1.0 / zoomYClamped),
      zoomLimit: zoomLimit,
    );
  }
}

/// Maps a gesture's [localPos] (in the full widget [box]) to a fraction
/// (0..1, clamped) of the inner plot rect, given the reserved axis gutters.
/// fl_chart reserves [left]/[right]/[top]/[bottom] for axis names + tick
/// labels (+ the gas strip), so the data window only fills the inner rect.
({double fx, double fy}) chartFocalFraction(
  Offset localPos,
  Size box, {
  required double left,
  required double right,
  required double top,
  required double bottom,
}) {
  final plotW = (box.width - left - right).clamp(1.0, double.infinity);
  final plotH = (box.height - top - bottom).clamp(1.0, double.infinity);
  return (
    fx: ((localPos.dx - left) / plotW).clamp(0.0, 1.0),
    fy: ((localPos.dy - top) / plotH).clamp(0.0, 1.0),
  );
}

/// Whether [localPos] (in the full widget [box]) lies on the inner plot rect,
/// edges included, rather than in an axis gutter. Scroll-to-zoom only acts
/// here, so a scroll over an axis is left to the page (issue #5478).
bool chartPlotContains(
  Offset localPos,
  Size box, {
  required double left,
  required double right,
  required double top,
  required double bottom,
}) =>
    localPos.dx >= left &&
    localPos.dx <= box.width - right &&
    localPos.dy >= top &&
    localPos.dy <= box.height - bottom;

/// What a drag/scale event should do on an interactive chart.
enum ChartDragIntent { pan, scrub, zoomPan, none }

/// Decides the meaning of an in-progress gesture from the active pointer kind,
/// the pointer count, and whether the viewport is zoomed in. Keying off the
/// pointer kind (not the platform) is what lets one-finger touch keep scrubbing
/// while a mouse drag pans. A zoomed viewport flips one-finger touch from
/// scrub to pan ("drag to pan", matching the on-screen zoom hint); scrubbing
/// while zoomed remains available via tap and long-press drag.
ChartDragIntent chartDragIntent({
  required PointerDeviceKind kind,
  required int pointerCount,
  required bool isZoomed,
}) {
  if (pointerCount >= 2) return ChartDragIntent.zoomPan;
  if (kind != PointerDeviceKind.touch) return ChartDragIntent.pan;
  return isZoomed ? ChartDragIntent.pan : ChartDragIntent.scrub;
}
