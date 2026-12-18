import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/equipment/domain/entities/exposure_unit.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/equipment/domain/services/service_time_of_day.dart';

void main() {
  group('hasStatedServiceTime', () {
    test('a whole-minute time after midnight is stated', () {
      expect(hasStatedServiceTime(DateTime(2026, 6, 10, 12, 30)), isTrue);
    });

    test('local midnight is a date only', () {
      expect(hasStatedServiceTime(DateTime(2026, 6, 10)), isFalse);
    });

    test('a time with seconds or milliseconds is the moment the record '
        'was entered, so it reads as a date only', () {
      expect(hasStatedServiceTime(DateTime(2026, 6, 10, 18, 42, 7)), isFalse);
      expect(
        hasStatedServiceTime(DateTime(2026, 6, 10, 18, 42, 0, 123)),
        isFalse,
      );
      expect(
        hasStatedServiceTime(DateTime(2026, 6, 10, 18, 42, 0, 0, 5)),
        isFalse,
      );
    });
  });

  group('serviceDateWithTime', () {
    test('sets the time of day to the minute', () {
      expect(
        serviceDateWithTime(
          DateTime(2026, 6, 10, 18, 42, 7, 123),
          hour: 9,
          minute: 15,
        ),
        DateTime(2026, 6, 10, 9, 15),
      );
    });

    test('with no time it is the local midnight of the date', () {
      expect(
        serviceDateWithTime(DateTime(2026, 6, 10, 18, 42, 7)),
        DateTime(2026, 6, 10),
      );
    });

    test('the stored value round-trips as stated', () {
      final stored = serviceDateWithTime(
        DateTime(2026, 6, 10),
        hour: 7,
        minute: 5,
      );
      expect(hasStatedServiceTime(stored), isTrue);
      expect(statedServiceTime(stored), (hour: 7, minute: 5));
    });
  });

  group('statedServiceTime', () {
    test('is null for a date only', () {
      expect(statedServiceTime(DateTime(2026, 6, 10)), isNull);
      expect(statedServiceTime(DateTime(2026, 6, 10, 18, 42, 7)), isNull);
    });
  });

  group('usageCountsFrom', () {
    test('a stated time is that wall-clock time, flagged UTC like dive '
        'times', () {
      expect(
        usageCountsFrom(DateTime(2026, 6, 10, 12, 30)),
        DateTime.utc(2026, 6, 10, 12, 30),
      );
    });

    test('a date only is the start of its day in dive wall clock', () {
      expect(usageCountsFrom(DateTime(2026, 6, 10)), DateTime.utc(2026, 6, 10));
      expect(
        usageCountsFrom(DateTime(2026, 6, 10, 18, 42, 7)),
        DateTime.utc(2026, 6, 10),
      );
    });

    test('dateOnly ignores a time even when it is stated', () {
      expect(
        usageCountsFrom(DateTime(2026, 6, 10, 12, 30), dateOnly: true),
        DateTime.utc(2026, 6, 10),
      );
    });

    test('a UTC-flagged instant is read in local time first', () {
      final local = DateTime(2026, 6, 10, 12, 30);
      expect(usageCountsFrom(local.toUtc()), DateTime.utc(2026, 6, 10, 12, 30));
    });
  });

  group('clockCountsUsage', () {
    final t0 = DateTime(2025);
    ServiceKind kind({
      int? days,
      int? dives,
      double? hours,
      Map<ExposureUnit, double> exposure = const {},
    }) => ServiceKind(
      id: 'k',
      name: 'K',
      defaultIntervalDays: days,
      defaultIntervalDives: dives,
      defaultIntervalHours: hours,
      exposureIntervals: exposure,
      createdAt: t0,
      updatedAt: t0,
    );
    ServiceSchedule sched({int? days, int? dives, double? hours}) =>
        ServiceSchedule(
          id: 's',
          equipmentId: 'e',
          serviceKindId: 'k',
          intervalDays: days,
          intervalDives: dives,
          intervalHours: hours,
          createdAt: t0,
          updatedAt: t0,
        );

    test('a kind that counts only days does not', () {
      expect(clockCountsUsage(kind(days: 365)), isFalse);
    });

    test('a kind with a dives, hours or exposure default does', () {
      expect(clockCountsUsage(kind(dives: 100)), isTrue);
      expect(clockCountsUsage(kind(hours: 3)), isTrue);
      expect(
        clockCountsUsage(kind(exposure: {ExposureUnit.coldDives: 20})),
        isTrue,
      );
    });

    test("the item's schedule can add a usage interval", () {
      expect(
        clockCountsUsage(kind(days: 365), schedule: sched(hours: 40)),
        isTrue,
      );
    });

    test('a zero interval counts nothing', () {
      expect(clockCountsUsage(kind(days: 365, dives: 0)), isFalse);
    });
  });

  group('importedServiceDate', () {
    test('UTC midnight is a date only, on its UTC calendar day', () {
      // DivingLog builds dates as DateTime.utc(y, m, d).
      final d = importedServiceDate(DateTime.utc(2026, 6, 10));
      expect(d, DateTime(2026, 6, 10));
      expect(hasStatedServiceTime(d), isFalse);
    });

    test('another UTC instant is a date only, on its local day', () {
      final instant = DateTime(2026, 6, 10, 9, 30).toUtc();
      expect(importedServiceDate(instant), DateTime(2026, 6, 10));
    });

    test('a local time, as a Submersion backup writes it, is kept', () {
      expect(
        importedServiceDate(DateTime(2026, 6, 10, 12, 30)),
        DateTime(2026, 6, 10, 12, 30),
      );
    });
  });
}
