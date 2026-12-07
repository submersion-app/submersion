import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart' show LatLngBounds;
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/domain/contour_label_path.dart';
import 'package:submersion/features/dive_3d/domain/spatial/bathymetry_terrain_builder.dart';
import 'package:submersion/features/dive_3d/domain/spatial/contour_builder.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';

/// Fill alpha for wet cells: translucent so the basemap reads through.
const double _fillOpacity = 0.72;
const double _contourOpacity = 0.9;
const double _minorStrokeCells = 0.25;
const double _majorStrokeCells = 0.45;
const Color _contourInk = Color(0xFFF8FAFC);

/// The rendered overlay plus where it sits on the map, and its contour
/// lines in map coordinates for the depth labels.
class BathymetryOverlayData {
  final Uint8List pngBytes;
  final LatLngBounds bounds;
  final List<ContourLabelPath> labelPaths;
  const BathymetryOverlayData({
    required this.pngBytes,
    required this.bounds,
    this.labelPaths = const [],
  });
}

/// The grid's footprint as cell-EDGE extents: origin coordinates are cell
/// CENTERS, so the image reaches half a cell beyond them on every side.
LatLngBounds bathymetryGridBounds(BathymetryGrid grid) {
  final halfLat = grid.cellSizeLatDeg / 2;
  final halfLon = grid.cellSizeLonDeg / 2;
  return LatLngBounds(
    LatLng(grid.originLat - halfLat, grid.originLon - halfLon),
    LatLng(
      grid.originLat + grid.cellSizeLatDeg * (grid.rows - 1) + halfLat,
      grid.originLon + grid.cellSizeLonDeg * (grid.cols - 1) + halfLon,
    ),
  );
}

/// Renders [grid] to a translucent PNG: wet cells tinted by the depth ramp
/// (0 to [rampMaxMeters], banding from [appearance]), land and nodata cells
/// FULLY TRANSPARENT so the basemap's real cartography shows through, and
/// the contour [levels] stroked on top (majors heavier, custom colours
/// respected). Returns null for degenerate grids.
///
/// The caller resolves the ramp and the levels, so every square on a map
/// shares one scale and the same lines (issue #5356).
///
/// With [clip] the image covers exactly that box (scaled by a fraction of a
/// pixel to fit whole pixels), so squares clipped to tiles that meet edge to
/// edge also meet on screen with neither a gap nor a double-tinted band.
/// The contour lines come back as [BathymetryOverlayData.labelPaths], cut to
/// the same box, for the map to write their depths along.
Future<BathymetryOverlayData?> buildBathymetryOverlay({
  required BathymetryGrid grid,
  required SeascapeAppearance appearance,
  required double rampMaxMeters,
  required List<ResolvedContourLevel> levels,
  LatLngBounds? clip,
  int pixelsPerCell = 4,
}) async {
  if (grid.rows < 2 || grid.cols < 2) return null;
  final ppc = pixelsPerCell.toDouble();
  final height = grid.rows * ppc;
  final full = bathymetryGridBounds(grid);
  final window = clip ?? full;

  // The window in full-image pixels: x east from the west edge, y down from
  // the north edge.
  double xOf(double lon) => (lon - full.west) / grid.cellSizeLonDeg * ppc;
  double yOf(double lat) => (full.north - lat) / grid.cellSizeLatDeg * ppc;
  final x0 = xOf(window.west);
  final y0 = yOf(window.north);
  final spanX = xOf(window.east) - x0;
  final spanY = yOf(window.south) - y0;
  if (spanX <= 0 || spanY <= 0) return null;
  final outW = math.max(1, spanX.round());
  final outH = math.max(1, spanY.round());

  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)
    ..scale(outW / spanX, outH / spanY)
    ..translate(-x0, -y0);
  final rampMax = math.max(rampMaxMeters, 1.0);

  // Cell fills. Grid rows run south to north; image y grows down, so grid
  // row r paints at image row (rows - 1 - r).
  final fill = ui.Paint();
  for (var r = 0; r < grid.rows; r++) {
    for (var c = 0; c < grid.cols; c++) {
      final depth = grid.depthAt(r, c);
      if (depth == null || depth <= 0) continue; // transparent window
      final t = (depth / rampMax).clamp(0.0, 1.0);
      fill.color = BathymetryTerrainBuilder.depthColor(
        t,
        banded: appearance.rampBanded,
      ).withValues(alpha: _fillOpacity);
      canvas.drawRect(
        ui.Rect.fromLTWH(c * ppc, (grid.rows - 1 - r) * ppc, ppc, ppc),
        fill,
      );
    }
  }

  // Contours: march in image space. Cell centers sit at (c + 0.5, r + 0.5)
  // cell units, north measured up from the south edge; y flips to image
  // coordinates.
  final labelPaths = <ContourLabelPath>[];
  for (final level in levels) {
    final polylines = marchGrid(
      rows: grid.rows,
      cols: grid.cols,
      depthAt: grid.depthAt,
      eastOf: (c) => (c + 0.5) * ppc,
      northOf: (r) => (r + 0.5) * ppc,
      levelMeters: level.depthMeters,
    );
    if (polylines.isEmpty) continue;
    final stroke = ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth =
          (level.isMajor ? _majorStrokeCells : _minorStrokeCells) * ppc
      ..color =
          (level.colorArgb != null ? Color(level.colorArgb!) : _contourInk)
              .withValues(alpha: _contourOpacity);
    for (final line in polylines) {
      final pts = line.pointsEastNorth;
      final path = ui.Path();
      for (var i = 0; i < pts.length ~/ 2; i++) {
        final x = pts[i * 2];
        final y = height - pts[i * 2 + 1];
        i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      canvas.drawPath(path, stroke);
      labelPaths.addAll(
        _labelRuns(
          pts,
          toLatLng: (east, north) => LatLng(
            full.south + north / ppc * grid.cellSizeLatDeg,
            full.west + east / ppc * grid.cellSizeLonDeg,
          ),
          window: window,
          level: level,
          minStep: 2 * ppc,
        ),
      );
    }
  }

  final image = await recorder.endRecording().toImage(outW, outH);
  try {
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) return null;
    return BathymetryOverlayData(
      pngBytes: byteData.buffer.asUint8List(),
      bounds: window,
      labelPaths: labelPaths,
    );
  } finally {
    image.dispose();
  }
}

