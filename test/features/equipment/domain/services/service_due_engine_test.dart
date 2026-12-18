import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/exposure_thresholds.dart';
import 'package:submersion/features/equipment/domain/entities/exposure_unit.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/domain/entities/service_record.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/equipment/domain/services/exposure_classifier.dart';
import 'package:submersion/features/equipment/domain/services/service_due_engine.dart';

void main() {
  const engine = ServiceDueEngine();
  final t0 = DateTime(2025, 1, 1);
  final now = DateTime(2026, 7, 16);

  ServiceKind hydro() => ServiceKind(
    id: 'hydro',
    name: 'Hydro',
    defaultIntervalDays: 1825,
    applicableTypes: const [EquipmentType.tank],
    isBuiltIn: true,
    createdAt: t0,
    updatedAt: t0,
  );
  ServiceKind regService() => ServiceKind(
    id: 'regulator-service',
    name: 'Reg service',
    defaultIntervalDays: 365,
    defaultIntervalDives: 100,
    applicableTypes: const [EquipmentType.regulator],
    isBuiltIn: true,
    createdAt: t0,
    updatedAt: t0,
  );
  ServiceSchedule sched(
    String kindId, {
    int? days,
    int? dives,
    double? hours,
    DateTime? anchor,
    DateTime? setAt,
    bool enabled = true,
  }) => ServiceSchedule(
    id: 's-$kindId',
    equipmentId: 'e1',
    serviceKindId: kindId,
    intervalDays: days,
    intervalDives: dives,
    intervalHours: hours,
    anchorDate: anchor,
    anchorSetAt: setAt,
    enabled: enabled,
    createdAt: t0,
    updatedAt: t0,
  );

  /// [loggedAt] is when the record was written, which is what decides
  /// whether it came after a baseline; it defaults to the service date.
  ServiceRecord record(
    String kindId,
    DateTime date, {
    DateTime? loggedAt,
    int? timeMinutes,
  }) => ServiceRecord(
    id: 'r-$kindId-${date.millisecondsSinceEpoch}-$timeMinutes',
    equipmentId: 'e1',
    serviceCategory: ServiceCategory.other,
    serviceKindId: kindId,
    serviceDate: date,
    serviceTimeMinutes: timeMinutes,
    createdAt: loggedAt ?? date,
    updatedAt: loggedAt ?? date,
  );

  List<ServiceClockStatus> run({
    required List<ServiceSchedule> schedules,
    List<ServiceKind> kinds = const [],
    List<ServiceRecord> records = const [],
    List<DiveUsageSample> usage = const [],
    DateTime? purchaseDate,
  }) => engine.evaluate(
    schedules: schedules,
    kindsById: {for (final k in kinds) k.id: k},
    records: records,
    usage: usage,
    purchaseDate: purchaseDate,
    equipmentCreatedAt: t0,
    dueSoonWindowDays: 30,
    now: now,
  );

  test('date trigger: anchor from newest matching record', () {
    final statuses = run(
      schedules: [sched('hydro')],
      kinds: [hydro()],
      records: [
        record('hydro', DateTime(2022, 6, 1)),
        record('hydro', DateTime(2024, 6, 1)), // newest wins
      ],
    );
    expect(statuses.single.anchor, DateTime(2024, 6, 1));
    expect(
      statuses.single.dueDate,
      DateTime(2024, 6, 1).add(const Duration(days: 1825)),
    );
    expect(statuses.single.severity, ServiceClockSeverity.ok);
  });

  test('anchor fallback chain: anchorDate, purchaseDate, createdAt', () {
    expect(
      run(
        schedules: [sched('hydro', anchor: DateTime(2023, 3, 1))],
        kinds: [hydro()],
      ).single.anchor,
      DateTime(2023, 3, 1),
    );
    expect(
      run(
        schedules: [sched('hydro')],
        kinds: [hydro()],
        purchaseDate: DateTime(2024, 2, 2),
      ).single.anchor,
      DateTime(2024, 2, 2),
    );
    expect(
      run(schedules: [sched('hydro')], kinds: [hydro()]).single.anchor,
      t0,
    );
  });

  group('baseline date against service records', () {
    final baseline = DateTime(2025, 7, 1);
    final setAt = DateTime(2026, 7, 15, 12);
    final dives = [
      DiveUsageSample(date: DateTime(2025, 9, 1), durationSeconds: 3600),
      DiveUsageSample(date: DateTime(2026, 3, 1), durationSeconds: 3600),
    ];

    List<ServiceClockStatus> regRun({
      DateTime? baselineSetAt,
      required List<ServiceRecord> records,
    }) => run(
      schedules: [
        sched('regulator-service', anchor: baseline, setAt: baselineSetAt),
      ],
      kinds: [regService()],
      records: records,
      usage: dives,
    );

    test('a baseline set after a newer service was logged wins', () {
      // The reported bug: a service logged the day before the diver set a
      // baseline a year back silently outranked it, so the clock read "100
      // of 100 dives, 0 left".
      final statuses = regRun(
        baselineSetAt: setAt,
        records: [
          record(
            'regulator-service',
            DateTime(2026, 7, 14),
            loggedAt: DateTime(2026, 7, 14, 9),
          ),
        ],
      );
      expect(statuses.single.anchor, baseline);
      expect(statuses.single.usageByUnit[ExposureUnit.dives]!.since, 2);
    });

    test('a service logged after the baseline and dated on or after it '
        'takes over', () {
      final statuses = regRun(
        baselineSetAt: setAt,
        records: [
          record(
            'regulator-service',
            DateTime(2025, 7, 1),
            loggedAt: DateTime(2026, 7, 15, 13),
          ),
        ],
      );
      expect(statuses.single.anchor, DateTime(2025, 7, 1));
      final later = regRun(
        baselineSetAt: setAt,
        records: [
          record(
            'regulator-service',
            DateTime(2026, 1, 1),
            loggedAt: DateTime(2026, 7, 15, 13),
          ),
        ],
      );
      expect(later.single.anchor, DateTime(2026, 1, 1));
      expect(later.single.usageByUnit[ExposureUnit.dives]!.since, 1);
    });

    test('a backdated service logged after the baseline leaves it', () {
      final statuses = regRun(
        baselineSetAt: setAt,
        records: [
          record(
            'regulator-service',
            DateTime(2024, 1, 1),
            loggedAt: DateTime(2026, 7, 15, 13),
          ),
        ],
      );
      expect(statuses.single.anchor, baseline);
    });

    test('once taken over, the clock counts from the newest record', () {
      final statuses = regRun(
        baselineSetAt: setAt,
        records: [
          record(
            'regulator-service',
            DateTime(2026, 2, 1),
            loggedAt: DateTime(2026, 7, 15, 13),
          ),
          record(
            'regulator-service',
            DateTime(2026, 4, 1),
            loggedAt: DateTime(2026, 7, 1),
          ),
        ],
      );
      expect(statuses.single.anchor, DateTime(2026, 4, 1));
    });

    test('a baseline with no set time keeps the pre-v213 rule: any record '
        'of the kind wins', () {
      // Every baseline set before v213, and every legacy clock, carries no
      // set time; those clocks must read exactly as they did.
      final newer = regRun(
        records: [record('regulator-service', DateTime(2026, 1, 1))],
      );
      expect(newer.single.anchor, DateTime(2026, 1, 1));
      final older = regRun(
        records: [record('regulator-service', DateTime(2020, 1, 1))],
      );
      expect(older.single.anchor, DateTime(2020, 1, 1));
      expect(regRun(records: const []).single.anchor, baseline);
    });

    test('a record of another kind never takes a clock over', () {
      final statuses = regRun(
        records: [
          record('hydro', DateTime(2026, 1, 1)),
          record(
            'hydro',
            DateTime(2026, 2, 1),
            loggedAt: DateTime(2026, 7, 16),
          ),
        ],
      );
      expect(statuses.single.anchor, baseline);
    });
  });

  group('baselineInEffect', () {
    final baseline = DateTime(2025, 7, 1);
    final setAt = DateTime(2026, 7, 15, 12);

    bool inEffect(DateTime? setTime, List<ServiceRecord> records) =>
        baselineInEffect(
          serviceKindId: 'hydro',
          baseline: baseline,
          baselineSetAt: setTime,
          records: records,
        );

    test('no baseline is never in effect', () {
      expect(
        baselineInEffect(
          serviceKindId: 'hydro',
          baseline: null,
          baselineSetAt: null,
          records: const [],
        ),
        isFalse,
      );
    });

    test('a baseline outranks a record logged before it was set', () {
      expect(
        inEffect(setAt, [
          record('hydro', DateTime(2026, 7, 1), loggedAt: DateTime(2026, 7, 1)),
        ]),
        isTrue,
      );
    });

    test('a later record dated on or after it takes over', () {
      expect(
        inEffect(setAt, [
          record('hydro', DateTime(2026, 1, 1), loggedAt: DateTime(2026, 8)),
        ]),
        isFalse,
      );
    });

    test('a baseline with no set time goes to any record of the kind', () {
      expect(inEffect(null, [record('hydro', DateTime(2020, 1, 1))]), isFalse);
      expect(inEffect(null, [record('vip', DateTime(2020, 1, 1))]), isTrue);
    });
  });

  test('overdue when date trigger passed', () {
    final statuses = run(
      schedules: [sched('hydro', anchor: DateTime(2021, 1, 1))],
      kinds: [hydro()],
    );
    expect(statuses.single.severity, ServiceClockSeverity.overdue);
    expect(statuses.single.daysUntilDue, isNegative);
  });

  test('at the exact due instant reads dueSoon, not overdue', () {
    // Regression: the date trigger must become overdue strictly AFTER the due
    // date (now.isAfter), matching legacy EquipmentItem.isServiceDue. At the
    // exact due instant it should still read dueSoon (within the window).
    final anchor = now.subtract(const Duration(days: 1825)); // due == now
    final statuses = run(
      schedules: [sched('hydro', anchor: anchor)],
      kinds: [hydro()],
    );
    expect(statuses.single.dueDate, now);
    expect(statuses.single.severity, ServiceClockSeverity.dueSoon);
  });

  test('dueSoon when date within window', () {
    // due = anchor + 1825d; pick anchor so due lands 20 days from now.
    final anchor = now.add(const Duration(days: 20 - 1825));
    final statuses = run(
      schedules: [sched('hydro', anchor: anchor)],
      kinds: [hydro()],
    );
    expect(statuses.single.severity, ServiceClockSeverity.dueSoon);
  });

  test('whichever comes first: dive trigger overdue beats healthy date', () {
    final usage = List.generate(
      100,
      (i) => DiveUsageSample(
        date: DateTime(2026, 1, 1).add(Duration(days: i)),
        durationSeconds: 3600,
      ),
    );
    final statuses = run(
      schedules: [sched('regulator-service', anchor: DateTime(2025, 12, 1))],
      kinds: [regService()],
      usage: usage,
    );
    // Date due is 2026-11-30 (fine) but 100 of 100 dives are used up.
    expect(statuses.single.divesSinceAnchor, 100);
    expect(statuses.single.divesRemaining, 0);
    expect(statuses.single.severity, ServiceClockSeverity.overdue);
  });

  test('usage dueSoon at 10 percent remaining', () {
    final usage = List.generate(
      91,
      (i) => DiveUsageSample(
        date: DateTime(2026, 1, 1).add(Duration(hours: i)),
        durationSeconds: 3600,
      ),
    );
    final statuses = run(
      schedules: [sched('regulator-service', anchor: DateTime(2025, 12, 1))],
      kinds: [regService()],
      usage: usage,
    );
    expect(statuses.single.divesRemaining, 9);
    expect(statuses.single.severity, ServiceClockSeverity.dueSoon);
  });

  test('hours trigger', () {
    final usage = [
      DiveUsageSample(date: DateTime(2026, 2, 1), durationSeconds: 7200),
      DiveUsageSample(date: DateTime(2026, 3, 1), durationSeconds: 5400),
    ];
    final statuses = run(
      schedules: [
        sched('regulator-service', hours: 3.0, anchor: DateTime(2026, 1, 1)),
      ],
      kinds: [regService()],
      usage: usage,
    );
    expect(statuses.single.hoursSinceAnchor, closeTo(3.5, 0.001));
    expect(statuses.single.severity, ServiceClockSeverity.overdue);
  });

  test('usage before anchor does not count', () {
    final usage = [
      DiveUsageSample(date: DateTime(2025, 1, 1), durationSeconds: 3600),
      DiveUsageSample(date: DateTime(2026, 2, 1), durationSeconds: 3600),
    ];
    final statuses = run(
      schedules: [sched('regulator-service', anchor: DateTime(2026, 1, 1))],
      kinds: [regService()],
      usage: usage,
    );
    expect(statuses.single.divesSinceAnchor, 1);
  });

  test('disabled, missing-kind, and no-trigger schedules are skipped', () {
    final noTriggerKind = ServiceKind(
      id: 'general-service',
      name: 'General service',
      isBuiltIn: true,
      createdAt: t0,
      updatedAt: t0,
    );
    final statuses = run(
      schedules: [
        sched('hydro', enabled: false),
        sched('unknown-kind'),
        sched('general-service'),
      ],
      kinds: [hydro(), noTriggerKind],
    );
    expect(statuses, isEmpty);
  });

  test('sorted overdue first, then soonest due date', () {
    final statuses = run(
      schedules: [
        sched('hydro', anchor: now.subtract(const Duration(days: 1800))),
        sched('regulator-service', anchor: DateTime(2020, 1, 1)),
      ],
      kinds: [hydro(), regService()],
    );
    expect(statuses.first.kind.id, 'regulator-service'); // overdue
    expect(statuses.first.severity, ServiceClockSeverity.overdue);
  });

  group('exposure units', () {
    ServiceKind regWithCold() => ServiceKind(
      id: 'regulator-service',
      name: 'Reg service',
      defaultIntervalDays: 365,
      exposureIntervals: const {ExposureUnit.coldDives: 3},
      applicableTypes: const [EquipmentType.regulator],
      isBuiltIn: true,
      createdAt: t0,
      updatedAt: t0,
    );
    EquipmentExposureSample cold(int daysAfterT0) => EquipmentExposureSample(
      date: t0.add(Duration(days: daysAfterT0)),
      durationSeconds: 3600,
      minTemperature: 4,
    );
    EquipmentExposureSample warm(int daysAfterT0) => EquipmentExposureSample(
      date: t0.add(Duration(days: daysAfterT0)),
      durationSeconds: 3600,
      minTemperature: 24,
    );

    test('a kind-level cold-dive interval counts only cold dives', () {
      final statuses = engine.evaluate(
        schedules: [sched('regulator-service')],
        kindsById: {'regulator-service': regWithCold()},
        records: const [],
        usage: [cold(10), warm(20), cold(30)],
        purchaseDate: t0,
        equipmentCreatedAt: t0,
        dueSoonWindowDays: 30,
        now: t0.add(const Duration(days: 40)),
      );
      final usage = statuses.single.usageByUnit[ExposureUnit.coldDives]!;
      expect(usage.interval, 3);
      expect(usage.since, 2);
      expect(usage.remaining, 1);
      expect(statuses.single.severity, ServiceClockSeverity.dueSoon);
    });

    test('a schedule override beats the kind default and can go overdue', () {
      final schedule = sched(
        'regulator-service',
      ).copyWith(exposureIntervals: const {ExposureUnit.coldDives: 2});
      final statuses = engine.evaluate(
        schedules: [schedule],
        kindsById: {'regulator-service': regWithCold()},
        records: const [],
        usage: [cold(10), cold(20)],
        purchaseDate: t0,
        equipmentCreatedAt: t0,
        dueSoonWindowDays: 30,
        now: t0.add(const Duration(days: 40)),
      );
      expect(statuses.single.usageByUnit[ExposureUnit.coldDives]!.remaining, 0);
      expect(statuses.single.severity, ServiceClockSeverity.overdue);
    });

    test('a service record resets every unit', () {
      final statuses = engine.evaluate(
        schedules: [sched('regulator-service')],
        kindsById: {'regulator-service': regWithCold()},
        records: [
          record('regulator-service', t0.add(const Duration(days: 25))),
        ],
        usage: [cold(10), cold(20), cold(30)],
        purchaseDate: t0,
        equipmentCreatedAt: t0,
        dueSoonWindowDays: 30,
        now: t0.add(const Duration(days: 40)),
      );
      expect(statuses.single.usageByUnit[ExposureUnit.coldDives]!.since, 1);
    });

    test('the classifier is injectable', () {
      final statuses = engine.evaluate(
        schedules: [sched('regulator-service')],
        kindsById: {'regulator-service': regWithCold()},
        records: const [],
        usage: [warm(10)],
        classifier: const ExposureClassifier(
          thresholds: ExposureThresholds(coldWaterC: 25),
        ),
        purchaseDate: t0,
        equipmentCreatedAt: t0,
        dueSoonWindowDays: 30,
        now: t0.add(const Duration(days: 40)),
      );
      expect(statuses.single.usageByUnit[ExposureUnit.coldDives]!.since, 1);
    });

    test('legacy dives and hours still evaluate through the map', () {
      final statuses = engine.evaluate(
        schedules: [sched('regulator-service', dives: 10, hours: 5)],
        kindsById: {'regulator-service': regWithCold()},
        records: const [],
        usage: [cold(10), warm(20)],
        purchaseDate: t0,
        equipmentCreatedAt: t0,
        dueSoonWindowDays: 30,
        now: t0.add(const Duration(days: 40)),
      );
      final s = statuses.single;
      expect(s.divesSinceAnchor, 2);
      expect(s.divesRemaining, 8);
      expect(s.hoursSinceAnchor, closeTo(2, 1e-9));
      expect(s.hoursRemaining, closeTo(3, 1e-9));
    });
  });

  // Issue #5851: dives are wall clock flagged UTC; a service is a local
  // date, with a time of day only when the diver set one.
  group('the service day', () {
    DiveUsageSample hourAt(int day, int hour, [int minute = 0]) =>
        DiveUsageSample(
          date: DateTime.utc(2026, 6, day, hour, minute),
          durationSeconds: 3600,
        );
    final day = [
      hourAt(9, 23), // the evening before
      hourAt(10, 0), // on the stroke of midnight
      hourAt(10, 8),
      hourAt(10, 13),
    ];
    List<ServiceClockStatus> repackedOn(
      DateTime serviceDate, {
      int? timeMinutes,
    }) => run(
      schedules: [sched('regulator-service', hours: 3.0)],
      kinds: [regService()],
      records: [
        record('regulator-service', serviceDate, timeMinutes: timeMinutes),
      ],
      usage: day,
    );

    test('a service with no time counts every dive on its day and none '
        'from the day before, in any time zone', () {
      expect(
        repackedOn(DateTime(2026, 6, 10)).single.hoursSinceAnchor,
        closeTo(3.0, 1e-9),
      );
    });

    test('a service with a time counts the dives from that time on', () {
      expect(
        repackedOn(
          DateTime(2026, 6, 10),
          timeMinutes: 12 * 60 + 30,
        ).single.hoursSinceAnchor,
        closeTo(1.0, 1e-9),
      );
    });

    test('a dive starting at the stated time counts', () {
      expect(
        repackedOn(
          DateTime(2026, 6, 10),
          timeMinutes: 13 * 60,
        ).single.hoursSinceAnchor,
        closeTo(1.0, 1e-9),
      );
    });

    test('the time of day inside a service date states nothing: older builds '
        'saved the moment of entry, and local midnight from another zone '
        'reads as a whole hour', () {
      for (final date in [
        DateTime(2026, 6, 10, 18, 42, 7, 123),
        DateTime(2026, 6, 10, 9),
      ]) {
        expect(
          repackedOn(date).single.hoursSinceAnchor,
          closeTo(3.0, 1e-9),
          reason: '$date',
        );
      }
    });

    test('a days clock is due from the start of its day, whatever time '
        'the stored date carries', () {
      final statuses = run(
        schedules: [sched('hydro', days: 30)],
        kinds: [hydro()],
        records: [record('hydro', DateTime(2026, 6, 10, 18, 42, 7, 123))],
      );
      expect(statuses.single.anchor, DateTime(2026, 6, 10));
      expect(statuses.single.dueDate, DateTime(2026, 7, 10));
    });

    test('a days clock stays on its calendar day across a DST change', () {
      // June to November crosses a fall-back in the north and a spring
      // forward in the south: a fixed 150 x 24 h lands at 23:00 the day
      // before, or at 01:00, instead of the start of the due day.
      final statuses = run(
        schedules: [sched('hydro', days: 150)],
        kinds: [hydro()],
        records: [record('hydro', DateTime(2026, 6, 10))],
      );
      expect(statuses.single.dueDate, DateTime(2026, 11, 7));
    });

    test('of two untimed services on one day, the later saved is newest, '
        'as before #5851', () {
      final early = record('hydro', DateTime(2026, 6, 10, 8, 0, 0, 100));
      final late = record('hydro', DateTime(2026, 6, 10, 18, 0, 0, 100));
      expect(newestServiceRecord('hydro', [early, late]), same(late));
      expect(newestServiceRecord('hydro', [late, early]), same(late));
      expect(newestServiceRecord('other', [early, late]), isNull);
    });

    test('of two services on one day, the later time counts', () {
      final statuses = run(
        schedules: [sched('regulator-service', hours: 3.0)],
        kinds: [regService()],
        records: [
          record('regulator-service', DateTime(2026, 6, 10), timeMinutes: 750),
          record('regulator-service', DateTime(2026, 6, 10), timeMinutes: 480),
          record('regulator-service', DateTime(2026, 6, 10)),
        ],
        usage: day,
      );
      expect(statuses.single.hoursSinceAnchor, closeTo(1.0, 1e-9));
    });

    test('a baseline counts every dive on its day', () {
      final statuses = run(
        schedules: [
          sched(
            'regulator-service',
            hours: 3.0,
            anchor: DateTime(2026, 6, 10),
            setAt: DateTime(2026, 6, 10, 20),
          ),
        ],
        kinds: [regService()],
        usage: day,
      );
      expect(statuses.single.hoursSinceAnchor, closeTo(3.0, 1e-9));
    });

    test('a baseline is a date: a time it carries never splits its day', () {
      // A baseline copied from an imported lastServiceDate can be UTC
      // midnight, a whole minute that is not local midnight.
      final statuses = run(
        schedules: [
          sched(
            'regulator-service',
            hours: 3.0,
            anchor: DateTime(2026, 6, 10, 10),
            setAt: DateTime(2026, 6, 10, 20),
          ),
        ],
        kinds: [regService()],
        usage: day,
      );
      expect(statuses.single.hoursSinceAnchor, closeTo(3.0, 1e-9));
    });

    test('an item added during the day counts every dive on that day', () {
      final statuses = engine.evaluate(
        schedules: [sched('regulator-service', hours: 3.0)],
        kindsById: {'regulator-service': regService()},
        records: const [],
        usage: day,
        equipmentCreatedAt: DateTime(2026, 6, 10, 14, 5),
        dueSoonWindowDays: 30,
        now: now,
      );
      expect(statuses.single.hoursSinceAnchor, closeTo(3.0, 1e-9));
    });
  });
}
