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

  test('a sparse tile draws nothing but lets a close camera look finer', () {
    // A pond too small for the root's mesh: the root has data, just none
    // that a mesh at that level catches, so its children must be asked for.
    final s = selector();
    final r = s.roots.first;
    final close = pick(s, const Vec3(0, 20, 0), {r: TileState.sparse});
    expect(close.render, isEmpty);
    expect(close.load, containsAll(r.children));

    final loaded = {
      r: TileState.sparse,
      for (final c in r.children) c: TileState.loaded,
    };
    final sel = pick(s, const Vec3(0, 20, 0), loaded);
    expect(sel.render, isNot(contains(r)));
    expect(sel.render, isNotEmpty);
  });

  test('a sparse tile at the finest level does not hold back the tiles '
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
    known[finest] = TileState.sparse;
    final after = pick(s, eye, known).render;
    expect(after, isNot(contains(parent)));
    expect(
      after,
      containsAll(parent.children.where((child) => child != finest)),
    );
  });

  test('a far sparse tile draws nothing and asks for no children', () {
    final s = selector();
    final r = s.roots.first;
    final sel = pick(s, const Vec3(0, 1e7, 0), {r: TileState.sparse});
    expect(sel.render, isEmpty);
    expect(sel.load, {r});
  });

  test('a sparse root is unreachable only once its finer tiles are', () {
    final s = selector();
    final r = s.roots.first;
    final kids = r.children;
    TileState Function(TileId) states(Map<TileId, TileState> known) =>
        (id) => known[id] ?? TileState.absent;
    // Its children are still to come: a pond may show up in one of them.
    expect(s.unreachable(states({r: TileState.sparse}), (_) => false), isFalse);
    // All of them without data, or failing.
    final gone = {
      r: TileState.sparse,
      for (final c in kids) c: TileState.empty,
    };
    expect(s.unreachable(states(gone), (_) => false), isTrue);
    final one = {...gone, kids.first: TileState.absent};
    expect(s.unreachable(states(one), (_) => false), isFalse);
    expect(s.unreachable(states(one), (id) => id == kids.first), isTrue);
    // One child that draws is terrain.
    final drawn = {...gone, kids.first: TileState.loaded};
    expect(s.unreachable(states(drawn), (_) => false), isFalse);
    // Sparse down to the finest level: nothing finer can come.
    final finest = TerrainLodSelector(
      frame: LocalFrame(8.3, 47.0),
      roots: [r],
      maxZoom: r.z,
    );
    if (finest.detailZoom == r.z) {
      expect(
        finest.unreachable(states({r: TileState.sparse}), (_) => false),
        isTrue,
      );
    }
  });

  test('the terrain is unreachable only when every root is out of reach', () {
    final frame = LocalFrame(8.3, 47.0);
    final (a, _, _) = frame.tileAt(0, 0, 10);
    final b = TileId(a.z, a.x + 1, a.y);
    final s = TerrainLodSelector(frame: frame, roots: [a, b], maxZoom: 17);
    TileState absent(TileId _) => TileState.absent;
    // Not asked for yet: nothing is known to fail.
    expect(s.unreachable(absent, (_) => false), isFalse);
    // One root failing still leaves the other to draw.
    expect(s.unreachable(absent, (id) => id == a), isFalse);
    // Both failing: nothing can be drawn.
    expect(s.unreachable(absent, (_) => true), isTrue);
    // A root without data counts as covered, so the other decides.
    TileState aEmpty(TileId id) => id == a ? TileState.empty : TileState.absent;
    expect(s.unreachable(aEmpty, (id) => id == b), isTrue);
    TileState bLoaded(TileId id) =>
        id == b ? TileState.loaded : TileState.absent;
    expect(s.unreachable(bLoaded, (id) => id == a), isFalse);
  });
}
