import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_grid.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_patches.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_squares.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_terrain_tiles.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrarium_decoder.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

import 'sea_fixtures.dart';

/// The box of the place's own square, as [gridAt] fills it.
const homeBox = LakeBbox(west: 20.0, south: 10.0, east: 20.04, north: 10.04);

TileId tileOver(double lat, double lon) =>
    tilesCovering(lon, lat, lon, lat, 13).single;

/// A root tile inside the own square.
final id = tileOver(10.02, 20.02);

/// A tile only [square] 0 reaches.
final east = tileOver(10.01, 20.09);

/// The place the patches lie around, inside the own square.
const SeaCell patchPlace = (lat: 10.02, lon: 20.02);
const fineStage = SeaPatchStage(spanMeters: 1000, maxCells: 600);
const patchStages = [
  SeaPatchStage(spanMeters: 6000, maxCells: 120),
  SeaPatchStage(spanMeters: 4000, maxCells: 120),
  fineStage,
];

Future<SeaSquareAnswer> noPatches(SeaPatchStage _) async => dry;

SeaTerrainTiles tiles(
  FakeSquares fake, {
  SeaLattice? lattice,
  FakePatches? patches,
  bool Function(String sourceId)? sharpens,
  void Function(Set<String> sourceIds)? onSources,
}) => SeaTerrainTiles(
  home: home,
  homeBox: homeBox,
  rootZoom: 13,
  load: fake.load,
  lattice: lattice ?? (_, _) => [square(0)],
  settle: const Duration(milliseconds: 250),
  maxInFlight: 4,
  place: patchPlace,
  patchStages: patchStages,
  loadPatch: patches?.load ?? noPatches,
  sharpens: sharpens ?? (sourceId) => sourceId == 'test',
  onSources: onSources,
);

/// The diver steers, looks at the place from 300 m, and rests.
void lookClose(SeaTerrainTiles source, FakeAsync async) {
  for (var i = 0; i < 2; i++) {
    source.lookAt(
      latitude: patchPlace.lat,
      longitude: patchPlace.lon,
      rangeMeters: 300,
    );
  }
  async.elapse(const Duration(milliseconds: 250));
}

/// What a decode came to: a tile, null, or an error.
class Outcome {
  bool done = false;
  DecodedTile? tile;
  Object? error;
}

Outcome decode(SeaTerrainTiles source, TileId id, FakeAsync async) {
  final out = Outcome();
  source
      .decode(id)
      .then(
        (tile) => out
          ..done = true
          ..tile = tile,
        onError: (Object e) => out
          ..done = true
          ..error = e,
      );
  async.elapse(Duration.zero);
  return out;
}

/// Looks at latitude 10, then 1.1 km north of it, and rests. The source
/// takes the longitude first.
void grow(SeaTerrainTiles source, FakeAsync async) {
  source
    ..lookAt(longitude: 20.0, latitude: 10.0, rangeMeters: 20000)
    ..lookAt(longitude: 20.0, latitude: 10.01, rangeMeters: 20000);
  async.elapse(const Duration(milliseconds: 250));
}

