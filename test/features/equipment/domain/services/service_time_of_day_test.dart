import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/equipment/domain/entities/exposure_unit.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/equipment/domain/services/service_time_of_day.dart';

void main() {
  group('service time minutes', () {
    test('round-trip an hour and a minute', () {
      expect(serviceTimeMinutesOf((hour: 12, minute: 30)), 750);
      expect(serviceTimeOf(750), (hour: 12, minute: 30));
      expect(serviceTimeOf(0), (hour: 0, minute: 0));
      expect(serviceTimeOf(1439), (hour: 23, minute: 59));
    });
  });

  group('serviceDay', () {
    test('drops any time of day the value carries', () {
      expect(
        serviceDay(DateTime(2026, 6, 10, 18, 42, 7, 123)),
        DateTime(2026, 6, 10),
      );
    });

    test('reads a UTC instant on its local day', () {
      final local = DateTime(2026, 6, 10, 9, 30);
      expect(serviceDay(local.toUtc()), DateTime(2026, 6, 10));
    });
  });

  group('importedServiceDate', () {
    test('UTC midnight keeps its UTC calendar day', () {
      // DivingLog builds dates as DateTime.utc(y, m, d).
      expect(
        importedServiceDate(DateTime.utc(2026, 6, 10)),
        DateTime(2026, 6, 10),
      );
    });

    test('another instant keeps its local day, as a date only', () {
      final instant = DateTime(2026, 6, 10, 9, 30).toUtc();
      expect(importedServiceDate(instant), DateTime(2026, 6, 10));
      expect(
        importedServiceDate(DateTime(2026, 6, 10, 12, 30)),
        DateTime(2026, 6, 10),
      );
    });
  });

  group('usageCountsFrom', () {
    test('with no time, the start of the day in dive wall clock', () {
      expect(usageCountsFrom(DateTime(2026, 6, 10)), DateTime.utc(2026, 6, 10));
      // Whatever time the stored date carries means nothing.
      expect(
        usageCountsFrom(DateTime(2026, 6, 10, 9)),
        DateTime.utc(2026, 6, 10),
      );
    });

    test('with a time, that wall-clock time on the day', () {
      expect(
        usageCountsFrom(DateTime(2026, 6, 10), timeMinutes: 750),
        DateTime.utc(2026, 6, 10, 12, 30),
      );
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
}
