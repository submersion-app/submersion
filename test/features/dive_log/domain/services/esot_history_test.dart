import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/deco/entities/esot_dose.dart';
import 'package:submersion/core/deco/entities/esot_gas.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/features/dive_log/domain/services/esot_history.dart';

/// Wall-clock-as-UTC, as dive times are stored.
DateTime _at(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 3, day, hour, minute);

EsotDive _dive(
  String id,
  DateTime entry, {
  int minutes = 55,
  double esot = 100,
  EsotGas gas = EsotGas.enriched,
}) => EsotDive(
  id: id,
  entry: entry,
  exit: entry.add(Duration(minutes: minutes)),
  esot: esot,
  gas: gas,
);

final _windowStart = DateTime.utc(2026, 1, 1);

void main() {
  group('a liveaboard week', () {
    final perDive = EsotCalculator.esotForSegment(1.28, 55 * 60);

    List<EsotDive> week(List<(int, int)> startTimes) => [
      for (var day = 1; day <= 7; day++)
        for (final (hour, minute) in startTimes)
          _dive('d$day-$hour:$minute', _at(day, hour, minute), esot: perDive),
    ];

    List<double> dayEndDoses(List<EsotDive> dives, String lastOfDay) => [
      for (var day = 1; day <= 7; day++)
        esotStatusFor(
          dives: dives,
          diveId: 'd$day-$lastOfDay',
          windowStart: _windowStart,
        )!.end.dose,
    ];

    test('short nights chain the days and the dose keeps growing', () {
      final dives = week(const [(7, 0), (10, 0), (13, 0), (16, 0), (19, 35)]);
      final ends = dayEndDoses(dives, '19:35');
      for (var i = 1; i < ends.length; i++) {
        expect(ends[i], greaterThan(ends[i - 1]), reason: 'day ${i + 1}');
      }
      expect(ends.last, greaterThan(EsotDose.singleExposureLimit));
      expect(ends.first, closeTo(175, 1));
    });

    test('13 hour nights reset every morning', () {
      final dives = week(const [(7, 0), (9, 45), (12, 30), (15, 15), (17, 5)]);
      final ends = dayEndDoses(dives, '17:5');
      for (final end in ends) {
        expect(end, closeTo(ends.first, 1));
      }
      final secondMorning = esotStatusFor(
        dives: dives,
        diveId: 'd2-7:0',
        windowStart: _windowStart,
      )!;
      expect(secondMorning.start, EsotDose.zero);
    });

    test('the run counts all seven days at the highest day-end dose', () {
      final dives = week(const [(7, 0), (10, 0), (13, 0), (16, 0), (19, 35)]);
      final status = esotStatusFor(
        dives: dives,
        diveId: 'd7-19:35',
        windowStart: _windowStart,
      )!;
      expect(status.run.days, 7);
      expect(status.run.highestDose, status.end.dose);
      expect(status.run.overAllowed, isTrue);
    });
  });

  group('the chain', () {
    test('a 12 hour rest resets the start and clears its flags', () {
      final dives = [
        _dive('gauge', _at(5, 8), gas: EsotGas.unknown, esot: 0),
        _dive('ccr', _at(5, 10), gas: EsotGas.rebreather),
        _dive('next', _at(5, 23)),
      ];
      final ccr = esotStatusFor(
        dives: dives,
        diveId: 'ccr',
        windowStart: _windowStart,
      )!;
      expect(ccr.start.isMinimum, isTrue);
      expect(ccr.end.isMinimum, isTrue);
      expect(ccr.end.includesRebreather, isTrue);

      final next = esotStatusFor(
        dives: dives,
        diveId: 'next',
        windowStart: _windowStart,
      )!;
      expect(next.start, EsotDose.zero);
      expect(next.end.isMinimum, isFalse);
      expect(next.end.includesRebreather, isFalse);
      expect(next.esot, 100);
      expect(next.end.dose, 100);
    });

    test('a short interval carries a decayed dose', () {
      final dives = [_dive('a', _at(5, 8)), _dive('b', _at(5, 11))];
      final b = esotStatusFor(
        dives: dives,
        diveId: 'b',
        windowStart: _windowStart,
      )!;
      final expected = const EsotDose(
        dose: 100,
        exposureHours: 55 / 60,
      ).afterInterval(const Duration(hours: 2, minutes: 5));
      expect(b.start.dose, closeTo(expected.dose, 1e-9));
      expect(b.end.dose, closeTo(expected.dose + 100, 1e-9));
      expect(b.end.exposureHours, closeTo(110 / 60, 1e-9));
    });

    test('a no-profile dive stays in the chain without marking a minimum', () {
      final dives = [
        _dive('none', _at(5, 8), esot: 0, minutes: 60),
        _dive('b', _at(5, 11)),
      ];
      final b = esotStatusFor(
        dives: dives,
        diveId: 'b',
        windowStart: _windowStart,
      )!;
      expect(b.start.dose, 0);
      expect(b.start.exposureHours, 1);
      expect(b.end.isMinimum, isFalse);
      expect(b.run.days, 1);
    });

    test('a chain reaching back to the window start is a minimum', () {
      final windowStart = _at(5, 0);
      final dives = [_dive('a', _at(5, 6)), _dive('b', _at(5, 9))];
      final a = esotStatusFor(
        dives: dives,
        diveId: 'a',
        windowStart: windowStart,
      )!;
      final b = esotStatusFor(
        dives: dives,
        diveId: 'b',
        windowStart: windowStart,
      )!;
      expect(a.start.isMinimum, isTrue);
      expect(b.end.isMinimum, isTrue);

      final clear = esotStatusFor(
        dives: [_dive('a', _at(5, 13))],
        diveId: 'a',
        windowStart: windowStart,
      )!;
      expect(clear.start.isMinimum, isFalse);
    });

    test('returns null for a dive that is not in the list', () {
      expect(
        esotStatusFor(
          dives: [_dive('a', _at(5, 8))],
          diveId: 'missing',
          windowStart: _windowStart,
        ),
        isNull,
      );
    });

    test('takes the dives in entry order whatever order they come in', () {
      final dives = [_dive('b', _at(5, 11)), _dive('a', _at(5, 8))];
      final b = esotStatusFor(
        dives: dives,
        diveId: 'b',
        windowStart: _windowStart,
      )!;
      expect(b.start.dose, greaterThan(0));
    });
  });

  group('midnight', () {
    test('a dive across midnight marks both days and chains the morning', () {
      final dives = [
        _dive('night', _at(5, 23), minutes: 100),
        _dive('morning', _at(6, 7)),
      ];
      final night = esotStatusFor(
        dives: dives,
        diveId: 'night',
        windowStart: _windowStart,
      )!;
      expect(night.run.countedDays, [
        DateTime.utc(2026, 3, 5),
        DateTime.utc(2026, 3, 6),
      ]);
      expect(night.run.highestDose, night.end.dose);

      final morning = esotStatusFor(
        dives: dives,
        diveId: 'morning',
        windowStart: _windowStart,
      )!;
      expect(morning.start.dose, greaterThan(0));
      expect(morning.run.days, 2);
    });
  });

  group('the run', () {
    test('air-only days do not count', () {
      final dives = [
        _dive('nitrox', _at(5, 8)),
        _dive('air', _at(6, 8), gas: EsotGas.air),
      ];
      final air = esotStatusFor(
        dives: dives,
        diveId: 'air',
        windowStart: _windowStart,
      )!;
      expect(air.run.days, 1);
      expect(air.end.dose, 100);
    });

    test('one air-only day between nitrox days keeps the run', () {
      final dives = [
        _dive('n1', _at(5, 8)),
        _dive('air', _at(6, 8), gas: EsotGas.air),
        _dive('n2', _at(7, 8)),
      ];
      final n2 = esotStatusFor(
        dives: dives,
        diveId: 'n2',
        windowStart: _windowStart,
      )!;
      expect(n2.run.days, 2);
    });

    test('two air-only days end it', () {
      final dives = [
        _dive('n1', _at(5, 8)),
        _dive('air1', _at(6, 8), gas: EsotGas.air),
        _dive('air2', _at(7, 8), gas: EsotGas.air),
        _dive('n2', _at(8, 8)),
      ];
      final n2 = esotStatusFor(
        dives: dives,
        diveId: 'n2',
        windowStart: _windowStart,
      )!;
      expect(n2.run.days, 1);
    });

    test('a rebreather dive leaves the run once the run ends', () {
      final dives = [
        _dive('ccr', _at(5, 8), gas: EsotGas.rebreather),
        _dive('later', _at(9, 8)),
      ];
      final later = esotStatusFor(
        dives: dives,
        diveId: 'later',
        windowStart: _windowStart,
      )!;
      expect(later.run.includesRebreather, isFalse);
      expect(later.end.includesRebreather, isFalse);
    });
  });

  group('the diving days a dive is on', () {
    int days(List<EsotDive> dives, String id) => esotStatusFor(
      dives: dives,
      diveId: id,
      windowStart: _windowStart,
    )!.diveDays;

    test('a counted dive is on its day', () {
      final dives = [_dive('a', _at(1, 9)), _dive('b', _at(2, 9))];
      expect(days(dives, 'a'), 1);
      expect(days(dives, 'b'), 1);
    });

    test('a later dive on a counted day is on that day too', () {
      final dives = [_dive('a', _at(1, 9)), _dive('b', _at(1, 14))];
      expect(days(dives, 'b'), 1);
    });

    test('an air dive is on no counted day', () {
      final dives = [_dive('a', _at(1, 9), gas: EsotGas.air)];
      expect(days(dives, 'a'), 0);
    });

    test('an air dive on a day another dive counts is on none either', () {
      final dives = [
        _dive('a', _at(1, 9)),
        _dive('b', _at(1, 14), gas: EsotGas.air),
      ];
      expect(days(dives, 'b'), 0);
    });

    test('a dive across midnight is on both days', () {
      final dives = [_dive('a', _at(1, 23, 30), minutes: 60)];
      expect(days(dives, 'a'), 2);
    });

    test('a gauge or rebreather dive counts its day', () {
      final dives = [
        _dive('a', _at(1, 9), gas: EsotGas.unknown),
        _dive('b', _at(2, 9), gas: EsotGas.rebreather),
      ];
      expect(days(dives, 'a'), 1);
      expect(days(dives, 'b'), 1);
    });

    test('the first day of a new run is its only day', () {
      final dives = [
        _dive('a', _at(1, 9)),
        _dive('b', _at(2, 9)),
        _dive('c', _at(6, 9)),
      ];
      final status = esotStatusFor(
        dives: dives,
        diveId: 'c',
        windowStart: _windowStart,
      )!;
      expect(status.run.days, 1);
      expect(status.diveDays, 1);
    });
  });

  test('the fold grows linearly with the number of dives', () {
    // Four dives a day over a long trip, read for its last dive. A fold that
    // re-read earlier dives per dive would take ~100x as long for 10x the
    // dives; a linear one ~10x.
    List<EsotDive> trip(int days) => [
      for (var day = 0; day < days; day++)
        for (final hour in const [7, 10, 13, 16])
          _dive(
            '$day-$hour',
            DateTime.utc(2026, 1, 1).add(Duration(days: day, hours: hour)),
          ),
    ];
    int microsFor(List<EsotDive> dives) {
      var best = 1 << 62;
      for (var i = 0; i < 5; i++) {
        final watch = Stopwatch()..start();
        esotStatusFor(
          dives: dives,
          diveId: dives.last.id,
          windowStart: DateTime.utc(2025, 12, 1),
        );
        watch.stop();
        if (watch.elapsedMicroseconds < best) best = watch.elapsedMicroseconds;
      }
      return best;
    }

    final small = trip(30);
    final large = trip(300);
    microsFor(small); // warm up
    expect(microsFor(large), lessThan(microsFor(small) * 40 + 20000));
    expect(esotLookback, const Duration(days: 30));
  });
}
