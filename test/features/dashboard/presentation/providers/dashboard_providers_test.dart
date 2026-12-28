import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

Dive _diveWithEntryTime(DateTime entryTime) => Dive(
  id: 'test-${entryTime.millisecondsSinceEpoch}',
  dateTime: entryTime,
  entryTime: entryTime,
  tanks: const [],
  profile: const [],
  gear: looseGear(const []),
  notes: '',
  photoIds: const [],
  sightings: const [],
  weights: const [],
  tags: const [],
);

void main() {
  group('daysSinceLastDiveProvider', () {
    test('returns 0 for a dive that occurred earlier today', () async {
      final now = DateTime.now();
      final todayDive = _diveWithEntryTime(
        DateTime(now.year, now.month, now.day, 8, 0),
      );
      final container = ProviderContainer(
        overrides: [
          recentDivesProvider.overrideWith((ref) async => [todayDive]),
        ],
      );
      addTearDown(container.dispose);

      final days = await container.read(daysSinceLastDiveProvider.future);
      expect(days, 0);
    });

    test(
      'returns 1 for a dive at 11:55 pm yesterday (issue #263 regression)',
      () async {
        final yesterday = DateTime.now().subtract(const Duration(days: 1));
        final lateDive = _diveWithEntryTime(
          DateTime(yesterday.year, yesterday.month, yesterday.day, 23, 55),
        );
        final container = ProviderContainer(
          overrides: [
            recentDivesProvider.overrideWith((ref) async => [lateDive]),
          ],
        );
        addTearDown(container.dispose);

        final days = await container.read(daysSinceLastDiveProvider.future);
        expect(days, 1);
      },
    );

    test('counts a day that the clocks cut to 23 hours', () async {
      // The local zone's own spring change; a zone without one has no such
      // day, and any date will do.
      final shortDay = [for (var d = 1; d <= 365; d++) DateTime(2026, 1, d)]
          .firstWhere(
            (day) =>
                DateTime(day.year, day.month, day.day + 1).difference(day) <
                const Duration(days: 1),
            orElse: () => DateTime(2026, 3, 8),
          );
      final container = ProviderContainer(
        overrides: [
          recentDivesProvider.overrideWith(
            (ref) async => [
              _diveWithEntryTime(
                DateTime(shortDay.year, shortDay.month, shortDay.day - 1, 12),
              ),
            ],
          ),
        ],
      );
      addTearDown(container.dispose);

      final days = await withClock(
        Clock.fixed(
          DateTime(shortDay.year, shortDay.month, shortDay.day + 1, 12),
        ),
        () => container.read(daysSinceLastDiveProvider.future),
      );
      expect(days, 2);
    });

    test('returns 2 for a dive two calendar days ago', () async {
      final twoDaysAgo = DateTime.now().subtract(const Duration(days: 2));
      final oldDive = _diveWithEntryTime(
        DateTime(twoDaysAgo.year, twoDaysAgo.month, twoDaysAgo.day, 12, 0),
      );
      final container = ProviderContainer(
        overrides: [
          recentDivesProvider.overrideWith((ref) async => [oldDive]),
        ],
      );
      addTearDown(container.dispose);

      final days = await container.read(daysSinceLastDiveProvider.future);
      expect(days, 2);
    });

    test('returns null when there are no dives', () async {
      final container = ProviderContainer(
        overrides: [recentDivesProvider.overrideWith((ref) async => [])],
      );
      addTearDown(container.dispose);

      final days = await container.read(daysSinceLastDiveProvider.future);
      expect(days, isNull);
    });
  });

  group('onThisDayProvider', () {
    late DiveRepository repository;
    late ProviderContainer container;

    setUp(() async {
      await setUpTestDatabase();
      repository = DiveRepository();
      container = ProviderContainer(
        overrides: [
          currentDiverIdProvider.overrideWith(
            (ref) => MockCurrentDiverIdNotifier(),
          ),
          // insightsRepositoryProvider watches the gas model (issue #828),
          // which otherwise pulls in settingsProvider and its
          // SharedPreferences dependency.
          gasModelProvider.overrideWith((ref) => GasModel.real),
        ],
      );
      addTearDown(container.dispose);
    });
    tearDown(() async => tearDownTestDatabase());

    // Dive times are wall clocks flagged as UTC, so today's local date is
    // stored with DateTime.utc. A local DateTime would land on the previous
    // UTC day east of Greenwich and miss the month/day match. Today is
    // pinned for two reasons. On a real 29 February, DateTime.utc for a
    // non-leap prior year rolls over to 1 March, so no fixture would match
    // the 29 February query. And a run across midnight would split the
    // test's date from the one the provider reads.
    final today = DateTime(2026, 7, 24, 12);

    test('hydrates dives from this date in prior years', () async {
      await repository.createDive(
        Dive(
          id: 'two-years-ago',
          dateTime: DateTime.utc(today.year - 2, today.month, today.day, 10),
        ),
      );
      await repository.createDive(
        Dive(
          id: 'last-year',
          dateTime: DateTime.utc(today.year - 1, today.month, today.day, 10),
        ),
      );
      await repository.createDive(
        Dive(
          id: 'this-year',
          dateTime: DateTime.utc(today.year, today.month, today.day, 8),
        ),
      );

      final dives = await withClock(
        Clock.fixed(today),
        () => container.read(onThisDayProvider.future),
      );
      expect(dives.map((d) => d.id), ['last-year', 'two-years-ago']);
    });

    test('is empty when no prior-year dive shares the date', () async {
      await repository.createDive(
        Dive(
          id: 'other-day',
          dateTime: DateTime.utc(
            today.year - 1,
            today.month,
            today.day + 3,
            10,
          ),
        ),
      );

      final dives = await withClock(
        Clock.fixed(today),
        () => container.read(onThisDayProvider.future),
      );
      expect(dives, isEmpty);
    });
  });

  group('yearInReviewProvider', () {
    late DiveRepository repository;
    late ProviderContainer container;

    setUp(() async {
      await setUpTestDatabase();
      repository = DiveRepository();
      container = ProviderContainer(
        overrides: [
          currentDiverIdProvider.overrideWith(
            (ref) => MockCurrentDiverIdNotifier(),
          ),
          // insightsRepositoryProvider watches the gas model (issue #828),
          // which otherwise pulls in settingsProvider and its
          // SharedPreferences dependency.
          gasModelProvider.overrideWith((ref) => GasModel.real),
        ],
      );
      addTearDown(container.dispose);
    });
    tearDown(() async => tearDownTestDatabase());

    test('returns null when neither year has dives', () async {
      expect(await container.read(yearInReviewProvider.future), isNull);
    });

    test('compares this year against last year', () async {
      final year = DateTime.now().year;
      await repository.createDive(
        Dive(
          id: 'now-1',
          dateTime: DateTime(year, 2, 1, 10),
          runtime: const Duration(minutes: 40),
          maxDepth: 28,
        ),
      );
      await repository.createDive(
        Dive(
          id: 'prev-1',
          dateTime: DateTime(year - 1, 2, 1, 10),
          runtime: const Duration(minutes: 30),
          maxDepth: 18,
        ),
      );

      final review = await container.read(yearInReviewProvider.future);
      expect(review, isNotNull);
      expect(review!.year, year);
      expect(review.current.diveCount, 1);
      expect(review.current.totalSeconds, 40 * 60);
      expect(review.current.maxDepth, 28);
      expect(review.previous.diveCount, 1);
      expect(review.previous.maxDepth, 18);
    });
  });
}
