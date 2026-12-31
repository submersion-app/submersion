import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/sync/auto_sync_holds.dart';

void main() {
  group('AutoSyncHolds', () {
    test('is held while any hold is taken', () {
      final holds = AutoSyncHolds();
      expect(holds.isHeld, isFalse);
      final a = holds.hold();
      final b = holds.hold();
      expect(holds.isHeld, isTrue);
      a.release();
      expect(holds.isHeld, isTrue);
      b.release();
      expect(holds.isHeld, isFalse);
    });

    test('releasing a hold twice does not release another one', () {
      final holds = AutoSyncHolds();
      final a = holds.hold();
      final b = holds.hold();
      a.release();
      a.release();
      expect(holds.isHeld, isTrue);
      b.release();
      expect(holds.isHeld, isFalse);
    });

    test('a hold released after the holds were disposed does nothing', () {
      final holds = AutoSyncHolds();
      final hold = holds.hold();
      holds.dispose();
      expect(hold.release, returnsNormally);
    });

    test('notifies only when held turns on or off', () {
      final holds = AutoSyncHolds();
      var calls = 0;
      holds.addListener(() => calls++);
      final a = holds.hold();
      final b = holds.hold();
      expect(calls, 1);
      a.release();
      expect(calls, 1);
      b.release();
      expect(calls, 2);
    });
  });

  group('AutoSyncHoldSwitch', () {
    test('holds while on, once however often it is set', () {
      final holds = AutoSyncHolds();
      final sw = AutoSyncHoldSwitch(holds);
      sw.set(true);
      sw.set(true);
      expect(holds.isHeld, isTrue);
      sw.set(false);
      expect(holds.isHeld, isFalse);
      sw.set(false);
      expect(holds.isHeld, isFalse);
    });

    test('keeps another hold when turned off', () {
      final holds = AutoSyncHolds();
      final other = holds.hold();
      final sw = AutoSyncHoldSwitch(holds)..set(true);
      sw.set(false);
      expect(holds.isHeld, isTrue);
      other.release();
      expect(holds.isHeld, isFalse);
    });

    test('dispose releases its hold', () {
      final holds = AutoSyncHolds();
      final sw = AutoSyncHoldSwitch(holds)..set(true);
      sw.dispose();
      expect(holds.isHeld, isFalse);
    });
  });

  group('HeldAutoSync', () {
    late AutoSyncHolds holds;
    late int heldRuns;
    late int resumes;
    late HeldAutoSync held;

    void make() {
      holds = AutoSyncHolds();
      heldRuns = 0;
      resumes = 0;
      held = HeldAutoSync(
        holds: holds,
        runHeld: () => heldRuns++,
        resume: () => resumes++,
        interval: const Duration(minutes: 10),
      );
    }

    test('does not defer a change while nothing holds', () {
      fakeAsync((async) {
        make();
        expect(held.defer(), isFalse);
        async.elapse(const Duration(minutes: 30));
        expect(heldRuns, 0);
        expect(resumes, 0);
      });
    });

    test('defers changes while held and syncs once per interval', () {
      fakeAsync((async) {
        make();
        final hold = holds.hold();
        for (var i = 0; i < 50; i++) {
          expect(held.defer(), isTrue);
          async.elapse(const Duration(seconds: 2));
        }
        // 100 s of changes: no sync yet.
        expect(heldRuns, 0);
        async.elapse(const Duration(minutes: 9));
        expect(heldRuns, 1);
        // Nothing changed since: no further held sync.
        async.elapse(const Duration(minutes: 20));
        expect(heldRuns, 1);
        hold.release();
        expect(resumes, 0);
      });
    });

    test('a change after a held sync waits for the next interval', () {
      fakeAsync((async) {
        make();
        holds.hold();
        held.defer();
        async.elapse(const Duration(minutes: 10));
        expect(heldRuns, 1);
        held.defer();
        async.elapse(const Duration(minutes: 9));
        expect(heldRuns, 1);
        async.elapse(const Duration(minutes: 1));
        expect(heldRuns, 2);
      });
    });

    test('releasing the last hold resumes a deferred change at once', () {
      fakeAsync((async) {
        make();
        final hold = holds.hold();
        held.defer();
        async.elapse(const Duration(minutes: 1));
        hold.release();
        expect(resumes, 1);
        // The interval timer is gone with the hold.
        async.elapse(const Duration(minutes: 30));
        expect(heldRuns, 0);
        expect(resumes, 1);
      });
    });

    test('releasing with nothing deferred resumes nothing', () {
      fakeAsync((async) {
        make();
        final hold = holds.hold();
        hold.release();
        expect(resumes, 0);
      });
    });

    test('taking the first hold tells the owner, once', () {
      final holds = AutoSyncHolds();
      var told = 0;
      final held = HeldAutoSync(
        holds: holds,
        runHeld: () {},
        resume: () {},
        onHeld: () => told++,
      );
      addTearDown(held.dispose);
      final a = holds.hold();
      holds.hold();
      expect(told, 1);
      a.release();
      expect(told, 1);
    });

    test('dispose stops listening and cancels the interval', () {
      fakeAsync((async) {
        make();
        final hold = holds.hold();
        held.defer();
        held.dispose();
        hold.release();
        async.elapse(const Duration(minutes: 30));
        expect(heldRuns, 0);
        expect(resumes, 0);
      });
    });
  });
}
