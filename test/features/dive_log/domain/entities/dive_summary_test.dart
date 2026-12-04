import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

void main() {
  group('DiveSummary', () {
    final now = DateTime(2026, 3, 28, 10, 0);
    final entryTime = DateTime(2026, 3, 28, 10, 5);

    DiveSummary makeSummary({Duration? bottomTime, Duration? runtime}) {
      return DiveSummary(
        id: 'dive-1',
        diveNumber: 42,
        dateTime: now,
        entryTime: entryTime,
        maxDepth: 25.3,
        bottomTime: bottomTime ?? const Duration(minutes: 45),
        runtime: runtime ?? const Duration(minutes: 50),
        waterTemp: 22.0,
        rating: 4,
        isFavorite: true,
        diveTypeIds: ['recreational'],
        siteName: 'Blue Hole',
        siteCountry: 'Belize',
        siteRegion: 'Lighthouse Reef',
        sortTimestamp: entryTime.millisecondsSinceEpoch,
      );
    }

    test('constructor stores bottomTime and runtime', () {
      final summary = makeSummary();
      expect(summary.bottomTime, const Duration(minutes: 45));
      expect(summary.runtime, const Duration(minutes: 50));
    });

    test('constructor allows null bottomTime', () {
      final summary = DiveSummary(
        id: 'dive-2',
        dateTime: now,
        sortTimestamp: now.millisecondsSinceEpoch,
      );
      expect(summary.bottomTime, isNull);
    });

    group('fromDive', () {
      test('maps bottomTime from Dive', () {
        final dive = Dive(
          id: 'dive-1',
          diveNumber: 42,
          dateTime: now,
          entryTime: entryTime,
          bottomTime: const Duration(minutes: 45),
          runtime: const Duration(minutes: 50),
          maxDepth: 25.3,
          waterTemp: 22.0,
          rating: 4,
          isFavorite: true,
          diveTypeIds: ['recreational'],
          tanks: const [],
          profile: const [],
          gear: looseGear(const []),
          notes: '',
          photoIds: const [],
          sightings: const [],
          weights: const [],
          tags: const [],
        );

        final summary = DiveSummary.fromDive(dive);

        expect(summary.bottomTime, const Duration(minutes: 45));
        expect(summary.runtime, const Duration(minutes: 50));
        expect(summary.id, 'dive-1');
        expect(summary.diveNumber, 42);
        expect(summary.maxDepth, 25.3);
      });

      test('maps null bottomTime from Dive', () {
        final dive = Dive(
          id: 'dive-2',
          dateTime: now,
          tanks: const [],
          profile: const [],
          gear: looseGear(const []),
          notes: '',
          photoIds: const [],
          sightings: const [],
          weights: const [],
          tags: const [],
        );

        final summary = DiveSummary.fromDive(dive);
        expect(summary.bottomTime, isNull);
        expect(summary.runtime, isNull);
      });
    });

    // The list row's location must read the same as the full dive's
    // DiveSite.locationString, city included (issue #5277).
    group('siteLocation', () {
      DiveSummary located({
        String? city,
        String? island,
        String? region,
        String? country,
      }) => DiveSummary(
        id: 'dive-loc',
        dateTime: now,
        sortTimestamp: now.millisecondsSinceEpoch,
        siteCity: city,
        siteIsland: island,
        siteRegion: region,
        siteCountry: country,
      );

      test('leads with the city before region and country', () {
        expect(
          located(
            city: 'St Malo',
            region: 'Bretagne',
            country: 'France',
          ).siteLocation,
          'St Malo \u00b7 Bretagne, France',
        );
      });

      test('falls back to the island when there is no city', () {
        expect(
          located(island: 'Gozo', country: 'Malta').siteLocation,
          'Gozo \u00b7 Malta',
        );
      });

      test('prefers the city over the island', () {
        expect(
          located(city: 'Victoria', island: 'Gozo').siteLocation,
          'Victoria',
        );
      });

      test('keeps region and country alone when there is no locality', () {
        expect(
          located(region: 'Bretagne', country: 'France').siteLocation,
          'Bretagne, France',
        );
      });

      test('ignores whitespace-only parts and is null when empty', () {
        expect(located(city: '  ', region: ' ').siteLocation, isNull);
        expect(located().siteLocation, isNull);
      });

      test('matches DiveSite.locationString through fromDive', () {
        const site = DiveSite(
          id: 's1',
          name: 'Le Fort',
          city: 'St Malo',
          island: 'Ignored',
          region: 'Bretagne',
          country: 'France',
        );
        final dive = Dive(
          id: 'dive-site',
          dateTime: now,
          site: site,
          tanks: const [],
          profile: const [],
          gear: looseGear(const []),
          notes: '',
          photoIds: const [],
          sightings: const [],
          weights: const [],
          tags: const [],
        );

        final summary = DiveSummary.fromDive(dive);

        expect(summary.siteCity, 'St Malo');
        expect(summary.siteIsland, 'Ignored');
        expect(summary.siteLocation, site.locationString);
      });

      test('copyWith carries the city and island', () {
        final copy = located(
          city: 'St Malo',
          island: 'Gozo',
        ).copyWith(rating: 3);
        expect(copy.siteCity, 'St Malo');
        expect(copy.siteIsland, 'Gozo');
      });

      test('equality notices a different city', () {
        expect(
          located(city: 'St Malo'),
          isNot(equals(located(city: 'Dinard'))),
        );
      });
    });

    group('trip identity', () {
      final trip = Trip(
        id: 't1',
        name: 'Tassie',
        startDate: DateTime(2026, 6, 8),
        endDate: DateTime(2026, 6, 9),
        createdAt: DateTime(2026, 6, 1),
        updatedAt: DateTime(2026, 6, 1),
      );

      test('fromDive carries trip identity when the dive is on a trip', () {
        final dive = Dive(
          id: 'dive-3',
          dateTime: now,
          trip: trip,
          tripId: 't1',
          tanks: const [],
          profile: const [],
          gear: looseGear(const []),
          notes: '',
          photoIds: const [],
          sightings: const [],
          weights: const [],
          tags: const [],
        );

        final summary = DiveSummary.fromDive(dive);

        expect(summary.tripId, 't1');
        expect(summary.tripName, 'Tassie');
        expect(summary.tripStartDate, DateTime(2026, 6, 8));
        expect(summary.tripEndDate, DateTime(2026, 6, 9));
      });

      test('fromDive leaves trip identity null for a loose dive', () {
        final dive = Dive(
          id: 'dive-4',
          dateTime: now,
          tanks: const [],
          profile: const [],
          gear: looseGear(const []),
          notes: '',
          photoIds: const [],
          sightings: const [],
          weights: const [],
          tags: const [],
        );

        final summary = DiveSummary.fromDive(dive);

        expect(summary.tripId, isNull);
        expect(summary.tripName, isNull);
        expect(summary.tripStartDate, isNull);
        expect(summary.tripEndDate, isNull);
      });

      test('copyWith preserves trip identity', () {
        final summary = DiveSummary(
          id: 'dive-5',
          dateTime: now,
          sortTimestamp: now.millisecondsSinceEpoch,
          tripId: 't1',
          tripName: 'Tassie',
          tripStartDate: DateTime(2026, 6, 8),
          tripEndDate: DateTime(2026, 6, 9),
        );

        final copy = summary.copyWith(rating: 4);

        expect(copy.tripId, 't1');
        expect(copy.tripName, 'Tassie');
        expect(copy.tripStartDate, DateTime(2026, 6, 8));
        expect(copy.tripEndDate, DateTime(2026, 6, 9));
      });
    });

    group('copyWith', () {
      test('preserves bottomTime when not overridden', () {
        final original = makeSummary();
        final copy = original.copyWith(rating: 5);

        expect(copy.bottomTime, const Duration(minutes: 45));
        expect(copy.runtime, const Duration(minutes: 50));
        expect(copy.rating, 5);
      });

      test('overrides bottomTime', () {
        final original = makeSummary();
        final copy = original.copyWith(bottomTime: const Duration(minutes: 30));

        expect(copy.bottomTime, const Duration(minutes: 30));
        expect(copy.runtime, const Duration(minutes: 50));
      });

      test('overrides runtime', () {
        final original = makeSummary();
        final copy = original.copyWith(runtime: const Duration(minutes: 55));

        expect(copy.bottomTime, const Duration(minutes: 45));
        expect(copy.runtime, const Duration(minutes: 55));
      });
    });

    group('equality', () {
      test('equal when bottomTime matches', () {
        final a = makeSummary();
        final b = makeSummary();
        expect(a, equals(b));
      });

      test('not equal when bottomTime differs', () {
        final a = makeSummary(bottomTime: const Duration(minutes: 45));
        final b = makeSummary(bottomTime: const Duration(minutes: 30));
        expect(a, isNot(equals(b)));
      });

      test('not equal when runtime differs', () {
        final a = makeSummary(runtime: const Duration(minutes: 50));
        final b = makeSummary(runtime: const Duration(minutes: 55));
        expect(a, isNot(equals(b)));
      });
    });
  });
}
