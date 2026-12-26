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
    Set<TileId> withData = const {},
  }) => firstViewState(
    anyDrawn: drawn,
    roots: roots,
    wanted: wanted,
    answered: answered.contains,
    isBlank: (id) => !withData.contains(id),
    failures: (id) => failures[id] ?? 0,
  );

  test('loading until something is drawn', () {
    expect(state(), FirstViewState.loading);
  });

  test('drawn once any tile shows', () {
    expect(state(drawn: true), FirstViewState.drawn);
  });

  test('empty once every root has answered without data', () {
    expect(state(answered: roots.toSet()), FirstViewState.empty);
  });

  test('not empty when a tile has data that is not drawn (yet)', () {
    expect(
      state(answered: roots.toSet(), withData: {roots.last}),
      FirstViewState.drawn,
    );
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

    test('empty once the finer ones answered without data too', () {
      expect(state(answered: wanted, wanted: wanted), FirstViewState.empty);
    });
  });
}
