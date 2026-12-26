import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dashboard/presentation/home_panels.dart';
import 'package:submersion/features/dashboard/presentation/providers/home_panel_data.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/domain/entities/service_kind.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/equipment/domain/services/gear_display_names.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

final _now = DateTime(2026, 11, 20);

ServiceClockStatus _clock({
  required DateTime anchor,
  DateTime? dueDate,
  ServiceClockSeverity severity = ServiceClockSeverity.ok,
  int? divesSince,
  int? divesRemaining,
}) => ServiceClockStatus(
  schedule: ServiceSchedule(
    id: 'schedule',
    equipmentId: 'item',
    serviceKindId: 'kind',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  ),
  kind: ServiceKind(
    id: 'kind',
    name: 'Annual service',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  ),
  anchor: anchor,
  dueDate: dueDate,
  divesSinceAnchor: divesSince,
  divesRemaining: divesRemaining,
  severity: severity,
  now: _now,
);

({EquipmentItem item, List<ServiceClockStatus> statuses}) _gear(
  String id,
  List<ServiceClockStatus> statuses,
) => (
  item: EquipmentItem(id: id, name: id, type: EquipmentType.regulator),
  statuses: statuses,
);

void main() {
  group('zeroFilledMonths', () {
    test('gives 12 months ending this month, empty months as zero', () {
      final months = zeroFilledMonths([
        MonthlyDiveCount(year: 2026, month: 1, count: 4),
        MonthlyDiveCount(year: 2025, month: 12, count: 2),
        MonthlyDiveCount(year: 2024, month: 6, count: 9),
      ], _now);
      expect(months.length, 12);
      expect((months.first.year, months.first.month), (2025, 12));
      expect((months.last.year, months.last.month), (2026, 11));
      expect(months.first.count, 2);
      expect(months[1].count, 4);
      expect(months.skip(2).every((m) => m.count == 0), isTrue);
    });
  });

  group('serviceFraction', () {
    test('is the time elapsed through the interval', () {
      final f = serviceFraction(
        _clock(anchor: DateTime(2026, 5, 20), dueDate: DateTime(2027, 5, 20)),
      );
      expect(f, closeTo(0.5, 0.01));
    });

    test('takes the larger of time and dive usage', () {
      final f = serviceFraction(
        _clock(
          anchor: DateTime(2026, 5, 20),
          dueDate: DateTime(2027, 5, 20),
          divesSince: 90,
          divesRemaining: 10,
        ),
      );
      expect(f, closeTo(0.9, 0.001));
    });

    test('overdue is full, and a clock with nothing to measure is empty', () {
      expect(
        serviceFraction(
          _clock(
            anchor: DateTime(2025),
            dueDate: DateTime(2026),
            severity: ServiceClockSeverity.overdue,
          ),
        ),
        1,
      );
      expect(serviceFraction(_clock(anchor: DateTime(2026))), 0);
    });
  });

  group('gearServiceBars', () {
    test('one bar per item, overdue first, then fullest, capped', () {
      final bars = gearServiceBars([
        _gear('bcd', [
          _clock(anchor: DateTime(2026, 8, 20), dueDate: DateTime(2027, 8, 20)),
        ]),
        _gear('reg', [
          _clock(
            anchor: DateTime(2025, 11, 1),
            dueDate: DateTime(2026, 11, 1),
            severity: ServiceClockSeverity.overdue,
          ),
          _clock(anchor: DateTime(2026, 10, 1), dueDate: DateTime(2027, 10, 1)),
        ]),
        _gear('tank', [
          _clock(anchor: DateTime(2026, 2, 20), dueDate: DateTime(2027, 2, 20)),
        ]),
        _gear('none', const []),
      ], max: 2);
      expect(bars.map((b) => b.itemName), ['reg', 'tank']);
      expect(bars.first.fraction, 1);
      expect(bars.first.status.severity, ServiceClockSeverity.overdue);
    });

    test('tells same-named gear apart and names the service due', () {
      ({EquipmentItem item, List<ServiceClockStatus> statuses}) tank(
        String id,
        String serial,
      ) => (
        item: EquipmentItem(
          id: id,
          name: 'HP100',
          type: EquipmentType.tank,
          serialNumber: serial,
        ),
        statuses: [
          _clock(
            anchor: DateTime(2025, 11, 1),
            dueDate: DateTime(2026, 11, 1),
            severity: ServiceClockSeverity.overdue,
          ),
        ],
      );
      final bars = gearServiceBars([
        tank('a', '111'),
        tank('b', '222'),
        // A namesake with no schedule still counts as a namesake.
        (
          item: const EquipmentItem(
            id: 'c',
            name: 'HP100',
            type: EquipmentType.tank,
            serialNumber: '333',
          ),
          statuses: const <ServiceClockStatus>[],
        ),
        _gear('reg', [
          _clock(
            anchor: DateTime(2025, 11, 1),
            dueDate: DateTime(2026, 11, 1),
            severity: ServiceClockSeverity.overdue,
          ),
        ]),
      ]);
      final byId = {for (final b in bars) b.itemId: b};
      expect(byId['a']!.itemName, 'HP100');
      expect(byId['a']!.marks, [const GearSerialMark('111')]);
      expect(byId['b']!.marks, [const GearSerialMark('222')]);
      expect(byId['reg']!.marks, isEmpty);
      expect(byId['a']!.status.kind.name, 'Annual service');
    });

    test('a lone item whose namesake is not due still gets its identifier', () {
      final bars = gearServiceBars([
        (
          item: const EquipmentItem(
            id: 'a',
            name: 'HP100',
            type: EquipmentType.tank,
            serialNumber: '111',
          ),
          statuses: [
            _clock(
              anchor: DateTime(2025, 11, 1),
              dueDate: DateTime(2026, 11, 1),
              severity: ServiceClockSeverity.overdue,
            ),
          ],
        ),
        (
          item: const EquipmentItem(
            id: 'b',
            name: 'HP100',
            type: EquipmentType.tank,
            serialNumber: '222',
          ),
          statuses: const <ServiceClockStatus>[],
        ),
      ]);
      expect(bars.single.itemName, 'HP100');
      expect(bars.single.marks, [const GearSerialMark('111')]);
    });
  });

  group('comingDueItems', () {
    test('mixes sources, soonest first, overdue included, capped', () {
      final items = comingDueItems(
        clocks: [
          _gear('reg', [
            _clock(anchor: DateTime(2026), dueDate: DateTime(2026, 12, 11)),
          ]),
        ],
        insurance: DiverInsurance(
          provider: 'DAN',
          expiryDate: DateTime(2027, 3, 14),
        ),
        certifications: [
          (id: 'c1', name: 'Nitrox', expiry: DateTime(2026, 11, 1)),
        ],
        documents: [
          (
            id: 'd1',
            name: 'Medical',
            expiry: DateTime(2027, 6, 1),
            type: DocumentType.medicalClearance,
          ),
          (
            id: 'd2',
            name: 'Far away',
            expiry: DateTime(2030, 1, 1),
            type: DocumentType.permit,
          ),
        ],
        now: _now,
        max: 3,
      );
      expect(items.map((i) => i.name), ['Nitrox', 'reg', 'DAN']);
      expect(items[1].serviceKind, 'Annual service');
      expect(items.first.serviceKind, isNull);
      expect(items.first.kind, ComingDueKind.certification);
    });

    test('tells same-named gear apart (#5622)', () {
      ({EquipmentItem item, List<ServiceClockStatus> statuses}) tank(
        String id,
        String serial,
        DateTime due,
      ) => (
        item: EquipmentItem(
          id: id,
          name: 'HP100',
          type: EquipmentType.tank,
          serialNumber: serial,
        ),
        statuses: [_clock(anchor: DateTime(2026), dueDate: due)],
      );
      final items = comingDueItems(
        clocks: [
          tank('a', '111', DateTime(2026, 12, 11)),
          tank('b', '222', DateTime(2027, 1, 11)),
        ],
        insurance: null,
        certifications: const [],
        documents: const [],
        now: _now,
      );
      expect(items.map((i) => i.name), ['HP100', 'HP100']);
      expect(items.map((i) => i.marks), [
        [const GearSerialMark('111')],
        [const GearSerialMark('222')],
      ]);
    });

    test('documents and certifications long expired are left out', () {
      final items = comingDueItems(
        clocks: const [],
        insurance: null,
        certifications: [
          (id: 'old', name: 'First aid 2017', expiry: DateTime(2017, 5, 1)),
          (id: 'new', name: 'Nitrox', expiry: DateTime(2026, 10, 1)),
        ],
        documents: [
          (
            id: 'd',
            name: 'Medical',
            expiry: DateTime(2027, 2, 1),
            type: DocumentType.medicalClearance,
          ),
        ],
        now: _now,
      );
      expect(items.map((i) => i.name), ['Nitrox', 'Medical']);
    });

    test('an insurance record with no provider is left out', () {
      final items = comingDueItems(
        clocks: const [],
        insurance: DiverInsurance(expiryDate: DateTime(2027)),
        certifications: const [],
        documents: const [],
        now: _now,
      );
      expect(items, isEmpty);
    });
  });

  group('HomeKeyNumbers.has', () {
    test('a tile with no value is absent', () {
      const n = HomeKeyNumbers(careerDives: 0, careerTimeSeconds: 0);
      expect(n.has(HomeKeyNumber.dives), isTrue);
      expect(n.has(HomeKeyNumber.timeUnder), isTrue);
      expect(n.has(HomeKeyNumber.lastDive), isFalse);
      expect(n.has(HomeKeyNumber.avgSac), isFalse);
      expect(n.has(HomeKeyNumber.nextTrip), isFalse);
      expect(n.has(HomeKeyNumber.species), isFalse);
    });
  });

  group('homeRecentDays', () {
    test('one count per day, oldest first, ending today', () {
      final days = homeRecentDays({
        DateTime(2026, 11, 20): 2,
        DateTime(2026, 10, 22): 1,
        DateTime(2026, 10, 21): 5,
      }, _now);
      expect(days, hasLength(30));
      expect(days.last, 2);
      expect(days.first, 1);
      expect(days.where((n) => n > 0), hasLength(2));
    });

    test('marks the last dive\'s day when the counts leave it out', () {
      // A dive excluded from the statistics is still the last dive.
      expect(homeRecentDays(const {}, _now, daysSinceLastDive: 3)[26], 1);
      expect(
        homeRecentDays(
          {DateTime(2026, 11, 17): 4},
          _now,
          daysSinceLastDive: 3,
        )[26],
        4,
      );
      // Before the strip, or dated ahead of today: nothing to mark.
      for (final days in [30, 400, -1, null]) {
        expect(
          homeRecentDays(const {}, _now, daysSinceLastDive: days),
          everyElement(0),
        );
      }
    });

    test('crosses a daylight saving change without losing a day', () {
      // Stepped by calendar day, not by 24 hours.
      final days = homeRecentDays({
        for (var d = 1; d <= 31; d++) DateTime(2026, 3, d): 1,
      }, DateTime(2026, 3, 31, 22));
      expect(days, everyElement(1));
    });
  });

  group('HomeKeyNumbers.newSpeciesShare', () {
    HomeKeyNumbers n(int? species, int? fresh) => HomeKeyNumbers(
      careerDives: 1,
      careerTimeSeconds: 1,
      species: species,
      newSpeciesThisYear: fresh,
    );

    test('is this year\'s share of every species seen', () {
      expect(n(400, 100).newSpeciesShare, 0.25);
      expect(n(8, 8).newSpeciesShare, 1);
      expect(n(8, 0).newSpeciesShare, 0);
    });

    test('is unknown without both counts', () {
      expect(n(null, 3).newSpeciesShare, isNull);
      expect(n(0, 0).newSpeciesShare, isNull);
      expect(n(8, null).newSpeciesShare, isNull);
    });
  });

  group('HomeKeyNumbers.tripProgress', () {
    double? progress({int? since, DateTime? start, bool trip = true}) =>
        withClock(
          Clock.fixed(_now),
          () => HomeKeyNumbers(
            careerDives: 1,
            careerTimeSeconds: 1,
            daysSinceLastDive: since,
            nextTrip: !trip
                ? null
                : Trip(
                    id: 't',
                    name: 'Roatan',
                    startDate: start,
                    endDate: start,
                    createdAt: _now,
                    updatedAt: _now,
                  ),
          ).tripProgress,
        );

    test('is how far today is from the last dive to the trip', () {
      expect(progress(since: 10, start: DateTime(2026, 12, 20)), 0.25);
      expect(progress(since: 0, start: DateTime(2026, 12, 20)), 0);
      expect(progress(since: 10, start: _now), 1);
      expect(progress(since: 0, start: _now), 1);
    });

    test('a last dive dated ahead of today starts the track', () {
      expect(progress(since: -3, start: DateTime(2026, 12, 20)), 0);
    });

    test('is unknown without a trip or a last dive', () {
      expect(progress(since: 10, trip: false), isNull);
      expect(progress(start: DateTime(2026, 12, 20)), isNull);
    });
  });

  group('averageOf', () {
    test('averages, and is null when empty', () {
      expect(averageOf(const [10, 20]), 15);
      expect(averageOf(const []), isNull);
    });
  });
}