void main() {
  test('one camera step far from the place brings the squares around '
      'it', () {
    // The view opens looking at the place, and reports only once the
    // diver has steered: the first report is a move from there.
    fakeAsync((async) {
      final fake = FakeSquares();
      final source = tiles(fake)
        ..lookAt(longitude: 20.0, latitude: 10.01, rangeMeters: 20000);
      async.elapse(const Duration(milliseconds: 250));
      expect(fake.asked, [home, square(0)]);
      source.close();
    });
  });

  test('clearing lets go of nothing: tiles are cut from the grids '
      'anew', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final source = tiles(fake);
      fake.answer(home, cached(home));
      async.flushMicrotasks();
      final before = decode(source, id, async);
      source.clear();
      final after = decode(source, id, async);
      expect(before.tile, isNotNull);
      expect(after.tile?.rgba, before.tile?.rgba);
      source.close();
    });
  });

  test('the roots cover the place\'s own box before anything has '
      'answered', () {
    fakeAsync((async) {
      final source = tiles(FakeSquares());
      expect(source.roots, tilesCovering(20.0, 10.0, 20.04, 10.04, 13));
      expect(source.roots, contains(id));
      expect(source.roots, isNot(contains(east)));
      expect(source.takeChanged(), isEmpty);
      source.close();
    });
  });

  test('a tile waits for the own square\'s first answer, then is cut from '
      'it', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final source = tiles(fake);
      final got = decode(source, id, async);
      expect(got.done, isFalse);
      fake.answer(home, cached(home));
      async.elapse(Duration.zero);
      expect(got.done, isTrue);
      expect(got.tile!.size, 130);
      expect(got.tile!.pad, 1);
      // Every later tile is cut at once.
      expect(decode(source, id, async).tile, isNotNull);
      source.close();
    });
  });

  test('no water at the place is an empty tile', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final source = tiles(fake);
      final got = decode(source, id, async);
      fake.answer(home, dry);
      async.elapse(Duration.zero);
      expect(got.done, isTrue);
      expect(got.tile, isNull);
      expect(got.error, isNull);
      source.close();
    });
  });

  test('an own square without an answer fails its tiles', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final source = tiles(fake);
      final got = decode(source, id, async);
      fake.answer(home, failure);
      async.elapse(Duration.zero);
      expect(got.error, isStateError);
      // Asked again before the square's own retry: still a failure, and no
      // request of its own.
      expect(decode(source, id, async).error, isStateError);
      expect(fake.asked, [home]);
      // News for the tiles in the place's box: they were waiting.
      expect(source.takeChanged(), hasLength(1));
      source.close();
    });
  });

  test('a tile asked for while the own square is tried again waits for '
      'that answer', () {
    // Each failure of a tile then stands for a failure of the square: the
    // view calls a place out of reach after two, and one hiccup is not two.
    fakeAsync((async) {
      final fake = FakeSquares();
      final source = tiles(fake);
      fake.answer(home, failure);
      async.elapse(const Duration(seconds: 1));
      expect(fake.asked, [home, home]);
      final waiting = decode(source, id, async);
      expect(waiting.done, isFalse);
      fake.answer(home, cached(home));
      async.elapse(Duration.zero);
      expect(waiting.tile, isNotNull);

      final other = FakeSquares();
      final again = tiles(other);
      other.answer(home, failure);
      async.elapse(const Duration(seconds: 1));
      final second = decode(again, id, async);
      expect(second.done, isFalse);
      other.answer(home, failure);
      async.elapse(Duration.zero);
      expect(second.error, isStateError);
      source.close();
      again.close();
    });
  });

  test('a place that turns out to have no water tells its tiles', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final source = tiles(fake);
      var woken = 0;
      source.onChanged = () => woken++;
      fake.answer(home, failure);
      async.elapse(Duration.zero);
      expect(woken, 1);
      expect(source.takeChanged(), hasLength(1));
      expect(source.takeChanged(), isEmpty);
      async.elapse(const Duration(seconds: 1));
      fake.answer(home, dry);
      async.elapse(Duration.zero);
      expect(woken, 2);
      final changed = source.takeChanged();
      expect(changed, hasLength(1));
      expect(tileMeets(id, changed.single), isTrue);
      expect(decode(source, id, async).tile, isNull);
      expect(decode(source, id, async).error, isNull);
      source.close();
    });
  });

  test('tiles are cut one to a turn of the event loop', () async {
    // Cut on the UI isolate: six in one frame would drop it.
    final source = SeaTerrainTiles(
      home: home,
      homeBox: homeBox,
      rootZoom: 13,
      load: (cell) async => cached(cell),
      lattice: (_, _) => const [],
      settle: const Duration(milliseconds: 250),
      maxInFlight: 4,
      place: patchPlace,
      patchStages: const [],
      loadPatch: noPatches,
      sharpens: (_) => false,
    );
    await source.decode(id); // the own square has answered
    var done = 0;
    for (var i = 0; i < 4; i++) {
      unawaited(source.decode(id).then((_) => done++));
    }
    var turns = 0;
    for (var before = 0; done < 4; before = done) {
      await Future<void>.delayed(Duration.zero);
      expect(done - before, lessThanOrEqualTo(1));
      expect(++turns, lessThan(50));
    }
    expect(turns, greaterThanOrEqualTo(4));
    source.close();
  });

  test('a grid that ends just short of a tile still shapes its border', () {
    fakeAsync((async) {
      final west = mercXToLon(-kOrigin + id.x * tileMercSize(13));
      // The own grid starts a third of a pixel inside the tile, the other
      // ends a third of a pixel short of it. The tile's western border
      // pixel, half a pixel outside, lies on the other grid alone.
      BathymetryGrid from(double edge, int cols, {required bool east}) => grid(
        south: 9.99,
        west: (east ? edge - cols * 0.0001 : edge) + 0.00005,
        rows: 700,
        cols: cols,
        cell: 0.0001,
        depth: (_, _) => 12,
      );
      final answers = {
        home: from(west + 0.0001, 300, east: false),
        square(0): from(west - 0.0001, 300, east: true),
      };
      final source = SeaTerrainTiles(
        home: home,
        homeBox: homeBox,
        rootZoom: 13,
        load: (cell) async => SeaSquareAnswer(answers[cell], settled: true),
        lattice: (_, _) => [square(0)],
        settle: const Duration(milliseconds: 250),
        maxInFlight: 4,
        place: patchPlace,
        patchStages: const [],
        loadPatch: noPatches,
        sharpens: (_) => false,
      );
      int border() {
        final tile = decode(source, id, async).tile!;
        return tile.rgba[(65 * tile.size) * 4 + 3];
      }

      async.flushMicrotasks();
      expect(border(), 0, reason: 'the own grid does not reach it');
      grow(source, async);
      async.flushMicrotasks();
      expect(border(), 255);
      source.close();
    });
  });

  test('a tile outside every held grid is empty at once', () {
    fakeAsync((async) {
      final source = tiles(FakeSquares());
      final got = decode(source, TileId(13, id.x + 50, id.y), async);
      expect(got.done, isTrue);
      expect(got.tile, isNull);
      source.close();
    });
  });

  test('a square that arrives is reported, adds its roots, and is drawn', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final source = tiles(fake);
      var woken = 0;
      source.onChanged = () => woken++;
      fake.answer(home, cached(home));
      async.elapse(Duration.zero);
      expect(woken, 1);
      source.takeChanged();
      expect(decode(source, east, async).tile, isNull);

      grow(source, async);
      fake.answer(square(0), cached(square(0)));
      async.flushMicrotasks();
      expect(woken, 2);
      final changed = source.takeChanged();
      expect(changed, hasLength(1));
      final box = changed.single, grid = boxOf(square(0));
      // Wider than the grid by a pixel: a tile's border lies outside it.
      for (final (outer, inner) in [
        (grid.west - box.west, 0.001),
        (box.east - grid.east, 0.001),
        (grid.south - box.south, 0.001),
        (box.north - grid.north, 0.001),
      ]) {
        expect(outer, greaterThan(0));
        expect(outer, lessThan(inner));
      }
      expect(source.roots, contains(east));
      expect(source.roots.toSet().length, source.roots.length);
      expect(decode(source, east, async).tile, isNotNull);
      source.close();
    });
  });

  test('a square the camera left takes its roots with it', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final source = tiles(fake, lattice: twoPlaces);
      grow(source, async);
      fake.answerAll(async, cached);
      source.takeChanged();
      expect(source.roots, contains(east));

      source.lookAt(longitude: 20.0, latitude: 11.0, rangeMeters: 20000);
      async.elapse(const Duration(milliseconds: 250));
      expect(source.roots, isNot(contains(east)));
      expect(source.roots, contains(id));
      expect(source.takeChanged(), hasLength(1));
      expect(decode(source, east, async).tile, isNull);
      source.close();
    });
  });

  test('a closed source lets a waiting tile go', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final source = tiles(fake);
      final got = decode(source, id, async);
      expect(got.done, isFalse);
      source.close();
      async.flushMicrotasks();
      expect(got.error, isStateError);
      expect(decode(source, id, async).error, isStateError);
      fake.answerAll(async, cached);
      async.elapse(const Duration(minutes: 5));
      expect(async.pendingTimers, isEmpty);
    });
  });

  group('sharper patches', () {
    test('a tile is split only as far as a held grid has cells for it', () {
      fakeAsync((async) {
        final fake = FakeSquares();
        final source = tiles(fake);
        final above = TileId(12, id.x >> 1, id.y >> 1);
        expect(source.finerThan(above), isFalse, reason: 'nothing held yet');
        fake.answer(home, cached(home));
        async.flushMicrotasks();
        // The own grid's cells are 110 m: a zoom 13 mesh cell is finer.
        final finest = SeaGrid(gridAt(home), SeaGridKind.place).finestZoom;
        expect(finest, 13);
        expect(source.finerThan(above), isTrue);
        expect(source.finerThan(id), isFalse);
        expect(source.finerThan(id.children.first), isFalse);
        expect(source.finerThan(TileId(12, above.x + 30, above.y)), isFalse);
        source.close();
      });
    });

    test('a patch that arrives is reported, drawn and lets finer tiles '
        'in', () {
      fakeAsync((async) {
        final fake = FakeSquares(), patches = FakePatches();
        final source = tiles(fake, patches: patches);
        var woken = 0;
        source.onChanged = () => woken++;
        fake.answer(home, cached(home));
        async.flushMicrotasks();
        source.takeChanged();
        expect(woken, 1);
        // Zoom 17: a tile 300 m wide, well inside the 1 km patch.
        final close = tilesCovering(20.02, 10.02, 20.02, 10.02, 17).single;
        double middle() {
          final tile = decode(source, close, async).tile!;
          final o = (65 * tile.size + 65) * 4;
          return terrariumElevation(
            tile.rgba[o],
            tile.rgba[o + 1],
            tile.rgba[o + 2],
          );
        }

        expect(middle(), closeTo(-12, 0.01), reason: 'the own square');
        expect(source.finerThan(id), isFalse);

        lookClose(source, async);
        expect(patches.asked, [fineStage]);
        final patch = gridAround(
          patchPlace.lat,
          patchPlace.lon,
          cellMeters: 10,
          cells: 100,
          depth: 5,
        );
        patches.answer(fineStage, SeaSquareAnswer(patch, settled: true));
        async.flushMicrotasks();
        expect(woken, 2);
        final changed = source.takeChanged();
        expect(changed, hasLength(1));
        final box = SeaGrid(patch, SeaGridKind.patch).footprint;
        expect(changed.single.west, lessThan(box.west));
        expect(changed.single.north, greaterThan(box.north));
        expect(changed.single.north - box.north, lessThan(0.001));
        expect(middle(), closeTo(-5, 0.01), reason: 'the patch');
        // 10 m cells: tiles down to zoom 16 show more than the one above.
        expect(source.finerThan(id), isTrue);
        expect(
          source.finerThan(
            tilesCovering(20.02, 10.02, 20.02, 10.02, 15).single,
          ),
          isTrue,
        );
        expect(source.finerThan(close), isFalse);
        // Outside the patch the own square's cells still set the limit.
        expect(
          source.finerThan(
            tilesCovering(20.002, 10.002, 20.002, 10.002, 15).single,
          ),
          isFalse,
        );
        expect(source.roots, contains(id));
        source.close();
      });
    });

    test('no patch is asked for where the own square is from a coarse '
        'source', () {
      fakeAsync((async) {
        final fake = FakeSquares(), patches = FakePatches();
        final source = tiles(
          fake,
          patches: patches,
          sharpens: (sourceId) => sourceId == 'noaa_dem',
        );
        fake.answer(home, cached(home));
        async.flushMicrotasks();
        lookClose(source, async);
        async.elapse(const Duration(minutes: 5));
        expect(patches.asked, isEmpty);
        source.close();
      });
    });

    test('a patch waits for the own square, and is asked for when it '
        'answers', () {
      fakeAsync((async) {
        final fake = FakeSquares(), patches = FakePatches();
        final source = tiles(fake, patches: patches);
        lookClose(source, async);
        expect(patches.asked, isEmpty);
        fake.answer(home, cached(home));
        async.flushMicrotasks();
        expect(patches.asked, [fineStage]);
        source.close();
      });
    });

    test('a closed source closes its patches', () {
      fakeAsync((async) {
        final fake = FakeSquares(), patches = FakePatches();
        final source = tiles(fake, patches: patches);
        fake.answer(home, cached(home));
        async.flushMicrotasks();
        lookClose(source, async);
        var woken = 0;
        source
          ..onChanged = (() => woken++)
          ..close();
        patches.answer(
          fineStage,
          SeaSquareAnswer(
            gridAround(10.02, 20.02, cellMeters: 10, cells: 100),
            settled: true,
          ),
        );
        async.elapse(const Duration(minutes: 5));
        expect(woken, 0);
        expect(source.takeChanged(), isEmpty);
        expect(async.pendingTimers, isEmpty);
      });
    });
  });

  test('the source ids of the grids held are reported as they come and '
      'go', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final reports = <Set<String>>[];
      final source = tiles(fake, lattice: twoPlaces, onSources: reports.add);
      expect(reports, isEmpty);
      fake.answer(home, cached(home));
      async.flushMicrotasks();
      expect(reports, [
        {'test'},
      ]);
      grow(source, async);
      fake.answer(
        square(0),
        SeaSquareAnswer(
          grid(
            south: square(0).lat,
            west: square(0).lon,
            depth: (_, _) => 12,
            sourceId: 'gmrt',
          ),
          settled: true,
        ),
      );
      async.flushMicrotasks();
      expect(reports.last, {'test', 'gmrt'});
      // The camera leaves that square.
      source.lookAt(longitude: 20.0, latitude: 11.0, rangeMeters: 20000);
      async.elapse(const Duration(milliseconds: 250));
      expect(reports.last, {'test'});
      final count = reports.length;
      source.close();
      expect(reports.length, count + 1);
      expect(reports.last, isEmpty);
    });
  });

  test('a source says it is loading while a square or a patch is on its '
      'way', () {
    fakeAsync((async) {
      final fake = FakeSquares(), patches = FakePatches();
      final source = tiles(fake, patches: patches);
      expect(source.loading, isTrue);
      fake.answer(home, cached(home));
      async.flushMicrotasks();
      expect(source.loading, isFalse);
      grow(source, async);
      expect(source.loading, isTrue, reason: 'a lattice square');
      fake.answer(square(0), cached(square(0)));
      async.flushMicrotasks();
      expect(source.loading, isFalse);
      lookClose(source, async);
      expect(patches.asked, [fineStage]);
      expect(source.loading, isTrue, reason: 'a patch');
      source.close();
      expect(source.loading, isFalse);
    });
  });
}
