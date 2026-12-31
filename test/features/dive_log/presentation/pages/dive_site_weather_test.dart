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
