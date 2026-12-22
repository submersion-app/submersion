import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/terrain/first_view.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

void main() {
  const roots = [TileId(10, 535, 357), TileId(10, 536, 357)];

  FirstViewState state({
    bool drawn = false,
    Set<TileId> answered = const {},
    Set<TileId> wanted = const {},
    Map<TileId, int> failures = const {},
  }) => firstViewState(
    anyDrawn: drawn,
    roots: roots,
    wanted: wanted,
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

  group('roots answered with nothing to draw', () {
    const finer = [TileId(11, 1070, 714), TileId(11, 1071, 714)];
    final wanted = {...roots, ...finer};

    test('still loading while finer tiles are on their way', () {
      expect(
        state(answered: roots.toSet(), wanted: wanted),
        FirstViewState.loading,
      );
      expect(
        state(
          answered: roots.toSet(),
          wanted: wanted,
          failures: {finer.first: 3},
        ),
        FirstViewState.loading,
      );
    });

    test('stalled once every finer tile keeps failing', () {
      expect(
        state(
          answered: roots.toSet(),
          wanted: wanted,
          failures: {for (final id in finer) id: 2},
        ),
        FirstViewState.stalled,
      );
    });

    test('drawn once the finer ones answered too', () {
      expect(state(answered: wanted, wanted: wanted), FirstViewState.drawn);
    });
  });
}
