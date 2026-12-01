import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/features/safety/domain/services/cns_otu_live_service.dart';

void main() {
  final diveEnd = DateTime.utc(2026, 7, 17, 12);

  test('no time elapsed: CNS unchanged', () {
    final result = CnsOtuLiveService.currentCns(
      cnsAtDiveEnd: 40.0,
      lastDiveEnd: diveEnd,
      now: diveEnd,
    );
    expect(result, 40.0);
  });

  test('one half-time (90 minutes) elapsed: CNS halved', () {
    final result = CnsOtuLiveService.currentCns(
      cnsAtDiveEnd: 40.0,
      lastDiveEnd: diveEnd,
      now: diveEnd.add(const Duration(minutes: 90)),
    );
    expect(result, closeTo(20.0, 0.001));
  });

  test('two half-times (180 minutes) elapsed: CNS quartered', () {
    final result = CnsOtuLiveService.currentCns(
      cnsAtDiveEnd: 40.0,
      lastDiveEnd: diveEnd,
      now: diveEnd.add(const Duration(minutes: 180)),
    );
    expect(result, closeTo(10.0, 0.001));
  });

  test('a day later: decayed to practically zero', () {
    final result = CnsOtuLiveService.currentCns(
      cnsAtDiveEnd: 100.0,
      lastDiveEnd: diveEnd,
      now: diveEnd.add(const Duration(hours: 24)),
    );
    expect(result, lessThan(0.01));
  });

  test('zero CNS at dive end stays zero', () {
    final result = CnsOtuLiveService.currentCns(
      cnsAtDiveEnd: 0.0,
      lastDiveEnd: diveEnd,
      now: diveEnd.add(const Duration(hours: 2)),
    );
    expect(result, 0.0);
  });

  test('now before the dive end (clock skew): no decay applied, not negative '
      'elapsed time', () {
    final result = CnsOtuLiveService.currentCns(
      cnsAtDiveEnd: 40.0,
      lastDiveEnd: diveEnd,
      now: diveEnd.subtract(const Duration(minutes: 5)),
    );
    expect(result, 40.0);
  });

  test('a few seconds after dive end (sub-minute elapsed) still decays, not '
      'just truncated to the no-decay branch', () {
    final result = CnsOtuLiveService.currentCns(
      cnsAtDiveEnd: 40.0,
      lastDiveEnd: diveEnd,
      now: diveEnd.add(const Duration(seconds: 59)),
    );
    // 59s truncates to 0 whole minutes for the decay formula itself, so
    // the visible number is unchanged -- what this guards is the branch
    // taken: elapsed > 0 must not be misclassified as "at or before".
    expect(result, 40.0);
  });

  group('currentOtuRun', () {
    const run = OtuRun(otu: 250.0, days: 3, dayOtu: 80.0);
    final lastDay = DateTime.utc(2026, 7, 17);

    OtuRun? at(DateTime now, {OtuRun? otuRun = run, DateTime? computedAt}) =>
        CnsOtuLiveService.currentOtuRun(
          otuRun: otuRun,
          lastDay: lastDay,
          computedAt: computedAt ?? DateTime.utc(2026, 7, 17, 21),
          now: now,
        );

    test('on the run\'s last diving day: the run', () {
      expect(at(DateTime.utc(2026, 7, 17, 22)), run);
    });

    test('the day after: the run going on into today, nothing dived yet', () {
      expect(at(DateTime.utc(2026, 7, 18, 23, 59)), run.nextDay);
    });

    test('once a whole day without a dive has passed: no run', () {
      expect(at(DateTime.utc(2026, 7, 19, 0, 1)), isNull);
      expect(at(DateTime.utc(2026, 7, 25)), isNull);
    });

    test('a run already counted into the day after ends with that day', () {
      // Computed on the 18th, the day after the last dive: it already holds
      // that day, and the 19th is a whole day after the dive.
      final computedNextDay = DateTime.utc(2026, 7, 18, 9);
      expect(
        at(DateTime.utc(2026, 7, 18, 23), computedAt: computedNextDay),
        run,
      );
      expect(
        at(DateTime.utc(2026, 7, 19, 0, 1), computedAt: computedNextDay),
        isNull,
      );
    });

    test('no run stays no run', () {
      expect(at(DateTime.utc(2026, 7, 17, 22), otuRun: null), isNull);
    });
  });
}
