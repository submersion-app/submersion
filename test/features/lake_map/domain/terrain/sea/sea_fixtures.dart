import 'dart:async';

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';

import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_grid.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_patches.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_squares.dart';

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

/// A loader whose answers a test gives by hand.
class FakeSquares {
  final asked = <SeaCell>[];

  /// When each request was made, by the test's clock.
  final askedAt = <DateTime>[];
  final _open = <SeaCell, Completer<SeaSquareAnswer>>{};

  int get inFlight => _open.length;

  Future<SeaSquareAnswer> load(SeaCell cell) {
    asked.add(cell);
    askedAt.add(clock.now());
    return (_open[cell] = Completer()).future;
  }

  void answer(SeaCell cell, SeaSquareAnswer answer) =>
      _open.remove(cell)!.complete(answer);

  void fail(SeaCell cell) => _open.remove(cell)!.completeError(StateError('x'));

  /// Answers every open request, and those the answers set off, until none
  /// is open.
  void answerAll(FakeAsync async, SeaSquareAnswer Function(SeaCell) answer) {
    while (_open.isNotEmpty) {
      for (final cell in _open.keys.toList()) {
        this.answer(cell, answer(cell));
      }
      async.flushMicrotasks();
    }
  }

  int timesAsked(SeaCell cell) => asked.where((c) => c == cell).length;
}

const SeaCell home = (lat: 10.0, lon: 20.0);

/// Lattice squares in a column east of [home], 0.06 degrees apart.
SeaCell square(int i) => (lat: 10.0 + i * 0.06, lon: 20.06);

BathymetryGrid gridAt(SeaCell cell) =>
    grid(south: cell.lat, west: cell.lon, depth: (_, _) => 12);

SeaSquareAnswer cached(SeaCell cell) =>
    SeaSquareAnswer(gridAt(cell), settled: true);

SeaSquareAnswer provisional(SeaCell cell) =>
    SeaSquareAnswer(gridAt(cell), settled: false);

const dry = SeaSquareAnswer(null, settled: true);
const failure = SeaSquareAnswer(null, settled: false);

/// The box [gridAt] covers for [cell].
LakeBbox boxOf(SeaCell cell) =>
    SeaGrid(gridAt(cell), SeaGridKind.lattice).footprint;

/// A lattice with [square] 0 around latitude 10 and [square] 5 around 11.
List<SeaCell> twoPlaces(double latitude, double longitude) =>
    latitude < 10.5 ? [square(0)] : [square(5)];

/// A patch loader whose answers a test gives by hand.
class FakePatches {
  final asked = <SeaPatchStage>[];
  final askedAt = <DateTime>[];
  final _open = <SeaPatchStage, Completer<SeaSquareAnswer>>{};

  int get inFlight => _open.length;

  Future<SeaSquareAnswer> load(SeaPatchStage stage) {
    asked.add(stage);
    askedAt.add(clock.now());
    return (_open[stage] = Completer()).future;
  }

  void answer(SeaPatchStage stage, SeaSquareAnswer answer) =>
      _open.remove(stage)!.complete(answer);

  void fail(SeaPatchStage stage) =>
      _open.remove(stage)!.completeError(StateError('x'));
}

/// A grid centred on a point, [cells] a side, each [cellMeters] wide.
BathymetryGrid gridAround(
  double latitude,
  double longitude, {
  required double cellMeters,
  required int cells,
  double depth = 10,
  String sourceId = 'test',
}) {
  final cell = cellMeters / 111320;
  return grid(
    south: latitude - cell * (cells - 1) / 2,
    west: longitude - cell * (cells - 1) / 2,
    rows: cells,
    cols: cells,
    cell: cell,
    depth: (_, _) => depth,
    sourceId: sourceId,
  );
}
