import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_rebuilds.dart';

const a = TileId(13, 1, 1), b = TileId(13, 2, 1);

void main() {
  test('a tile fetched after its data changed is up to date again', () {
    final r = TileRebuilds();
    expect(r.any, isFalse);
    r.mark([a]);
    expect(r.isStale(a), isTrue);
    expect(r.isStale(b), isFalse);
    expect(r.any, isTrue);
    r.landed(a, r.asked);
    expect(r.isStale(a), isFalse);
    expect(r.any, isFalse);
  });

  test('a tile fetched before its data changed is built once more', () {
    final r = TileRebuilds();
    final before = r.asked;
    r.mark([a]);
    r.landed(a, before);
    expect(r.isStale(a), isTrue);
    r.landed(a, r.asked);
    expect(r.isStale(a), isFalse);
  });

  test('a second change during the rebuild keeps the tile out of date', () {
    final r = TileRebuilds()..mark([a]);
    final first = r.asked;
    r.mark([a]);
    r.landed(a, first);
    expect(r.isStale(a), isTrue);
  });

  test('a tile that was never out of date lands as it is', () {
    final r = TileRebuilds()..mark([a]);
    r.landed(b, r.asked);
    expect(r.isStale(b), isFalse);
    expect(r.isStale(a), isTrue);
  });

  test('a tile no longer held is forgotten', () {
    final r = TileRebuilds()..mark([a]);
    expect(r.forget(a), isTrue);
    expect(r.forget(a), isFalse);
    expect(r.isStale(a), isFalse);
  });
}
