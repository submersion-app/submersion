import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_site_weather.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

/// When saving a dive fetches the weather at its site (#5427).
void main() {
  const here = GeoPoint(12.5, -68.25);
  const there = GeoPoint(13.0, -69.0);
  const located = DiveSite(id: 'a', name: 'A', location: here);
  const otherLocated = DiveSite(id: 'b', name: 'B', location: there);
  const unlocated = DiveSite(id: 'c', name: 'C');
  final dive = Dive(id: 'd1', dateTime: DateTime.utc(2026, 3, 1, 10));
  final withWeather = dive.copyWith(
    windSpeed: 3.0,
    cloudCover: CloudCover.clear,
  );

  group('siteWeatherAction', () {
    SiteWeatherAction action(
      Dive before,
      Dive after, {
      Map<String, GeoPoint> sitesLocated = const {},
      bool replace = false,
    }) => siteWeatherAction(
      before: before,
      after: after,
      sitesLocated: sitesLocated,
      replace: replace,
    );

    test('a dive given a located site fills', () {
      expect(
        action(dive, dive.copyWith(site: located)),
        SiteWeatherAction.fill,
      );
    });

    test('a dive moved from an unlocated site to a located one fills', () {
      expect(
        action(dive.copyWith(site: unlocated), dive.copyWith(site: located)),
        SiteWeatherAction.fill,
      );
    });

    test(
      'a dive moved between located sites fills unless asked to replace',
      () {
        final before = withWeather.copyWith(site: located);
        final after = withWeather.copyWith(site: otherLocated);
        expect(action(before, after), SiteWeatherAction.fill);
        expect(action(before, after, replace: true), SiteWeatherAction.replace);
      },
    );

    test('a site the save gave a location fills', () {
      final before = dive.copyWith(site: unlocated);
      expect(
        action(before, before, sitesLocated: {'c': here}),
        SiteWeatherAction.fill,
      );
    });

    test('a site that stayed the same does nothing', () {
      final same = dive.copyWith(site: located);
      expect(action(same, same.copyWith(notes: 'x')), SiteWeatherAction.none);
    });

    test('a new site without a location does nothing', () {
      expect(
        action(dive, dive.copyWith(site: unlocated)),
        SiteWeatherAction.none,
      );
    });

    test('a dive whose site was removed does nothing', () {
      expect(
        action(dive.copyWith(site: located), dive.copyWith(clearSite: true)),
        SiteWeatherAction.none,
      );
    });

    test('a planned dive does nothing', () {
      final planned = dive.copyWith(isPlanned: true);
      expect(
        action(planned, planned.copyWith(site: located)),
        SiteWeatherAction.none,
      );
    });
  });

  group('siteWeatherLocation', () {
    test('is the site location, or the one the save gave it', () {
      expect(siteWeatherLocation(dive.copyWith(site: located), const {}), here);
      expect(
        siteWeatherLocation(dive.copyWith(site: unlocated), {'c': there}),
        there,
      );
      expect(siteWeatherLocation(dive, const {}), isNull);
    });
  });

  group('a corrected time (issue #6272)', () {
    final fetched = withWeather.copyWith(
      site: located,
      weatherSource: WeatherSource.openMeteo,
    );
    Dive at(Dive d, Duration shift) => d.copyWith(
      dateTime: d.dateTime.add(shift),
      entryTime: d.effectiveEntryTime.add(shift),
    );
    bool asks(Dive stored, Dive working) =>
        shouldAskToReplaceWeatherForTime(stored: stored, working: working);

    test('asks when the entry moved to another hour', () {
      expect(asks(fetched, at(fetched, const Duration(hours: 1))), isTrue);
      expect(asks(fetched, at(fetched, const Duration(days: -1))), isTrue);
    });

    test('does not ask within the same hour of the archive', () {
      expect(asks(fetched, fetched), isFalse);
      expect(asks(fetched, at(fetched, const Duration(minutes: 20))), isFalse);
    });

    test('does not ask about weather the diver entered or has just '
        'changed', () {
      final own = fetched.copyWith(weatherSource: WeatherSource.manual);
      expect(asks(own, at(own, const Duration(hours: 2))), isFalse);
      expect(
        asks(
          fetched,
          at(fetched, const Duration(hours: 2)).copyWith(windSpeed: 9),
        ),
        isFalse,
      );
    });

    test('asks about fetched weather the diver described', () {
      // Typing a description makes the source manual and keeps the stamp.
      final described = fetched.copyWith(
        weatherSource: WeatherSource.manual,
        weatherDescription: 'Flat calm',
        weatherFetchedAt: DateTime.utc(2024, 6, 16),
      );
      expect(asks(described, at(described, const Duration(hours: 2))), isTrue);
      // A stamp with nothing fetched left beside it has nothing to replace.
      final emptied = dive.copyWith(
        site: located,
        weatherSource: WeatherSource.manual,
        weatherConditions: const {WeatherCondition.fog},
        weatherFetchedAt: DateTime.utc(2024, 6, 16),
      );
      expect(asks(emptied, at(emptied, const Duration(hours: 2))), isFalse);
    });

    test('does not ask without weather, without a place or for a plan', () {
      final bare = dive.copyWith(
        site: located,
        weatherSource: WeatherSource.openMeteo,
      );
      expect(asks(bare, at(bare, const Duration(hours: 2))), isFalse);
      final nowhere = withWeather.copyWith(
        weatherSource: WeatherSource.openMeteo,
      );
      expect(asks(nowhere, at(nowhere, const Duration(hours: 2))), isFalse);
      // The dive's own position is a place as well.
      final gps = nowhere.copyWith(entryLocation: here);
      expect(asks(gps, at(gps, const Duration(hours: 2))), isTrue);
      expect(
        asks(
          fetched,
          at(fetched, const Duration(hours: 2)).copyWith(isPlanned: true),
        ),
        isFalse,
      );
    });

    test('a yes replaces though the site did not move, a no does nothing', () {
      final after = at(fetched, const Duration(hours: 2));
      SiteWeatherAction action({required bool replace}) => siteWeatherAction(
        before: fetched,
        after: after,
        sitesLocated: const {},
        replace: replace,
      );
      expect(action(replace: true), SiteWeatherAction.replace);
      expect(action(replace: false), SiteWeatherAction.none);
    });
  });

  group('shouldAskToReplaceWeather', () {
    test('asks for a dive with weather moved between located sites', () {
      expect(
        shouldAskToReplaceWeather(
          stored: withWeather.copyWith(site: located),
          working: withWeather.copyWith(site: otherLocated),
        ),
        isTrue,
      );
    });

    test('does not ask for a dive without weather', () {
      expect(
        shouldAskToReplaceWeather(
          stored: dive.copyWith(site: located),
          working: dive.copyWith(site: otherLocated),
        ),
        isFalse,
      );
    });

    test('does not ask for a dive whose only weather is its description', () {
      // Replace never touches the diver's own words: there is nothing a
      // replace would change, so nothing to ask.
      final described = dive.copyWith(weatherDescription: 'sunny, calm');
      expect(
        shouldAskToReplaceWeather(
          stored: described.copyWith(site: located),
          working: described.copyWith(site: otherLocated),
        ),
        isFalse,
      );
    });

    test('does not ask for a dive whose only weather is a fetch stamp', () {
      // A fetch stamp with every column empty: a replace would change none
      // of the columns it sets, so both answers would do the same.
      final stamped = dive.copyWith(
        weatherSource: WeatherSource.openMeteo,
        weatherFetchedAt: DateTime.utc(2024, 6, 15, 12),
      );
      expect(
        shouldAskToReplaceWeather(
          stored: stamped.copyWith(site: located),
          working: stamped.copyWith(site: otherLocated),
        ),
        isFalse,
      );
    });

    test('asks for a dive whose only weather is its conditions (#5578)', () {
      final foggy = dive.copyWith(weatherConditions: {WeatherCondition.fog});
      expect(
        shouldAskToReplaceWeather(
          stored: foggy.copyWith(site: located),
          working: foggy.copyWith(site: otherLocated),
        ),
        isTrue,
      );
    });

    test('does not ask when the sitting changed the conditions (#5578)', () {
      expect(
        shouldAskToReplaceWeather(
          stored: withWeather.copyWith(site: located),
          working: withWeather.copyWith(
            site: otherLocated,
            weatherConditions: {WeatherCondition.storm},
          ),
        ),
        isFalse,
      );
    });

    test('does not ask when the old site had no location', () {
      expect(
        shouldAskToReplaceWeather(
          stored: withWeather.copyWith(site: unlocated),
          working: withWeather.copyWith(site: located),
        ),
        isFalse,
      );
    });

    test('does not ask when the dive had no site', () {
      expect(
        shouldAskToReplaceWeather(
          stored: withWeather,
          working: withWeather.copyWith(site: located),
        ),
        isFalse,
      );
    });

    test('does not ask when the new site has no location', () {
      expect(
        shouldAskToReplaceWeather(
          stored: withWeather.copyWith(site: located),
          working: withWeather.copyWith(site: unlocated),
        ),
        isFalse,
      );
    });

    test('does not ask when the site stayed the same', () {
      final same = withWeather.copyWith(site: located);
      expect(shouldAskToReplaceWeather(stored: same, working: same), isFalse);
    });

    test('does not ask when the sitting changed the weather', () {
      expect(
        shouldAskToReplaceWeather(
          stored: withWeather.copyWith(site: located),
          working: withWeather.copyWith(site: otherLocated, humidity: 80),
        ),
        isFalse,
      );
    });

    test('does not ask for a planned dive', () {
      final planned = withWeather.copyWith(isPlanned: true);
      expect(
        shouldAskToReplaceWeather(
          stored: planned.copyWith(site: located),
          working: planned.copyWith(site: otherLocated),
        ),
        isFalse,
      );
    });
  });
}
