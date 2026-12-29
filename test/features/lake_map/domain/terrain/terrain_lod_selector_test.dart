import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/terrain/terrain_lod_selector.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

const root = TileId(10, 534, 358);

TerrainLodSelector selector({int maxLive = 500, double pixelError = 1}) {
  final frame = LocalFrame(8.3, 47.0);
  final (id, _, _) = frame.tileAt(0, 0, 10);
  return TerrainLodSelector(
    frame: frame,
    roots: [id],
    maxZoom: 17,
    maxLive: maxLive,
    pixelError: pixelError,
  );
}

LodSelection pick(
  TerrainLodSelector s,
  Vec3 eye,
  Map<TileId, TileState> known,
) => s.select(
  eye: eye,
  viewportHeight: 1000,
  fovY: 1.0,
  stateOf: (id) => known[id] ?? TileState.absent,
);

void main() {
  test('the water surface lives within the archive zoom range', () {
    TerrainLodSelector at(int rootZoom, int maxZoom) => TerrainLodSelector(
      frame: LocalFrame(8.3, 47.0),
      roots: [TileId(rootZoom, 0, 0)],
      maxZoom: maxZoom,
    );
    expect(at(10, 17).waterZoom, 14);
    expect(at(10, 12).waterZoom, 12);
    // A small lake whose archive starts finer than zoom 14: its root tiles
    // carry the surface, or it would have none.
    expect(at(15, 18).waterZoom, 15);
  });

  test('only the root is wanted before anything is loaded', () {
    final s = selector();
    final sel = pick(s, const Vec3(0, 3000, 0), {});
    expect(sel.render, isEmpty);
    expect(sel.load, contains(s.roots.first));
    // The root is far enough that it does not subdivide at 3 km.
    final missing = s.missing(
      sel,
      const Vec3(0, 3000, 0),
      (_) => TileState.absent,
    );
    expect(missing.first, s.roots.first);
  });

  test('a loaded root is drawn while a close camera wants children', () {
    final s = selector();
    final known = {s.roots.first: TileState.loaded};
    final sel = pick(s, const Vec3(0, 50, 0), known);
    expect(sel.render, [s.roots.first]); // stand-in until the children load
    expect(sel.load.length, greaterThan(1));
    expect(sel.load.any((t) => t.z > s.roots.first.z), isTrue);
  });

  test('children replace the parent only once all four are loaded', () {
    final s = selector(maxLive: 100000);
    const eye = Vec3(0, 2000, 0);
    var known = <TileId, TileState>{s.roots.first: TileState.loaded};
    final first = pick(s, eye, known);
    final kids = s.roots.first.children;
    expect(first.load.containsAll(kids), isTrue);
    known = {...known, for (final k in kids.take(3)) k: TileState.loaded};
    expect(pick(s, eye, known).render, [s.roots.first]);
    known[kids.last] = TileState.loaded;
    expect(pick(s, eye, known).render, unorderedEquals(kids));
  });

  test('a render set never holds a tile and one of its ancestors', () {
    final s = selector(maxLive: 100000);
    final known = <TileId, TileState>{};
    // Load everything the selection asks for, a few rounds, camera low.
    const eye = Vec3(0, 40, 0);
    for (var round = 0; round < 12; round++) {
      final sel = pick(s, eye, known);
      for (final id in sel.load) {
        known[id] = TileState.loaded;
      }
    }
    final sel = pick(s, eye, known);
    for (final a in sel.render) {
      for (final b in sel.render) {
        if (a == b || b.z <= a.z) continue;
        final up = TileId(a.z, b.x >> (b.z - a.z), b.y >> (b.z - a.z));
        expect(up == a, isFalse, reason: '$a covers $b');
      }
    }
    expect(
      sel.render.map((t) => t.z).reduce((a, b) => a > b ? a : b),
      lessThanOrEqualTo(s.detailZoom),
    );
  });

  test('an empty tile is covered and not subdivided', () {
    final s = selector();
    final known = {s.roots.first: TileState.empty};
    final sel = pick(s, const Vec3(0, 20, 0), known);
    expect(sel.render, isEmpty);
    expect(sel.load, {s.roots.first});
  });

  test('a thin tile at the finest level does not hold back the tiles '
      'beside it', () {
    // A single data pixel at the shore: no mesh, and no finer level that
    // could ever bring one.
    final s = selector(maxLive: 100000);
    const eye = Vec3(0, 5, 0);
    final known = <TileId, TileState>{};
    LodSelection sel = pick(s, eye, known);
    for (var round = 0; round < 12; round++) {
      for (final id in sel.load) {
        known.putIfAbsent(id, () => TileState.loaded);
      }
      sel = pick(s, eye, known);
    }
    final finest = sel.render.firstWhere((t) => t.z == s.detailZoom);
    final parent = TileId(finest.z - 1, finest.x >> 1, finest.y >> 1);
    known[finest] = TileState.thin;
    final after = pick(s, eye, known).render;
    expect(after, isNot(contains(parent)));
    expect(
      after,
      containsAll(parent.children.where((child) => child != finest)),
    );
  });

  test('the error scale rises over budget and relaxes again', () {
    final s = selector(maxLive: 40);
    final known = <TileId, TileState>{};
    const eye = Vec3(0, 30, 0);
    final first = pick(s, eye, known);
    for (final id in first.load) {
      known[id] = TileState.loaded;
    }
    var limitedAt = 1.0;
    for (var i = 0; i < 60; i++) {
      final sel = pick(s, eye, known);
      for (final id in sel.load) {
        known[id] = TileState.loaded;
      }
      limitedAt = s.errorScale;
    }
    expect(limitedAt, greaterThan(1.0));
    // A bigger budget lets it relax back to the asked-for error.
    s.maxLive = 100000;
    LodSelection? sel;
    for (var i = 0; i < 400; i++) {
      sel = pick(s, eye, known);
    }
    expect(s.errorScale, 1.0);
    expect(sel!.limiting, isFalse);
  });

  test('the wanted set never exceeds the live budget, not even once', () {
    // The camera of the test above: uncapped it wants thousands of tiles on
    // the first call, and still more than the budget at the largest error
    // scale, so the renderer would fetch and keep them all.
    final s = selector(maxLive: 40);
    const eye = Vec3(0, 30, 0);
    final known = <TileId, TileState>{};
    for (var i = 0; i < 80; i++) {
      final sel = pick(s, eye, known);
      expect(sel.load.length, lessThanOrEqualTo(40), reason: 'call $i');
      expect(sel.limiting, isTrue);
      final missing = s.missing(
        sel,
        eye,
        (id) => known[id] ?? TileState.absent,
      );
      expect(missing.length, lessThanOrEqualTo(40));
      for (final id in sel.load) {
        known[id] = TileState.loaded;
      }
    }
  });

  test('a tight budget spends its detail under the camera', () {
    final s = selector(maxLive: 40);
    final sel = pick(s, const Vec3(0, 30, 0), {});
    final deepest = sel.load.map((t) => t.z).reduce((a, b) => a > b ? a : b);
    expect(deepest, greaterThan(s.roots.first.z + 2));
    final (underEye, _, _) = s.frame.tileAt(0, 0, deepest);
    expect(sel.load, contains(underEye));
  });

  test('a camera close above high shore ground gets detail there', () {
    // 50 m above ground that lies 1000 m above the lake: measured to the
    // water, the ground under the camera counted as 1050 m away.
    const eye = Vec3(0, 1050, 0);
    final overWater = pick(selector(maxLive: 100000, pixelError: 8), eye, {});
    final s = selector(maxLive: 100000, pixelError: 8);
    // Only the root has a range: its descendants take it.
    final overCliff = s.select(
      eye: eye,
      viewportHeight: 1000,
      fovY: 1.0,
      stateOf: (_) => TileState.absent,
      heightsOf: (t) => t == s.roots.first ? (min: 990.0, max: 1000.0) : null,
    );
    expect(overCliff.load.length, greaterThan(overWater.load.length * 2));
  });

  test('virtual levels are cut from the finest archive tile', () {
    final s = selector();
    const real = TileId(17, 1000, 2000);
    final same = s.sourceOf(real);
    expect(same.dz, 0);
    expect(same.archiveTile, real);

    final virtual = s.sourceOf(const TileId(19, 4003, 8002));
    expect(virtual.archiveTile, const TileId(17, 1000, 2000));
    expect(virtual.dz, 2);
    expect(virtual.fx, 3);
    expect(virtual.fy, 2);
    expect(s.detailZoom, 19);
  });

  test('missing tiles come coarse first, then nearest', () {
    final s = selector();
    final sel = LodSelection(
      load: {
        const TileId(12, 5, 5),
        const TileId(11, 3, 3),
        const TileId(12, 4, 4),
      },
      render: const [],
      limiting: false,
    );
    final order = s.missing(sel, const Vec3(0, 10, 0), (_) => TileState.absent);
    expect(order.first.z, 11);
    expect(order.skip(1).every((t) => t.z == 12), isTrue);
    final none = s.missing(sel, const Vec3(0, 10, 0), (_) => TileState.loaded);
    expect(none, isEmpty);
  });

  test('ancestorShown looks up to the root only', () {
    final s = selector();
    final r = s.roots.first;
    final child = r.children.first;
    expect(s.ancestorShown(child, {r}), isTrue);
    expect(s.ancestorShown(child, {child}), isFalse);
    expect(s.ancestorShown(r, {r}), isFalse);
  });

  test('under water, detail follows the lake bed, not the surface', () {
    // 150 m deep, just above the bed, with the budget forcing a coarser
    // error: measured to the surface, the bed below looked 150 m away.
    const eye = Vec3(0, -150, 0);
    int finest(TerrainLodSelector s, [TileHeights? bed]) => s
        .select(
          eye: eye,
          viewportHeight: 1000,
          fovY: 1.0,
          stateOf: (_) => TileState.absent,
          heightsOf: (_) => bed,
        )
        .load
        .map((t) => t.z)
        .reduce((a, b) => a > b ? a : b);

    final s = selector(maxLive: 100000, pixelError: 20);
    expect(finest(s, (min: -155.0, max: -140.0)), s.detailZoom);
    expect(
      finest(selector(maxLive: 100000, pixelError: 20)),
      lessThan(s.detailZoom),
    );
  });

  group('a tile with data too thin to draw', () {
    const eye = Vec3(0, 2000, 0);

    test('keeps its drawable children on screen while one is missing', () {
      final s = selector(maxLive: 100000);
      final root = s.roots.first;
      final kids = root.children;
      final sel = pick(s, eye, {
        root: TileState.thin,
        for (final k in kids.take(3)) k: TileState.loaded,
      });
      expect(sel.load.containsAll(kids), isTrue);
      expect(sel.render, unorderedEquals(kids.take(3)));
    });

    test('is never drawn itself', () {
      final s = selector();
      final root = s.roots.first;
      expect(pick(s, eye, {root: TileState.thin}).render, isEmpty);
      // Too far to subdivide: nothing to show, and nothing more to load.
      final far = pick(s, const Vec3(0, 5000000, 0), {root: TileState.thin});
      expect(far.render, isEmpty);
      expect(far.load, {root});
    });

    test('does not hold back its siblings when nothing finer is wanted', () {
      final s = selector(maxLive: 5); // the budget allows one split
      final root = s.roots.first;
      final kids = root.children;
      final sel = pick(s, eye, {
        root: TileState.loaded,
        kids.first: TileState.thin,
        for (final k in kids.skip(1)) k: TileState.loaded,
      });
      expect(sel.render, unorderedEquals(kids.skip(1)));
    });
  });

  test('roots that come and go change what is wanted', () {
    final s = selector();
    final first = s.roots.first;
    final east = TileId(first.z, first.x + 1, first.y);
    s.roots = [first, east];
    var sel = pick(s, const Vec3(0, 3000, 0), {});
    expect(sel.load, containsAll([first, east]));
    s.roots = [east];
    sel = pick(s, const Vec3(0, 3000, 0), {
      first: TileState.loaded,
      east: TileState.loaded,
    });
    expect(sel.load, isNot(contains(first)));
    expect(sel.render, isNot(contains(first)));
    expect(sel.render, contains(east));
  });

  test('roots must exist and share one zoom', () {
    final s = selector();
    expect(() => s.roots = const [], throwsArgumentError);
    expect(
      () => s.roots = const [TileId(10, 1, 1), TileId(11, 2, 2)],
      throwsArgumentError,
    );
    expect(
      () => TerrainLodSelector(
        frame: LocalFrame(8.3, 47.0),
        roots: const [],
        maxZoom: 17,
      ),
      throwsArgumentError,
    );
  });

  test('a tile that would show no more when split is not split', () {
    final s = selector();
    final root = s.roots.first;
    const eye = Vec3(0, 200, 0);
    final open = s.select(
      eye: eye,
      viewportHeight: 1000,
      fovY: 1.0,
      stateOf: (_) => TileState.loaded,
    );
    expect(open.load.any((t) => t.z > root.z + 1), isTrue);
    final held = s.select(
      eye: eye,
      viewportHeight: 1000,
      fovY: 1.0,
      stateOf: (_) => TileState.loaded,
      refines: (id) => id.z < root.z + 1,
    );
    expect(held.load.every((t) => t.z <= root.z + 1), isTrue);
    expect(held.load.any((t) => t.z == root.z + 1), isTrue);
    expect(held.render, isNotEmpty);
    expect(held.render.every((t) => t.z == root.z + 1), isTrue);
  });
  group('splitting for the map picture', () {
    // The eye stands over the middle of the root, [height] above it.
    LodSelection over(
      TerrainLodSelector s,
      double height, {
      bool Function(TileId id)? refines,
      bool Function(TileId id)? drapes,
    }) {
      final (x0, z0) = s.frame.tileNorthWest(s.roots.first);
      final size = s.frame.tileGroundSize(s.roots.first.z);
      return s.select(
        eye: Vec3(x0 + size / 2, height, z0 - size / 2),
        viewportHeight: 1000,
        fovY: 1.0,
        stateOf: (_) => TileState.loaded,
        refines: refines,
        drapes: drapes,
      );
    }

    test('a tile with nothing finer to show splits for its picture', () {
      final s = selector();
      final root = s.roots.first;
      final flat = over(s, 200, refines: (_) => false);
      expect(flat.load, {root}, reason: 'no picture, nothing to gain');
      final draped = over(s, 200, refines: (_) => false, drapes: (_) => true);
      expect(draped.load.any((t) => t.z > root.z + 2), isTrue);
      expect(draped.render.any((t) => t.z > root.z + 2), isTrue);
    });

    test('it waits until the picture is stretched as far as it may be', () {
      const most = kMapPicturePixels * kMapPictureStretch;
      final s = selector();
      final root = s.roots.first;
      final size = s.frame.tileGroundSize(root.z);
      // A metre at distance d covers halfViewport / (d * tanHalf) pixels.
      double heightFor(double pixels) => size * 500 / (pixels * math.tan(0.5));
      final far = over(
        s,
        heightFor(most * 0.9),
        refines: (_) => false,
        drapes: (_) => true,
      );
      expect(far.load, {root}, reason: 'the picture may stretch further');
      final near = over(
        s,
        heightFor(most * 1.1),
        refines: (_) => false,
        drapes: (_) => true,
      );
      expect(near.load.length, 5, reason: 'the root and its children');
    });

    test('it asks for far fewer tiles than the shape of the ground does', () {
      final shaped = over(selector(maxLive: 100000), 200);
      final draped = over(
        selector(maxLive: 100000),
        200,
        refines: (_) => false,
        drapes: (_) => true,
      );
      expect(draped.load.length, lessThan(shaped.load.length ~/ 4));
    });

    test('it stops where the map has no finer picture', () {
      final s = selector();
      final root = s.roots.first;
      final picked = over(
        s,
        200,
        refines: (_) => false,
        drapes: (id) => id.z < root.z + 2,
      );
      expect(picked.load.every((t) => t.z <= root.z + 2), isTrue);
      expect(picked.load.any((t) => t.z == root.z + 2), isTrue);
    });

    test('a tile split for its shape is split as before', () {
      final plain = over(selector(), 200);
      final draped = over(selector(), 200, drapes: (_) => true);
      expect(draped.load, plain.load);
      expect(draped.render, plain.render);
    });

    test('the budget loosens it like any other split', () {
      final s = selector()..errorScale = 4;
      final root = s.roots.first;
      final size = s.frame.tileGroundSize(root.z);
      final height =
          size *
          500 /
          (kMapPicturePixels * kMapPictureStretch * 2 * math.tan(0.5));
      final picked = over(
        s,
        height,
        refines: (_) => false,
        drapes: (_) => true,
      );
      expect(picked.load, {root}, reason: 'twice the limit, a scale of 4');
    });
  });
}
