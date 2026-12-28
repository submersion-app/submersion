import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_grid.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_patches.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_squares.dart';

import 'sea_fixtures.dart';

const SeaCell place = (lat: 10.02, lon: 20.02);
const wide = SeaPatchStage(spanMeters: 6000, maxCells: 120);
const mid = SeaPatchStage(spanMeters: 4000, maxCells: 120);
const fine = SeaPatchStage(spanMeters: 1000, maxCells: 600);

/// The own square: cells of 0.001 degrees, about 110 m.
final own = SeaGrid(
  grid(south: 10.0, west: 20.0, depth: (_, _) => 30),
  SeaGridKind.place,
);

/// A grid centred on [place], [cells] a side, each [cellMeters] wide.
BathymetryGrid around(double cellMeters, int cells) {
  final cell = cellMeters / 111320;
  return grid(
    south: place.lat - cell * (cells - 1) / 2,
    west: place.lon - cell * (cells - 1) / 2,
    rows: cells,
    cols: cells,
    cell: cell,
    depth: (_, _) => 10,
  );
}

/// What a source with fine data gives for [stage]: a hundred cells a side.
BathymetryGrid patchOf(SeaPatchStage stage) =>
    around(stage.spanMeters / 100, 100);

SeaSquareAnswer sharp(SeaPatchStage stage) =>
    SeaSquareAnswer(patchOf(stage), settled: true);

SeaPatches patches(
  FakePatches fake, {
  SeaGrid? Function()? ownGrid,
  void Function()? onChanged,
}) => SeaPatches(
  place: place,
  stages: const [wide, mid, fine],
  load: fake.load,
  settle: const Duration(milliseconds: 250),
  ownGrid: ownGrid ?? () => own,
  sharpens: (sourceId) => sourceId == 'test',
  onChanged: onChanged,
);

void look(SeaPatches p, {double north = 0, required double range}) => p.lookAt(
  latitude: place.lat + north / 111320,
  longitude: place.lon,
  rangeMeters: range,
);

/// The diver steers over two frames, looks at the place from [range]
/// metres, and rests.
void steer(
  SeaPatches p,
  FakeAsync async, {
  double north = 0,
  required double range,
}) {
  look(p, north: north, range: range);
  look(p, north: north, range: range);
  async.elapse(const Duration(milliseconds: 250));
}