/// The stretches of one contour line that lie inside [window], each as a
/// labelled map path of at least two points.
///
/// Thinned to a vertex every [minStep] source pixels (the run's last point
/// always kept): the map reprojects and re-places these paths on every frame
/// of a pan, and placing a label needs only the line's coarse shape.
Iterable<ContourLabelPath> _labelRuns(
  List<double> pointsEastNorth, {
  required LatLng Function(double east, double north) toLatLng,
  required LatLngBounds window,
  required ResolvedContourLevel level,
  required double minStep,
}) sync* {
  var run = <LatLng>[];
  ({double e, double n})? lastKept;
  LatLng? pending; // a skipped vertex, kept if it ends the run
  ContourLabelPath close(List<LatLng> points) => ContourLabelPath(
    points: List.unmodifiable(points),
    label: level.label,
    isMajor: level.isMajor,
  );
  List<LatLng> finish() => [...run, ?pending];
  for (var i = 0; i < pointsEastNorth.length ~/ 2; i++) {
    final e = pointsEastNorth[i * 2];
    final n = pointsEastNorth[i * 2 + 1];
    final point = toLatLng(e, n);
    if (!window.contains(point)) {
      final points = finish();
      if (points.length >= 2) yield close(points);
      run = <LatLng>[];
      lastKept = null;
      pending = null;
      continue;
    }
    final last = lastKept;
    if (last == null ||
        (e - last.e) * (e - last.e) + (n - last.n) * (n - last.n) >=
            minStep * minStep) {
      run.add(point);
      lastKept = (e: e, n: n);
      pending = null;
    } else {
      pending = point;
    }
  }
  final points = finish();
  if (points.length >= 2) yield close(points);
}
