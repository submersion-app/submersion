import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/terrain/sea/sea_grid.dart';

import 'sea_fixtures.dart';

void main() {
  test('a point between cell centres reads the depth between them', () {
    final g = SeaGrid(
      grid(south: 10, west: 20, depth: (r, c) => 10.0 * c),
      SeaGridKind.lattice,
    );
    expect(g.depthAt(10.005, 20.001), closeTo(10, 1e-3));
    expect(g.depthAt(10.005, 20.0015), closeTo(15, 1e-3));
    expect(g.sourceId, 'test');
  });

  test('outside the grid and on an unmeasured cell there is no depth', () {
    final g = SeaGrid(
      grid(south: 10, west: 20, depth: (r, c) => r == 5 && c == 5 ? null : 30),
      SeaGridKind.lattice,
    );
    expect(g.depthAt(9.99, 20.01).isNaN, isTrue);
    expect(g.depthAt(10.01, 20.05).isNaN, isTrue);
    expect(g.depthAt(10.005, 20.005).isNaN, isTrue);
  });

  test('beside a hole a point takes its nearest cell, never part of the '
      'hole', () {
    final g = SeaGrid(
      grid(south: 10, west: 20, depth: (r, c) => c == 5 ? null : 30),
      SeaGridKind.lattice,
    );
    // 0.3 of a cell east of column 4: nearer column 4 than the hole.
    expect(g.depthAt(10.005, 20.0043), 30);
    // 0.7 of a cell east of column 4: nearer the hole.
    expect(g.depthAt(10.005, 20.0047).isNaN, isTrue);
  });

  test('in the half cell beyond the outer centres it reads the outer '
      'cell', () {
    final g = SeaGrid(
      grid(south: 10, west: 20, depth: (r, c) => 10.0 + r),
      SeaGridKind.lattice,
    );
    expect(g.depthAt(9.9997, 20.01), 10);
    expect(g.depthAt(10.0393, 20.01), 49);
  });

  test('the footprint reaches half a cell beyond the outer cell centres', () {
    final g = SeaGrid(
      grid(south: 10, west: 20, depth: (_, _) => 1),
      SeaGridKind.place,
    );
    final f = g.footprint;
    expect(f.south, closeTo(9.9995, 1e-9));
    expect(f.west, closeTo(19.9995, 1e-9));
    expect(f.north, closeTo(10.0395, 1e-9));
    expect(f.east, closeTo(20.0395, 1e-9));
    expect(
      g.insetMeters(10.0195, 20.0195),
      closeTo(0.02 * 111320 * cos(10.0195 * pi / 180), 5),
    );
    expect(g.insetMeters(10.0005, 20.0195), closeTo(111.32, 1));
    expect(g.insetMeters(9.99, 20.0195), lessThan(0));
  });
}