void main() {
  test('nothing is asked for before a report: opening costs nothing', () {
    fakeAsync((async) {
      final fake = FakePatches();
      final p = patches(fake);
      async.elapse(const Duration(minutes: 1));
      expect(fake.asked, isEmpty);
      expect(async.pendingTimers, isEmpty);
      p.close();
    });
  });

  test('one camera step and a rest are enough: the first report counts', () {
    // A view reports only once the diver has steered, and a wheel notch
    // moves the camera in a single frame.
    fakeAsync((async) {
      final fake = FakePatches();
      final p = patches(fake);
      look(p, range: 300);
      async.elapse(const Duration(milliseconds: 249));
      expect(fake.asked, isEmpty);
      async.elapse(const Duration(milliseconds: 1));
      expect(fake.asked, [fine]);
      p.close();
    });
  });

  test('when the narrowest stage comes to nothing, the next wider one that '
      'fits is drawn in its place', () {
    // A diver who goes straight in close would otherwise get no sharper
    // patch at all, where the seascape shows the wider one.
    fakeAsync((async) {
      final fake = FakePatches();
      final p = patches(fake);
      steer(p, async, range: 300);
      expect(fake.asked, [fine]);
      fake.answer(fine, dry);
      async.flushMicrotasks();
      expect(fake.asked, [fine, mid]);
      fake.answer(mid, sharp(mid));
      async.flushMicrotasks();
      expect(p.held.single.level, 1);
      // What is drawn there is enough: the widest is left alone.
      steer(p, async, range: 300);
      async.elapse(const Duration(minutes: 5));
      expect(fake.asked, [fine, mid]);
      p.close();
    });
  });

  test('a retry after a failure goes unannounced, so a view at rest is not '
      'woken for a patch that fails again', () {
    fakeAsync((async) {
      final fake = FakePatches();
      var changes = 0;
      final p = patches(fake, onChanged: () => changes++);
      steer(p, async, range: 300);
      expect(p.loading, isTrue);
      fake.answer(fine, failure);
      async.flushMicrotasks();
      // The first answer ends what the view showed as loading.
      expect(changes, 1);
      expect(p.loading, isFalse);
      for (final wait in [1, 2, 4]) {
        async.elapse(Duration(seconds: wait));
        expect(fake.inFlight, 1, reason: 'asked again after $wait s');
        expect(p.loading, isFalse, reason: 'a retry is not shown');
        fake.fail(fine);
        async.flushMicrotasks();
        expect(changes, 1, reason: 'no news after $wait s');
      }
      // The patch a retry brings in the end is news.
      async.elapse(const Duration(seconds: 8));
      fake.answer(fine, sharp(fine));
      async.flushMicrotasks();
      expect(changes, 2);
      expect(p.held.single.level, 2);
      p.close();
    });
  });

  test('close to the place, the finest patch that fits is asked for, '
      'alone', () {
    fakeAsync((async) {
      final fake = FakePatches();
      var changes = 0;
      final p = patches(fake, onChanged: () => changes++);
      look(p, range: 300);
      look(p, range: 300);
      async.elapse(const Duration(milliseconds: 249));
      expect(fake.asked, isEmpty);
      async.elapse(const Duration(milliseconds: 1));
      expect(fake.asked, [fine]);
      fake.answer(fine, sharp(fine));
      async.flushMicrotasks();
      expect(p.held.single.kind, SeaGridKind.patch);
      expect(p.held.single.level, 2);
      expect(p.takeChanged(), [p.held.single.footprint]);
      expect(p.takeChanged(), isEmpty);
      expect(changes, 1);
      async.elapse(const Duration(minutes: 1));
      steer(p, async, range: 300);
      expect(fake.asked, [fine]);
      p.close();
    });
  });

  test('further out, the wider stage is asked for and both are held', () {
    fakeAsync((async) {
      final fake = FakePatches();
      final p = patches(fake);
      steer(p, async, range: 300);
      fake.answer(fine, sharp(fine));
      async.flushMicrotasks();
      steer(p, async, range: 3500);
      expect(fake.asked.last, mid);
      fake.answer(mid, sharp(mid));
      async.flushMicrotasks();
      expect(p.held.map((g) => g.level), [1, 2]);
      steer(p, async, range: 5500);
      expect(fake.asked, [fine, mid, wide]);
      fake.answer(wide, sharp(wide));
      async.flushMicrotasks();
      expect(p.held.map((g) => g.level), [0, 1, 2]);
      steer(p, async, range: 7000);
      expect(fake.asked.length, 3);
      p.close();
    });
  });

  test('a patch is asked for only where the camera looks near the '
      'place', () {
    fakeAsync((async) {
      final fake = FakePatches();
      final p = patches(fake);
      // 700 m off: past half the 1 km patch, within half the 4 km one.
      steer(p, async, north: 700, range: 300);
      expect(fake.asked, [mid]);
      fake.answer(mid, sharp(mid));
      async.flushMicrotasks();
      // 3500 m off: beyond half of every stage.
      steer(p, async, north: 3500, range: 300);
      expect(fake.asked, [mid]);
      p.close();
    });
  });

  test('no patch while the own square is not from a finer source', () {
    fakeAsync((async) {
      final fake = FakePatches();
      SeaGrid? grid;
      final p = patches(fake, ownGrid: () => grid);
      steer(p, async, range: 300);
      async.elapse(const Duration(minutes: 1));
      expect(fake.asked, isEmpty);
      grid = own;
      look(p, range: 300);
      async.elapse(const Duration(milliseconds: 250));
      expect(fake.asked, [fine]);
      p.close();
    });
  });

  test('a patch no finer than the own square is not drawn and not asked '
      'for again', () {
    fakeAsync((async) {
      final fake = FakePatches();
      var changes = 0;
      final p = patches(fake, onChanged: () => changes++);
      steer(p, async, range: 300);
      // A lesser source answered for the one that is down: 200 m cells.
      fake.answer(fine, SeaSquareAnswer(around(200, 10), settled: false));
      async.flushMicrotasks();
      expect(p.held, isEmpty);
      expect(p.takeChanged(), isEmpty);
      // The answer itself is news, and the next wider stage that fits is
      // tried in its place, once each.
      expect(changes, 1);
      expect(fake.asked, [fine, mid]);
      expect(p.loading, isTrue);
      fake.answer(mid, SeaSquareAnswer(around(200, 30), settled: false));
      async.flushMicrotasks();
      expect(fake.asked, [fine, mid, wide]);
      fake.answer(wide, dry);
      async.flushMicrotasks();
      // Nothing came of any of them: the view is no longer loading.
      expect(changes, 3);
      expect(p.loading, isFalse);
      for (var i = 0; i < 5; i++) {
        steer(p, async, range: 300);
        async.elapse(const Duration(minutes: 1));
      }
      expect(fake.asked, [fine, mid, wide]);
      expect(p.held, isEmpty);
      expect(async.pendingTimers, isEmpty);
      p.close();
    });
  });

  test('a lesser source\'s patch is not drawn, however small its cells', () {
    // The shapes the real sources give. A NOAA own square is 256 cells
    // block-averaged by three: 86 cells of 94 m. GMRT answers a 1 km
    // request with its native cells, 61 by 55 m: smaller, and still a
    // coarser survey on another vertical reference.
    fakeAsync((async) {
      final noaa = SeaGrid(
        gridAround(
          place.lat,
          place.lon,
          cellMeters: 93.75,
          cells: 86,
          sourceId: 'noaa_dem',
        ),
        SeaGridKind.place,
      );
      BathymetryGrid answer(String sourceId) => gridAround(
        place.lat,
        place.lon,
        cellMeters: 55,
        cells: 17,
        sourceId: sourceId,
      );
      for (final (sourceId, kept) in [('gmrt', false), ('noaa_dem', true)]) {
        final fake = FakePatches();
        final p = SeaPatches(
          place: place,
          stages: const [wide, mid, fine],
          load: fake.load,
          settle: const Duration(milliseconds: 250),
          ownGrid: () => noaa,
          sharpens: (id) => id == 'noaa_dem',
        );
        steer(p, async, range: 300);
        fake.answer(fine, SeaSquareAnswer(answer(sourceId), settled: false));
        async.flushMicrotasks();
        expect(p.held.length, kept ? 1 : 0, reason: sourceId);
        // Either way the stage is not asked for again: each ask runs the
        // whole chain of sources. One that was set aside leaves the next
        // wider stage to try.
        steer(p, async, range: 300);
        async.elapse(const Duration(minutes: 5));
        expect(fake.asked, kept ? [fine] : [fine, mid], reason: sourceId);
        p.close();
      }
    });
  });

  test('no patch where the own square is from a source patches do not '
      'sharpen', () {
    fakeAsync((async) {
      final fake = FakePatches();
      final coarse = SeaGrid(
        gridAround(
          place.lat,
          place.lon,
          cellMeters: 110,
          cells: 70,
          sourceId: 'emodnet',
        ),
        SeaGridKind.place,
      );
      final p = patches(fake, ownGrid: () => coarse);
      steer(p, async, range: 300);
      async.elapse(const Duration(minutes: 5));
      expect(fake.asked, isEmpty);
      p.close();
    });
  });

  test('an answer that lands while the camera is moving waits for its '
      'rest', () {
    fakeAsync((async) {
      final fake = FakePatches();
      final p = patches(fake);
      steer(p, async, range: 300);
      expect(fake.asked, [fine]);
      // Flying out, past where the 4 km stage fits, without a rest.
      look(p, range: 3500);
      fake.answer(fine, sharp(fine));
      async.flushMicrotasks();
      expect(fake.asked, [fine], reason: 'only a rested look asks');
      look(p, range: 7000);
      async.elapse(const Duration(milliseconds: 250));
      expect(fake.asked, [fine], reason: 'it rested where no stage fits');
      p.close();
    });
  });

  test('when the own square arrives after the diver has rested, the patch '
      'is asked for then', () {
    fakeAsync((async) {
      final fake = FakePatches();
      SeaGrid? grid;
      final p = patches(fake, ownGrid: () => grid);
      steer(p, async, range: 300);
      expect(fake.asked, isEmpty);
      grid = own;
      p.ownGridChanged();
      expect(fake.asked, [fine]);
      // Told again, with the request open: nothing more.
      p.ownGridChanged();
      expect(fake.asked, [fine]);
      p.close();
    });
  });

  test('the own square arriving before any rest asks for nothing', () {
    fakeAsync((async) {
      final fake = FakePatches();
      final p = patches(fake)..ownGridChanged();
      look(p, range: 300);
      p.ownGridChanged();
      look(p, range: 300); // a rest is pending
      p.ownGridChanged();
      expect(fake.asked, isEmpty);
      async.elapse(const Duration(milliseconds: 250));
      expect(fake.asked, [fine]);
      p.close();
    });
  });

  test('a patch the cache says is not there is not asked for again', () {
    fakeAsync((async) {
      final fake = FakePatches();
      final p = patches(fake);
      steer(p, async, range: 300);
      fake.answer(fine, dry);
      async.flushMicrotasks();
      steer(p, async, range: 300);
      async.elapse(const Duration(minutes: 5));
      expect(fake.asked.where((stage) => stage == fine), hasLength(1));
      expect(p.held, isEmpty);
      p.close();
    });
  });

  test('a request without an answer is tried again after 1, 2, 4 ... 60 '
      'seconds', () {
    fakeAsync((async) {
      final fake = FakePatches();
      final p = patches(fake);
      steer(p, async, range: 300);
      final waits = <int>[];
      for (var i = 0; i < 8; i++) {
        final answeredAt = clock.now();
        if (i.isEven) {
          fake.answer(fine, failure);
        } else {
          fake.fail(fine); // a loader that throws is no answer either
        }
        async.flushMicrotasks();
        expect(fake.inFlight, 0, reason: 'not asked again at once');
        async.elapse(const Duration(seconds: 61));
        waits.add(fake.askedAt.last.difference(answeredAt).inSeconds);
      }
      expect(waits, [1, 2, 4, 8, 16, 32, 60, 60]);
      fake.answer(fine, sharp(fine));
      async.flushMicrotasks();
      expect(p.held.single.level, 2);
      async.elapse(const Duration(minutes: 5));
      expect(fake.asked.length, 9);
      p.close();
    });
  });

  test('one request at a time', () {
    fakeAsync((async) {
      final fake = FakePatches();
      final p = patches(fake);
      steer(p, async, range: 300);
      steer(p, async, range: 3500);
      expect(fake.asked, [fine]);
      fake.answer(fine, sharp(fine));
      async.flushMicrotasks();
      expect(fake.asked, [fine, mid]);
      p.close();
    });
  });

  test('a camera still moving waits, and a look that is no number is '
      'passed over', () {
    fakeAsync((async) {
      final fake = FakePatches();
      final p = patches(fake);
      look(p, range: 300);
      for (var i = 0; i < 5; i++) {
        look(p, range: 300);
        async.elapse(const Duration(milliseconds: 200));
        expect(fake.asked, isEmpty);
      }
      p
        ..lookAt(latitude: double.nan, longitude: 20, rangeMeters: 300)
        ..lookAt(latitude: 10, longitude: 20, rangeMeters: double.nan);
      async.elapse(const Duration(milliseconds: 250));
      expect(fake.asked, [fine], reason: 'the last good look still counts');
      p.close();
    });
  });

  test('a closed view asks for nothing and takes no late answer', () {
    fakeAsync((async) {
      final fake = FakePatches();
      var changes = 0;
      final p = patches(fake, onChanged: () => changes++);
      steer(p, async, range: 300);
      look(p, range: 3500); // a settle timer is waiting
      p.close();
      fake.answer(fine, sharp(fine));
      steer(p, async, range: 300);
      async.elapse(const Duration(minutes: 5));
      expect(p.held, isEmpty);
      expect(p.takeChanged(), isEmpty);
      expect(changes, 0);
      expect(fake.asked, [fine]);
      expect(async.pendingTimers, isEmpty);
    });
  });
}
