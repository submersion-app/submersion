import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/terrain/first_view.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

void main() {
  const roots = [TileId(10, 535, 357), TileId(10, 536, 357)];

  FirstViewState state({
    bool drawn = false,
    Set<TileId> answered = const {},
    Map<TileId, int> failures = const {},
  }) => firstViewState(
    anyDrawn: drawn,
    roots: roots,
    answered: answered.contains,
    failures: (id) => failures[id] ?? 0,
  );

  test('loading until something is drawn', () {
    expect(state(), FirstViewState.loading);
  });

  test('drawn once any tile shows', () {
    expect(state(drawn: true), FirstViewState.drawn);
  });

  test('drawn once every root has answered, even with nothing to draw', () {
    expect(state(answered: roots.toSet()), FirstViewState.drawn);
  });

  test('one failed attempt is still loading: a retry may succeed', () {
    expect(state(failures: {roots.first: 1}), FirstViewState.loading);
  });

  test('a root failing twice with nothing drawn has stalled', () {
    expect(state(failures: {roots.last: 2}), FirstViewState.stalled);
  });

  test('a view with terrain on screen never reports stalled', () {
    expect(
      state(drawn: true, failures: {roots.first: 5}),
      FirstViewState.drawn,
    );
  });
}
