import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/deco/entities/esot_run.dart';

DateTime _day(int d) => DateTime.utc(2026, 3, d);

EsotRun _days(List<double> doses, {int firstDay = 1}) {
  var run = EsotRun.empty;
  for (var i = 0; i < doses.length; i++) {
    run = run.withDive(
      day: _day(firstDay + i),
      counted: true,
      endDose: doses[i],
    );
  }
  return run;
}

void main() {
  group('Table 2 (DMAC 35 Rev. 1)', () {
    test('allowed days follow the highest daily dose', () {
      expect(EsotRun.allowedDaysFor(0), 7);
      expect(EsotRun.allowedDaysFor(450), 7);
      expect(EsotRun.allowedDaysFor(450.1), 5);
      expect(EsotRun.allowedDaysFor(500), 5);
      expect(EsotRun.allowedDaysFor(500.1), 1);
      expect(EsotRun.allowedDaysFor(660), 1);
      expect(EsotRun.allowedDaysFor(660.1), 0);
    });

    test('the cap follows the place in the run', () {
      expect(EsotRun.capForDay(1), 660);
      expect(EsotRun.capForDay(2), 500);
      expect(EsotRun.capForDay(5), 500);
      expect(EsotRun.capForDay(6), 450);
      expect(EsotRun.capForDay(7), 450);
      expect(EsotRun.capForDay(8), 450);
    });
  });

  group('the run', () {
    test('seven days at 450 fit; an eighth is beyond the table', () {
      final seven = _days(List.filled(7, 450));
      expect(seven.days, 7);
      expect(seven.allowedDays, 7);
      expect(seven.overAllowed, isFalse);
      expect(seven.beyondTable, isFalse);

      final eight = _days(List.filled(8, 450));
      expect(eight.days, 8);
      expect(eight.beyondTable, isTrue);
      expect(eight.overAllowed, isTrue);
      expect(eight.dayCap, 450);
    });

    test('a 480 day allows five days, so day six is over', () {
      final five = _days([480, 300, 300, 300, 300]);
      expect(five.allowedDays, 5);
      expect(five.overAllowed, isFalse);
      final six = _days([480, 300, 300, 300, 300, 300]);
      expect(six.overAllowed, isTrue);
      expect(six.beyondTable, isFalse);
    });

    test('a 600 day allows one day, so a second is over', () {
      final run = _days([600, 200]);
      expect(run.allowedDays, 1);
      expect(run.overAllowed, isTrue);
      expect(run.highestDose, 600);
    });

    test('a second dive on the same day only raises the daily dose', () {
      final run = EsotRun.empty
          .withDive(day: _day(1), counted: true, endDose: 200)
          .withDive(day: _day(1), counted: true, endDose: 350)
          .withDive(day: _day(1), counted: true, endDose: 300);
      expect(run.days, 1);
      expect(run.highestDose, 350);
    });

    test('one rest day keeps the run', () {
      final run = EsotRun.empty
          .withDive(day: _day(1), counted: true, endDose: 300)
          .withDive(day: _day(3), counted: true, endDose: 200);
      expect(run.days, 2);
      expect(run.highestDose, 300);
    });

    test('two rest days end it', () {
      final run = EsotRun.empty
          .withDive(day: _day(1), counted: true, endDose: 520, rebreather: true)
          .withDive(day: _day(4), counted: true, endDose: 200);
      expect(run.days, 1);
      expect(run.highestDose, 200);
      expect(run.includesRebreather, isFalse);
      expect(run.countedDays, [_day(4)]);
    });

    test('an air-only dive on a rest day adds no day and no dose', () {
      final run = _days([300])
          .withDive(day: _day(2), counted: false, endDose: 900)
          .withDive(day: _day(3), counted: true, endDose: 100);
      expect(run.days, 2);
      expect(run.highestDose, 300);
    });

    test('an air dive on a counted day still raises its daily dose', () {
      // A 440 nitrox morning, then an air dive that surfaces at 470: the day
      // reached 470, which allows 5 days, not 7.
      final run = _days([
        440,
      ]).withDive(day: _day(1), counted: false, endDose: 470);
      expect(run.days, 1);
      expect(run.highestDose, 470);
      expect(run.allowedDays, 5);
    });

    test(
      'a dive on a day before the last counted one only raises the dose',
      () {
        // Overlapping imports can arrive out of day order.
        final run = _days([
          300,
          300,
        ]).withDive(day: _day(1), counted: true, endDose: 480);
        expect(run.countedDays, [_day(1), _day(2)]);
        expect(run.highestDose, 480);
      },
    );

    test('air-only days are rest days, so two of them still end the run', () {
      final run = _days([300])
          .withDive(day: _day(2), counted: false, endDose: 0)
          .withDive(day: _day(3), counted: false, endDose: 0);
      // Day 3 could still take a counted dive, so the run is open until the
      // second rest day is over.
      expect(run.days, 1);
      expect(run.asOf(_day(4)), EsotRun.empty.asOf(_day(4)));
      final next = run.withDive(day: _day(4), counted: true, endDose: 100);
      expect(next.days, 1);
      expect(next.highestDose, 100);
    });

    test('marks a rebreather dive', () {
      final run = _days([
        100,
      ]).withDive(day: _day(2), counted: true, endDose: 200, rebreather: true);
      expect(run.includesRebreather, isTrue);
    });

    test('takes the time of day off the day it is given', () {
      final run = EsotRun.empty
          .withDive(
            day: DateTime.utc(2026, 3, 1, 9),
            counted: true,
            endDose: 100,
          )
          .withDive(
            day: DateTime.utc(2026, 3, 1, 15),
            counted: true,
            endDose: 150,
          );
      expect(run.days, 1);
      expect(run.countedDays.single, _day(1));
    });
  });

  group('asOf', () {
    test('the next day is the next place in the run', () {
      final run = _days([300, 300]).asOf(_day(3));
      expect(run.days, 2);
      expect(run.dayNumber, 3);
      expect(run.dayCap, 500);
    });

    test('a day already counted keeps its place', () {
      final run = _days([300, 300]).asOf(_day(2));
      expect(run.dayNumber, 2);
    });

    test('after one rest day the run is still open', () {
      final run = _days([300]).asOf(_day(3));
      expect(run.days, 1);
      expect(run.dayNumber, 2);
    });

    test('after two rest days the run is over', () {
      final open = _days([300, 520]).asOf(_day(4));
      expect(open.days, 2);
      final run = _days([300, 520]).asOf(_day(5));
      expect(run.days, 0);
      expect(run.highestDose, 0);
      expect(run.asOfDay, _day(5));
      expect(run.dayNumber, 1);
      expect(run.dayCap, 660);
    });

    test('an empty run is day one', () {
      expect(EsotRun.empty.dayNumber, 1);
      expect(EsotRun.empty.dayCap, 660);
      expect(EsotRun.empty.allowedDays, 7);
      expect(EsotRun.empty.overAllowed, isFalse);
      expect(EsotRun.empty.beyondTable, isFalse);
    });

    test('the eighth day ahead is beyond the table before it is dived', () {
      final run = _days(List.filled(7, 400)).asOf(_day(8));
      expect(run.dayNumber, 8);
      expect(run.beyondTable, isTrue);
    });
  });

  test('copyWith replaces what it is given and can clear the reading day', () {
    final run = _days([300]).asOf(_day(2));
    final raised = run.copyWith(highestDose: 480, includesRebreather: true);
    expect(raised.highestDose, 480);
    expect(raised.includesRebreather, isTrue);
    expect(raised.countedDays, run.countedDays);
    expect(raised.asOfDay, _day(2));
    expect(run.copyWith(clearAsOfDay: true).asOfDay, isNull);
    expect(run.copyWith(), run);
  });
}
