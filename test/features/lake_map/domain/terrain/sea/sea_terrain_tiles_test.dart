import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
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

SeaTerrainTiles tiles(FakeSquares fake, {SeaLattice? lattice}) =>
    SeaTerrainTiles(
      home: home,
      homeBox: homeBox,
      rootZoom: 13,
      load: fake.load,
      lattice: lattice ?? (_, _) => [square(0)],
      settle: const Duration(milliseconds: 250),
      maxInFlight: 4,
    );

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
  async.flushMicrotasks();
  return out;
}

/// Looks at latitude 10, then 1.1 km north of it, and rests. The source
/// takes the longitude first.
void grow(SeaTerrainTiles source, FakeAsync async) {
  source
    ..lookAt(20.0, 10.0)
    ..lookAt(20.0, 10.01);
  async.elapse(const Duration(milliseconds: 250));
}

void main() {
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
      async.flushMicrotasks();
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
      async.flushMicrotasks();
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
      async.flushMicrotasks();
      expect(got.error, isStateError);
      // Asked again before the square's own retry: still a failure, and no
      // request of its own.
      expect(decode(source, id, async).error, isStateError);
      expect(fake.asked, [home]);
      // The retry brings the grid, and with it the tile.
      async.elapse(const Duration(seconds: 1));
      fake.answer(home, cached(home));
      async.flushMicrotasks();
      expect(decode(source, id, async).tile, isNotNull);
      expect(source.takeChanged(), hasLength(1));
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
      async.flushMicrotasks();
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

      source.lookAt(20.0, 11.0);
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
}
