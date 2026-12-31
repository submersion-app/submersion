import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/terrain/sea/sea_grid.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_squares.dart';

import 'sea_fixtures.dart';

SeaSquares squares(
  FakeSquares fake, {
  int count = 16,
  SeaLattice? lattice,
  SeaCell? start,
  void Function()? onChanged,
}) => SeaSquares(
  home: home,
  start: start,
  load: fake.load,
  lattice: lattice ?? (_, _) => [for (var i = 0; i < count; i++) square(i)],
  settle: const Duration(milliseconds: 250),
  maxInFlight: 4,
  onChanged: onChanged,
);

/// Looks at latitude 10, then 1.1 km north of it, and rests.
void grow(SeaSquares s, FakeAsync async) {
  s
    ..lookAt(latitude: 10.0, longitude: 20.0)
    ..lookAt(latitude: 10.01, longitude: 20.0);
  async.elapse(const Duration(milliseconds: 250));
}

void main() {
  test('opening asks for the place\'s own square and nothing else', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final s = squares(fake);
      async.elapse(const Duration(minutes: 1));
      expect(fake.asked, [home]);
      expect(s.homeState, SeaHomeState.pending);
      s.close();
    });
  });

  test('the first frames of a view ask for nothing more', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final s = squares(fake)
        ..lookAt(latitude: 10.0, longitude: 20.0)
        ..lookAt(latitude: 10.0001, longitude: 20.0)
        ..lookAt(latitude: 10.002, longitude: 20.0);
      async.elapse(const Duration(seconds: 10));
      expect(fake.asked, [home]);
      s.close();
    });
  });

  test('where the view opens is known: one report far from there is a '
      'move, and one near it is none', () {
    // A view reports only once the diver has steered, and one step can
    // carry the camera a long way in a single frame.
    fakeAsync((async) {
      final fake = FakeSquares();
      final s = squares(fake, count: 1, start: (lat: 10.0, lon: 20.0))
        ..lookAt(latitude: 10.002, longitude: 20.0);
      async.elapse(const Duration(seconds: 10));
      expect(fake.asked, [home], reason: '220 m is no move');
      s.lookAt(latitude: 10.01, longitude: 20.0);
      async.elapse(const Duration(milliseconds: 250));
      expect(fake.asked, [home, square(0)]);
      s.close();
    });
  });

  test('a move and a rest bring the squares around, four at a time', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final s = squares(fake)
        ..lookAt(latitude: 10.0, longitude: 20.0)
        ..lookAt(latitude: 10.01, longitude: 20.0);
      async.elapse(const Duration(milliseconds: 249));
      expect(fake.asked.length, 1);
      async.elapse(const Duration(milliseconds: 1));
      // The own square still counts as loading.
      expect(fake.asked, [home, square(0), square(1), square(2)]);
      expect(fake.inFlight, 4);
      fake.answer(home, cached(home));
      async.flushMicrotasks();
      expect(fake.asked.last, square(3));
      expect(fake.inFlight, 4);
      fake.answerAll(async, cached);
      expect(fake.asked.length, 17);
      expect(s.held.length, 17);
      expect(s.held.first.kind, SeaGridKind.place);
      expect(
        s.held.skip(1).every((g) => g.kind == SeaGridKind.lattice),
        isTrue,
      );
      s.close();
    });
  });

  test('a camera still moving waits for its rest', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final s = squares(fake)..lookAt(latitude: 10.0, longitude: 20.0);
      for (var i = 0; i < 5; i++) {
        s.lookAt(latitude: 10.01 + i * 0.01, longitude: 20.0);
        async.elapse(const Duration(milliseconds: 200));
        expect(fake.asked.length, 1);
      }
      async.elapse(const Duration(milliseconds: 50));
      expect(fake.asked.length, greaterThan(1));
      s.close();
    });
  });

  test('a camera back where it was asks for nothing', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final s = squares(fake)
        ..lookAt(latitude: 10.0, longitude: 20.0)
        ..lookAt(latitude: 10.01, longitude: 20.0);
      async.elapse(const Duration(milliseconds: 100));
      s.lookAt(latitude: 10.0001, longitude: 20.0);
      async.elapse(const Duration(seconds: 10));
      expect(fake.asked, [home]);
      s.close();
    });
  });

  test('a square is asked for once while its answer is held', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final s = squares(fake, count: 2);
      grow(s, async);
      fake.answerAll(async, cached);
      expect(fake.asked.length, 3);
      s.lookAt(latitude: 10.02, longitude: 20.0);
      async.elapse(const Duration(seconds: 1));
      expect(fake.asked.length, 3);
      expect(s.held.length, 3);
      s.close();
    });
  });

  test('the own square is not asked for again as a lattice square', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final s = squares(fake, lattice: (_, _) => [home, square(0)]);
      grow(s, async);
      fake.answerAll(async, cached);
      expect(fake.asked, [home, square(0)]);
      expect(s.held.map((g) => g.kind), [
        SeaGridKind.place,
        SeaGridKind.lattice,
      ]);
      s.close();
    });
  });

  test('no water here is remembered for the life of the view', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final s = squares(fake, lattice: twoPlaces);
      grow(s, async);
      fake
        ..answer(home, cached(home))
        ..answer(square(0), dry);
      async.flushMicrotasks();
      s.lookAt(latitude: 11.0, longitude: 20.0);
      async.elapse(const Duration(milliseconds: 250));
      fake.answerAll(async, cached);
      s.lookAt(latitude: 10.01, longitude: 20.0);
      async.elapse(const Duration(minutes: 5));
      expect(fake.timesAsked(square(0)), 1);
      expect(fake.timesAsked(square(5)), 1);
      s.close();
    });
  });

  test('a square the camera left is let go, and read again when it comes '
      'back', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final s = squares(fake, lattice: twoPlaces);
      grow(s, async);
      fake.answerAll(async, cached);
      expect(s.takeChanged(), [boxOf(home), boxOf(square(0))]);
      expect(s.takeChanged(), isEmpty);

      s.lookAt(latitude: 11.0, longitude: 20.0);
      async.elapse(const Duration(milliseconds: 250));
      expect(s.held.map((g) => g.footprint), [boxOf(home)]);
      expect(s.takeChanged(), [boxOf(square(0))]);
      fake.answerAll(async, cached);
      expect(s.held.map((g) => g.footprint), [boxOf(home), boxOf(square(5))]);

      s.lookAt(latitude: 10.01, longitude: 20.0);
      async.elapse(const Duration(milliseconds: 250));
      expect(fake.timesAsked(square(0)), 2);
      s.close();
    });
  });

  test('a provisional grid is let go like any other', () {
    // The loader remembers it (see seaSquareLoader), so asking again costs
    // the bathymetry services nothing, and a long flight keeps no pile of
    // grids.
    fakeAsync((async) {
      final fake = FakeSquares();
      final s = squares(fake, lattice: twoPlaces);
      grow(s, async);
      fake
        ..answer(home, cached(home))
        ..answer(square(0), provisional(square(0)));
      async.flushMicrotasks();
      expect(s.held.length, 2);

      s.lookAt(latitude: 11.0, longitude: 20.0);
      async.elapse(const Duration(milliseconds: 250));
      fake.answerAll(async, cached);
      expect(s.held.map((g) => g.footprint), isNot(contains(boxOf(square(0)))));

      s.lookAt(latitude: 10.01, longitude: 20.0);
      async.elapse(const Duration(milliseconds: 250));
      expect(fake.timesAsked(square(0)), 2);
      s.close();
    });
  });

  test('a look point that is no number is passed over', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final s = squares(fake)
        ..lookAt(latitude: 10.0, longitude: 20.0)
        ..lookAt(latitude: double.nan, longitude: 20.0)
        ..lookAt(latitude: 10.0, longitude: double.infinity);
      async.elapse(const Duration(seconds: 10));
      expect(fake.asked, [home]);
      expect(async.pendingTimers, isEmpty);
      s.close();
    });
  });

  test('every answer for the own square is news, a grid or not', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      var changes = 0;
      final s = squares(fake, onChanged: () => changes++);
      fake.answer(home, failure);
      async.flushMicrotasks();
      expect(changes, 1);
      async.elapse(const Duration(seconds: 1));
      fake.answer(home, dry);
      async.flushMicrotasks();
      expect(changes, 2);
      expect(s.homeState, SeaHomeState.dry);
      s.close();
    });
  });

  test('an answer without a grid is news only once nothing a view shows as '
      'loading is left', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      var changes = 0;
      final s = squares(fake, count: 2, onChanged: () => changes++);
      fake.answer(home, cached(home));
      async.flushMicrotasks();
      grow(s, async);
      expect(s.loading, isTrue);
      final before = changes;
      fake.answer(square(0), failure);
      async.flushMicrotasks();
      // The other square is still on its way: the view goes on showing so.
      expect(changes, before);
      expect(s.loading, isTrue);
      fake.answer(square(1), dry);
      async.flushMicrotasks();
      expect(changes, before + 1);
      expect(s.loading, isFalse);
      s.close();
    });
  });

  test('a retry after a failure goes unannounced, so a view at rest is not '
      'woken for a square that fails again', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      var changes = 0;
      final s = squares(fake, count: 1, onChanged: () => changes++);
      fake.answer(home, cached(home));
      async.flushMicrotasks();
      grow(s, async);
      fake.answer(square(0), failure);
      async.flushMicrotasks();
      final before = changes;
      for (final wait in [1, 2, 4]) {
        async.elapse(Duration(seconds: wait));
        expect(fake.inFlight, 1, reason: 'asked again after $wait s');
        expect(s.loading, isFalse, reason: 'a retry is not shown');
        fake.answer(square(0), failure);
        async.flushMicrotasks();
        expect(changes, before, reason: 'no news after $wait s');
      }
      // The grid a retry brings in the end is news.
      async.elapse(const Duration(seconds: 8));
      fake.answer(square(0), cached(square(0)));
      async.flushMicrotasks();
      expect(changes, before + 1);
      s.close();
    });
  });

  test('while the own square is being asked for, there is an answer to '
      'wait for', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final s = squares(fake);
      var answers = 0;
      s.homeAsking!.then((_) => answers++);
      fake.answer(home, failure);
      async.flushMicrotasks();
      expect(answers, 1);
      expect(s.homeAsking, isNull, reason: 'waiting out its back-off');
      async.elapse(const Duration(seconds: 1));
      s.homeAsking!.then((_) => answers++);
      fake.answer(home, cached(home));
      async.flushMicrotasks();
      expect(answers, 2);
      expect(s.homeAsking, isNull);
      s.close();
    });
  });

  test('a square without a definite answer is asked again after 1, 2, 4 '
      '... 60 seconds', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final s = squares(fake);
      for (var i = 0; i < 8; i++) {
        fake.answer(home, failure);
        async.flushMicrotasks();
        expect(s.homeState, SeaHomeState.failed);
        expect(fake.inFlight, 0, reason: 'not asked again at once');
        async.elapse(const Duration(seconds: 61));
      }
      // Each round answers, then lets 61 s pass: the next request comes
      // within them, after the back-off.
      final waits = <int>[];
      var answeredAt = fake.askedAt.first;
      for (var i = 1; i < fake.askedAt.length; i++) {
        waits.add(fake.askedAt[i].difference(answeredAt).inSeconds);
        answeredAt = answeredAt.add(const Duration(seconds: 61));
      }
      expect(waits, [1, 2, 4, 8, 16, 32, 60, 60]);
      expect(fake.asked.every((c) => c == home), isTrue);
      s.close();
    });
  });

  test('the next retry is the earliest of those waiting, whatever their '
      'order', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final s = squares(fake, count: 2);
      fake.answer(home, cached(home));
      async.flushMicrotasks();
      grow(s, async);
      // The further square fails first, the nearer half a second later:
      // the one to ask again first is the later of the two in the list.
      fake.answer(square(1), failure);
      async.flushMicrotasks();
      async.elapse(const Duration(milliseconds: 500));
      fake.answer(square(0), failure);
      async.flushMicrotasks();
      async.elapse(const Duration(milliseconds: 499));
      expect(fake.inFlight, 0);
      async.elapse(const Duration(milliseconds: 1));
      expect(fake.asked.last, square(1), reason: 'a second after it failed');
      expect(fake.inFlight, 1);
      async.elapse(const Duration(milliseconds: 500));
      expect(fake.asked.last, square(0), reason: 'a second after it failed');
      expect(fake.inFlight, 2);
      s.close();
    });
  });

  test('a square that answers after failing starts its count afresh', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final s = squares(fake);
      fake.answer(home, failure);
      async
        ..flushMicrotasks()
        ..elapse(const Duration(seconds: 1));
      expect(fake.asked.length, 2);
      fake.answer(home, cached(home));
      async.flushMicrotasks();
      expect(s.homeState, SeaHomeState.held);
      async.elapse(const Duration(minutes: 5));
      expect(fake.asked.length, 2);
      s.close();
    });
  });

  test('the own square answers once for everyone waiting', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      var changes = 0, answered = false;
      final s = squares(fake, onChanged: () => changes++);
      s.homeAnswered.then((_) => answered = true);
      async.flushMicrotasks();
      expect(s.homeState, SeaHomeState.pending);
      expect(answered, isFalse);
      fake.answer(home, cached(home));
      async.flushMicrotasks();
      expect(s.homeState, SeaHomeState.held);
      expect(answered, isTrue);
      expect(s.takeChanged(), [
        SeaGrid(gridAt(home), SeaGridKind.place).footprint,
      ]);
      expect(changes, 1);
      s.close();
    });
  });

  test('a place without water holds nothing', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      var answered = false;
      final s = squares(fake);
      s.homeAnswered.then((_) => answered = true);
      fake.answer(home, dry);
      async.flushMicrotasks();
      expect(s.homeState, SeaHomeState.dry);
      expect(answered, isTrue);
      expect(s.held, isEmpty);
      async.elapse(const Duration(minutes: 5));
      expect(fake.asked, [home]);
      s.close();
    });
  });

  test('a loader that throws counts as no definite answer', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      final s = squares(fake);
      fake.fail(home);
      async.flushMicrotasks();
      expect(s.homeState, SeaHomeState.failed);
      async.elapse(const Duration(seconds: 1));
      expect(fake.asked, [home, home]);
      s.close();
    });
  });

  test('a closed view asks for nothing and takes no late answer', () {
    fakeAsync((async) {
      final fake = FakeSquares();
      var changes = 0, answered = false;
      final s = squares(fake, onChanged: () => changes++);
      s.homeAnswered.then((_) => answered = true);
      grow(s, async);
      final asked = fake.asked.length;
      s
        ..lookAt(latitude: 10.05, longitude: 20.0) // a settle timer is waiting
        ..close();
      fake.answerAll(async, cached);
      s.lookAt(latitude: 12.0, longitude: 20.0);
      async.elapse(const Duration(minutes: 5));
      expect(s.held, isEmpty);
      expect(s.takeChanged(), isEmpty);
      expect(changes, 0);
      expect(fake.asked.length, asked);
      expect(async.pendingTimers, isEmpty);
      expect(answered, isTrue);
      expect(s.homeAsking, isNull);
    });
  });
}
