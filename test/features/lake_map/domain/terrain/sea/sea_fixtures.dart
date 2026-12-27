import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';

/// A grid whose south-west cell centre is at [south], [west], [rows] by
/// [cols] cells of [cell] degrees, with [depth] deciding each cell.
BathymetryGrid grid({
  required double south,
  required double west,
  int rows = 40,
  int cols = 40,
  double cell = 0.001,
  required double? Function(int row, int col) depth,
  String sourceId = 'test',
}) => BathymetryGrid(
  originLat: south,
  originLon: west,
  cellSizeLatDeg: cell,
  cellSizeLonDeg: cell,
  rows: rows,
  cols: cols,
  depthsMeters: [
    for (var r = 0; r < rows; r++)
      for (var c = 0; c < cols; c++) depth(r, c),
  ],
  sourceId: sourceId,
  resolutionMeters: cell * 111320,
  fetchedAt: DateTime.utc(2026),
);
