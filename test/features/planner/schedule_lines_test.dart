import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';

/// A slate prints whole minutes, but travel legs end at odd seconds. The
/// printed durations are differences of the printed runtimes, so the column
/// always adds up to the runtime beside it - the check a diver makes.
PlanScheduleRow _row(
  PlanScheduleRowKind kind,
  double depth,
  int end,
  int dur,
) => PlanScheduleRow(
  kind: kind,
  depthMeters: depth,
  durationSeconds: dur,
  runtimeSeconds: end,
  gasFO2: 0.21,
  gasFHe: 0,
);

void main() {
  test('durations are differences of the rounded runtimes', () {
    // Bottom ends at 35:00; 3:13 to 21 m; 47 s stop snapped to 39:00;
    // 30 s to 18 m; stop to 42:00.
    final lines = scheduleLines([
      _row(PlanScheduleRowKind.descent, 50, 5 * 60, 5 * 60),
      _row(PlanScheduleRowKind.level, 50, 35 * 60, 30 * 60),
      _row(PlanScheduleRowKind.ascent, 21, 35 * 60 + 193, 193),
      _row(PlanScheduleRowKind.stop, 21, 39 * 60, 47),
      _row(PlanScheduleRowKind.ascent, 18, 39 * 60 + 30, 30),
      _row(PlanScheduleRowKind.stop, 18, 42 * 60, 150),
    ]);

    // 39:30 rounds up to 40, so the leg prints 1 min and the 2:30 stop
    // prints 2.
    expect(lines.map((l) => l.runtimeMinutes), [5, 35, 38, 39, 40, 42]);
    expect(lines.map((l) => l.durationMinutes), [5, 30, 3, 1, 1, 2]);
    // The column sums to the last runtime, whatever the seconds did.
    expect(
      lines.fold<int>(0, (sum, l) => sum + l.durationMinutes),
      lines.last.runtimeMinutes,
    );
  });

  test('a leg too short to round to a minute still prints one, and the stop '
      'after it gives the minute back', () {
    // Leave 21 m at 39:00, 20 s to 18 m, hold 1:40 to 41:00. A slate has one
    // unit: the leg prints 1 min (arrive by 40), the stop prints 1 (leave at
    // 41), and the column still sums to 41.
    final lines = scheduleLines([
      _row(PlanScheduleRowKind.stop, 21, 39 * 60, 60),
      _row(PlanScheduleRowKind.ascent, 18, 39 * 60 + 20, 20),
      _row(PlanScheduleRowKind.stop, 18, 41 * 60, 100),
    ]);
    expect(lines.map((l) => l.runtimeMinutes), [39, 40, 41]);
    expect(lines.map((l) => l.durationMinutes), [39, 1, 1]);
  });

  group('a stop shorter than its leg rounds up by (#5929)', () {
    test('still prints the minute it is left at', () {
      // Air, 30 m for 22 min: 25:40 at 12 m, 20 s to 26:00, then the 9 m
      // stop to 27:00. The leg rounded up would take the stop's minute and
      // every line after it would run one late.
      final lines = scheduleLines([
        _row(PlanScheduleRowKind.descent, 30, 100, 100),
        _row(PlanScheduleRowKind.level, 30, 23 * 60 + 40, 22 * 60),
        _row(PlanScheduleRowKind.ascent, 12, 25 * 60 + 40, 120),
        _row(PlanScheduleRowKind.stop, 12, 26 * 60, 20),
        _row(PlanScheduleRowKind.stop, 9, 27 * 60, 30),
        _row(PlanScheduleRowKind.ascent, 0, 30 * 60, 180),
      ]);
      // The leg keeps the two minutes it takes, so the bottom gives way.
      expect(lines.map((l) => l.runtimeMinutes), [2, 23, 25, 26, 27, 30]);
      expect(lines.map((l) => l.durationMinutes), [2, 21, 2, 1, 1, 3]);
    });

    test('prints the stop late rather than the leg faster than planned', () {
      // A 9 m hold to 29:40, 2:10 up to 31:50, 10 s at 3 m. The hold keeps
      // its 30, so a stop printed at 32 would leave the leg one minute.
      final lines = scheduleLines([
        _row(PlanScheduleRowKind.stop, 9, 29 * 60 + 40, 29 * 60 + 40),
        _row(PlanScheduleRowKind.ascent, 3, 31 * 60 + 50, 130),
        _row(PlanScheduleRowKind.stop, 3, 32 * 60, 10),
      ]);
      expect(lines.map((l) => l.runtimeMinutes), [30, 32, 33]);
      expect(lines.map((l) => l.durationMinutes), [30, 2, 1]);
    });

    test('a short leg shares its minute so the one after it keeps its two', () {
      // 20 s to a waypoint of no time, then 2:20 up to a 20 s stop.
      final lines = scheduleLines([
        _row(PlanScheduleRowKind.level, 30, 20 * 60, 20 * 60),
        _row(PlanScheduleRowKind.ascent, 27, 20 * 60 + 20, 20),
        _row(PlanScheduleRowKind.stop, 27, 20 * 60 + 20, 0),
        _row(PlanScheduleRowKind.ascent, 6, 22 * 60 + 40, 140),
        _row(PlanScheduleRowKind.stop, 6, 23 * 60, 20),
      ]);
      expect(lines.map((l) => l.runtimeMinutes), [20, 20, 20, 22, 23]);
      expect(lines.map((l) => l.durationMinutes), [20, 0, 0, 2, 1]);
    });

    test('holds back the bottom too when the leg is under a minute', () {
      // The bottom ends at 17:40 and the leg at 18:10: both have to give way
      // for the stop to print 19.
      final lines = scheduleLines([
        _row(PlanScheduleRowKind.level, 30, 17 * 60 + 40, 17 * 60 + 40),
        _row(PlanScheduleRowKind.ascent, 24, 18 * 60 + 10, 30),
        _row(PlanScheduleRowKind.stop, 24, 19 * 60, 50),
      ]);
      expect(lines.map((l) => l.runtimeMinutes), [17, 18, 19]);
    });

    test('holds back a leg split at a gas switch', () {
      final lines = scheduleLines([
        _row(PlanScheduleRowKind.level, 40, 20 * 60, 20 * 60),
        _row(PlanScheduleRowKind.ascent, 22, 21 * 60 + 40, 100),
        _row(PlanScheduleRowKind.ascent, 15, 22 * 60 + 35, 55),
        _row(PlanScheduleRowKind.stop, 15, 23 * 60, 25),
      ]);
      expect(lines.map((l) => l.runtimeMinutes), [20, 21, 22, 23]);
    });

    test('never prints an authored stop before the minute it ends nearest', () {
      // A 9 m hold to 29:50, 20 s up, the 6 m stop to 31:00. Lowering the
      // hold to 29 would send the diver off it 50 s early, so the leg shares
      // its minute instead.
      final lines = scheduleLines([
        _row(PlanScheduleRowKind.ascent, 9, 24 * 60 + 50, 24 * 60 + 50),
        _row(PlanScheduleRowKind.stop, 9, 29 * 60 + 50, 300),
        _row(PlanScheduleRowKind.ascent, 6, 30 * 60 + 10, 20),
        _row(PlanScheduleRowKind.stop, 6, 31 * 60, 50),
      ]);
      expect(lines.map((l) => l.runtimeMinutes), [25, 30, 30, 31]);
      expect(lines.map((l) => l.durationMinutes), [25, 5, 0, 1]);
    });

    test('a leg within one minute shares it when there is no other', () {
      // The leg starts at 29:00 and ends at 29:20: the 6 m stop to 30:00 is
      // the only line with a minute of its own.
      final lines = scheduleLines([
        _row(PlanScheduleRowKind.stop, 9, 29 * 60, 29 * 60),
        _row(PlanScheduleRowKind.ascent, 6, 29 * 60 + 20, 20),
        _row(PlanScheduleRowKind.stop, 6, 30 * 60, 40),
        _row(PlanScheduleRowKind.stop, 3, 31 * 60, 40),
      ]);
      expect(lines.map((l) => l.runtimeMinutes), [29, 29, 30, 31]);
    });

    test('two stops left in the same minute print one late, not two', () {
      // 17:35 prints 18 and the next stop ends at 18:00. Neither line may
      // take the other's minute, so the second is a minute late, which only
      // ever holds the diver longer.
      final lines = scheduleLines([
        _row(PlanScheduleRowKind.stop, 12, 17 * 60 + 35, 17 * 60 + 35),
        _row(PlanScheduleRowKind.ascent, 9, 17 * 60 + 55, 20),
        _row(PlanScheduleRowKind.stop, 9, 18 * 60, 5),
      ]);
      expect(lines.map((l) => l.runtimeMinutes), [18, 18, 19]);
    });

    test('leaves a leg no short stop follows rounded to the nearest', () {
      final lines = scheduleLines([
        _row(PlanScheduleRowKind.level, 30, 23 * 60 + 40, 23 * 60 + 40),
        _row(PlanScheduleRowKind.ascent, 12, 25 * 60 + 40, 120),
        _row(PlanScheduleRowKind.stop, 12, 27 * 60, 80),
      ]);
      expect(lines.map((l) => l.runtimeMinutes), [24, 26, 27]);
    });
  });

  test('a line with no duration does not invent a minute', () {
    final lines = scheduleLines([
      _row(PlanScheduleRowKind.level, 50, 35 * 60, 30 * 60),
      _row(PlanScheduleRowKind.ascent, 50, 35 * 60, 0),
    ]);
    expect(lines[1].runtimeMinutes, 35);
    expect(lines[1].durationMinutes, 0);
  });

  test('lines that end together print the same runtime', () {
    // 20 s up from 20:00 prints 21, then a level planned for no time at all.
    // It ends at the same second as the leg, so it prints the same minute,
    // whatever kind of line it is, and the lines after it carry on from there.
    for (final kind in [PlanScheduleRowKind.level, PlanScheduleRowKind.stop]) {
      final lines = scheduleLines([
        _row(PlanScheduleRowKind.level, 30, 20 * 60, 20 * 60),
        _row(PlanScheduleRowKind.ascent, 27, 20 * 60 + 20, 20),
        _row(kind, 27, 20 * 60 + 20, 0),
        _row(PlanScheduleRowKind.ascent, 9, 23 * 60, 160),
      ]);
      expect(lines.map((l) => l.runtimeMinutes), [
        20,
        21,
        21,
        23,
      ], reason: '$kind');
      expect(lines.map((l) => l.durationMinutes), [
        20,
        1,
        0,
        2,
      ], reason: '$kind');
    }
  });

  group('a leg after one of seconds', () {
    test('keeps its own minutes, and the short leg shares the one before', () {
      // 20 s up from 20:00 would print 21, and leave 2:00 to 22:20 only one.
      for (final kind in [
        PlanScheduleRowKind.ascent,
        PlanScheduleRowKind.descent,
      ]) {
        final lines = scheduleLines([
          _row(PlanScheduleRowKind.level, 30, 20 * 60, 20 * 60),
          _row(kind, 27, 20 * 60 + 20, 20),
          _row(PlanScheduleRowKind.level, 27, 20 * 60 + 20, 0),
          _row(kind, 9, 22 * 60 + 20, 120),
        ]);
        expect(lines.map((l) => l.runtimeMinutes), [
          20,
          20,
          20,
          22,
        ], reason: '$kind');
        expect(lines.map((l) => l.durationMinutes), [
          20,
          0,
          0,
          2,
        ], reason: '$kind');
      }
    });

    test(
      'takes the minute from the bottom where that ends late in its own',
      () {
        // The bottom ends at 20:40, so it can print 20 and the short leg 21.
        final lines = scheduleLines([
          _row(PlanScheduleRowKind.level, 30, 20 * 60 + 40, 20 * 60 + 40),
          _row(PlanScheduleRowKind.ascent, 27, 21 * 60, 20),
          _row(PlanScheduleRowKind.ascent, 9, 23 * 60, 120),
        ]);
        expect(lines.map((l) => l.runtimeMinutes), [20, 21, 23]);
        expect(lines.map((l) => l.durationMinutes), [20, 1, 2]);
      },
    );

    test('prints a minute late when no line before it can give way', () {
      // Two stops end in minute 19, so the second already prints 20. The leg
      // ends at 21:05, and 21 would leave its 2:00 one minute.
      final lines = scheduleLines([
        _row(PlanScheduleRowKind.stop, 12, 18 * 60 + 40, 18 * 60 + 40),
        _row(PlanScheduleRowKind.stop, 9, 19 * 60 + 5, 25),
        _row(PlanScheduleRowKind.ascent, 3, 21 * 60 + 5, 120),
        _row(PlanScheduleRowKind.stop, 3, 25 * 60, 235),
      ]);
      expect(lines.map((l) => l.runtimeMinutes), [19, 20, 22, 25]);
      expect(lines.map((l) => l.durationMinutes), [19, 1, 2, 3]);
    });

    test('never leaves the first line of the dive without a minute', () {
      // The first descent has no line before it to share a minute with, so
      // the long leg prints a minute late instead.
      final lines = scheduleLines([
        _row(PlanScheduleRowKind.descent, 15, 50, 50),
        _row(PlanScheduleRowKind.level, 15, 60, 10),
        _row(PlanScheduleRowKind.descent, 45, 3 * 60, 120),
      ]);
      expect(lines.map((l) => l.runtimeMinutes), [1, 2, 4]);
      expect(lines.map((l) => l.durationMinutes), [1, 1, 2]);
    });
  });

  test('lines that end together give way to a short stop together', () {
    // 20:40 rounds up to the minute the 9 m stop ends in, so the leg and the
    // level of no time at its end both print a minute lower.
    // The waypoint can be a stop: a flat one on the final ascent is.
    for (final kind in [PlanScheduleRowKind.level, PlanScheduleRowKind.stop]) {
      final lines = scheduleLines([
        _row(PlanScheduleRowKind.level, 30, 19 * 60, 19 * 60),
        _row(PlanScheduleRowKind.ascent, 9, 20 * 60 + 40, 100),
        _row(kind, 9, 20 * 60 + 40, 0),
        _row(PlanScheduleRowKind.stop, 9, 21 * 60, 20),
      ]);
      expect(lines.map((l) => l.runtimeMinutes), [
        19,
        20,
        20,
        21,
      ], reason: '$kind');
      expect(lines.map((l) => l.durationMinutes), [
        19,
        1,
        0,
        1,
      ], reason: '$kind');
    }
  });

  group('durationLabel', () {
    ScheduleLine line({int airBreakSeconds = 0}) => scheduleLines([
      PlanScheduleRow(
        kind: PlanScheduleRowKind.stop,
        depthMeters: 6,
        durationSeconds: 1440,
        runtimeSeconds: 1440,
        gasFO2: 1,
        gasFHe: 0,
        airBreakSeconds: airBreakSeconds,
      ),
    ]).single;

    test('is the printed minutes on a line with no air break', () {
      expect(line().durationLabel(), '24');
    });

    test('adds the break after the minutes it is part of', () {
      expect(line(airBreakSeconds: 360).durationLabel(), '24 (+6)');
    });

    test('closes both numbers with the minute mark', () {
      expect(line(airBreakSeconds: 360).durationLabel('m'), '24m (+6m)');
    });

    test('rounds a part minute of break up', () {
      expect(line(airBreakSeconds: 290).durationLabel(), '24 (+5)');
    });
  });

  test('half a minute rounds up', () {
    expect(ScheduleLine.minutesOf(30), 1);
    expect(ScheduleLine.minutesOf(29), 0);
    expect(ScheduleLine.minutesOf(39 * 60 + 30), 40);
  });

  test('every row kind has a distinct glyph', () {
    final glyphs = PlanScheduleRowKind.values.map(scheduleRowGlyph).toSet();
    expect(glyphs.length, PlanScheduleRowKind.values.length);
  });
}
