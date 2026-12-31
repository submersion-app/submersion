import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dashboard/presentation/providers/gauge_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/trips/domain/entities/itinerary_day.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/services/planned_dive_day.dart';
import 'package:submersion/features/trips/domain/services/trip_date_stretch.dart';
import 'package:submersion/features/trips/domain/services/trip_expected_dives.dart';
import 'package:submersion/features/trips/domain/services/trip_for_dive_date.dart';
import 'package:submersion/features/trips/domain/services/trip_order.dart';
import 'package:submersion/features/trips/domain/services/trip_story_builder.dart';
import 'package:submersion/features/trips/presentation/editing/trip_edit_fields.dart';
import 'package:submersion/features/trips/presentation/editing/trip_itinerary_sitting.dart';
import 'package:submersion/features/trips/presentation/helpers/trip_list_rows.dart';
import 'package:submersion/features/trips/presentation/providers/trip_equipment_providers.dart';

/// How the date-driven services treat a trip not dated yet (issue #5287):
/// it covers no day, is never next or upcoming, and gets its dates from its
/// dives when it has any.
void main() {
  final made = DateTime(2026, 12, 1);
  Trip undated(String id, {String? name, DateTime? createdAt}) => Trip(
    id: id,
    name: name ?? id,
    createdAt: createdAt ?? made,
    updatedAt: made,
  );
  Trip dated(String id, DateTime start, DateTime end) => Trip(
    id: id,
    name: id,
    startDate: start,
    endDate: end,
    createdAt: made,
    updatedAt: made,
  );
  TripListRow row(Trip t) => TripListRow(item: TripWithStats(trip: t));

  test('a dive day never falls in a trip with no dates', () {
    final bonaire = dated(
      'bonaire',
      DateTime(2027, 3, 1),
      DateTime(2027, 3, 8),
    );
    final dive = DateTime.utc(2027, 3, 3, 10);
    expect(tripForDiveDate(dive, [undated('dream')]), isNull);
    expect(tripForDiveDate(dive, [undated('dream'), bonaire]), bonaire);
  });

  test('an undated trip stretches to the days of its dives', () {
    final range = coveringRange(
      start: null,
      end: null,
      diveDateTimes: [
        DateTime.utc(2027, 3, 7, 6),
        DateTime.utc(2027, 3, 3, 22),
      ],
    );
    expect(range, (start: DateTime(2027, 3, 3), end: DateTime(2027, 3, 7)));
    expect(
      coveringRange(start: null, end: null, diveDateTimes: const []),
      isNull,
    );
  });

  test('a trip with no dates is never the next trip', () {
    final now = DateTime(2026, 12, 12);
    final soon = dated('soon', DateTime(2027, 1, 5), DateTime(2027, 1, 9));
    expect(nextUpcomingTrip([undated('dream')], now), isNull);
    expect(nextUpcomingTrip([undated('dream'), soon], now), soon);
  });

  test('a dive planned from a trip with no dates is planned for today', () {
    final today = DateTime(2026, 12, 12);
    expect(plannedDiveDayForTrip(undated('dream'), today), today);
  });

  test('expected dives need the trip days for a per-day target', () {
    final trip = undated('dream').copyWith(divesPerDayTarget: 3);
    expect(expectedTripDives(trip, loggedDives: 0), isNull);
    expect(
      expectedTripDives(trip.copyWith(expectedDives: 12), loggedDives: 0),
      12,
    );
  });

  test('undated trips sort after dated ones, by name then creation', () {
    final a = undated('a', name: 'Raja Ampat', createdAt: DateTime(2026, 2));
    final b = undated('b', name: 'Raja Ampat', createdAt: DateTime(2026, 1));
    final c = undated('c', name: 'Alor');
    final e = undated('e', name: 'Élan Atoll');
    final f = undated('f', name: 'Fiji');
    final d = dated('d', DateTime(2027, 3, 1), DateTime(2027, 3, 8));
    final sorted = [a, f, b, e, c, d]..sort(compareTripStarts);
    // Accents fold: Élan sorts with the E's, before Fiji, not after Raja.
    expect(sorted.map((t) => t.id), ['d', 'c', 'e', 'f', 'b', 'a']);
  });

  group('trip list sections', () {
    final today = DateTime(2026, 12, 12);

    test('undated first, upcoming soonest first, then past', () {
      final groups = tripRowGroups([
        row(dated('past', DateTime(2026, 9, 1), DateTime(2026, 9, 8))),
        row(undated('zz', name: 'Zanzibar')),
        row(dated('later', DateTime(2027, 6, 1), DateTime(2027, 6, 8))),
        row(undated('aa', name: 'Alor')),
        row(dated('sooner', DateTime(2027, 1, 1), DateTime(2027, 1, 8))),
      ]);
      final sections = sectionTripGroups(groups, today);
      List<String> ids(List<List<TripListRow>> g) => [
        for (final x in g) x.first.item.trip.id,
      ];
      expect(ids(sections.undated), ['aa', 'zz']);
      expect(ids(sections.inProgress), isEmpty);
      expect(ids(sections.upcoming), ['sooner', 'later']);
      expect(ids(sections.past), ['past']);
    });

    test('a running trip is in progress, not upcoming (#5710)', () {
      final groups = tripRowGroups([
        row(dated('ended', DateTime(2026, 12, 1), DateTime(2026, 12, 11))),
        row(dated('lastDay', DateTime(2026, 12, 5), DateTime(2026, 12, 12))),
        row(dated('next', DateTime(2026, 12, 13), DateTime(2026, 12, 20))),
        row(dated('running', DateTime(2026, 12, 1), DateTime(2026, 12, 20))),
        row(dated('firstDay', DateTime(2026, 12, 12), DateTime(2026, 12, 19))),
      ]);
      final sections = sectionTripGroups(groups, today);
      List<String> ids(List<List<TripListRow>> g) => [
        for (final x in g) x.first.item.trip.id,
      ];
      // First and last day count as in progress; soonest start first.
      expect(ids(sections.inProgress), ['running', 'lastDay', 'firstDay']);
      expect(ids(sections.upcoming), ['next']);
      expect(ids(sections.past), ['ended']);
    });

    test('a side trip stays with its running larger trip', () {
      final parent = dated('p', DateTime(2026, 12, 1), DateTime(2026, 12, 30));
      final later = dated(
        'later',
        DateTime(2026, 12, 20),
        DateTime(2026, 12, 22),
      ).copyWith(parentTripId: 'p');
      final all = {
        for (final t in [parent, later]) t.id: t,
      };
      final groups = tripRowGroups(
        nestTripRows([
          for (final t in [parent, later]) TripWithStats(trip: t),
        ], all),
      );
      final sections = sectionTripGroups(groups, today);
      expect(sections.upcoming, isEmpty);
      expect(sections.inProgress.single.map((r) => r.item.trip.id), [
        'p',
        'later',
      ]);
    });

    test('an undated side trip nests after its dated siblings', () {
      final parent = dated('p', DateTime(2027, 3, 1), DateTime(2027, 3, 20));
      final early = dated(
        'early',
        DateTime(2027, 3, 2),
        DateTime(2027, 3, 4),
      ).copyWith(parentTripId: 'p');
      final idea = undated('idea').copyWith(parentTripId: 'p');
      final all = {
        for (final t in [parent, early, idea]) t.id: t,
      };
      final rows = nestTripRows([
        for (final t in [parent, idea, early]) TripWithStats(trip: t),
      ], all);
      expect(rows.map((r) => r.item.trip.id), ['p', 'early', 'idea']);
      expect(rows.skip(1).every((r) => r.isSideTrip), isTrue);
    });
  });

  test('the story of an undated trip with nothing on it has no days', () {
    final trip = undated('dream');
    expect(
      tripStoryDaySpan(trip: trip, dives: const [], itineraryDays: const []),
      isNull,
    );
    final story = buildTripStory(
      trip: trip,
      dives: const [],
      itineraryDays: [
        ItineraryDay(
          id: 'i',
          tripId: 'dream',
          dayNumber: 1,
          date: DateTime(2027, 3, 3),
          dayType: DayType.diveDay,
          createdAt: made,
          updatedAt: made,
        ),
      ],
      mediaByDiveId: const {},
      sightingsByDiveId: const {},
      checklistItems: const [],
      today: DateTime(2026, 12, 12),
    );
    expect(story.days, isEmpty);
  });

  test('the story of an undated trip still spans a dive it holds', () {
    final span = tripStoryDaySpan(
      trip: undated('dream'),
      dives: [Dive(id: 'd', dateTime: DateTime.utc(2027, 3, 3, 10))],
      itineraryDays: const [],
    );
    expect(span?.start, isNotNull);
    expect(span!.start, span.end);
  });

  test('gear packed for an undated trip is listed last', () {
    final now = DateTime(2026, 12, 12);
    PackedTrip packed(Trip t) => PackedTrip(trip: t, packed: true, slot: false);
    final ranked = rankPackedTrips([
      packed(undated('dream')),
      packed(dated('past', DateTime(2026, 6, 1), DateTime(2026, 6, 8))),
      packed(dated('next', DateTime(2027, 1, 1), DateTime(2027, 1, 8))),
    ], now);
    expect(ranked.map((p) => p.trip.id), ['next', 'past', 'dream']);
  });

  group('editor dates', () {
    test('a trip with no dates has none to generate days from', () {
      expect(missingItineraryDays(const [], undated('dream')), isEmpty);
    });

    test('a trip type change keeps a trip undated', () {
      expect(tripTypePicked(TripType.dayTrip, null), isNull);
    });

    test('the first dates picked are a week, or one day for a Day trip', () {
      final start = DateTime(2027, 3, 3);
      expect(tripFirstDatesPicked(start, type: TripType.shore), (
        start: start,
        end: DateTime(2027, 3, 10),
      ));
      expect(tripFirstDatesPicked(start, type: TripType.dayTrip), (
        start: start,
        end: start,
      ));
    });

    test('the dates field reads and clears both dates', () {
      final trip = dated('t', DateTime(2027, 3, 3), DateTime(2027, 3, 10));
      expect(tripDatesOf(trip), (
        start: DateTime(2027, 3, 3),
        end: DateTime(2027, 3, 10),
      ));
      final cleared = tripDatesField.write(trip, null);
      expect(cleared.hasDates, isFalse);
      expect(tripDatesOf(cleared), isNull);
    });
  });
}
