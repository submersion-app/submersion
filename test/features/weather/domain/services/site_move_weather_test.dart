import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/weather/domain/services/site_move_weather.dart';

/// Issue #6273: what a change of a site's coordinates means for the weather.
void main() {
  const here = GeoPoint(46.5, 7.5);

  SiteMoveWeather move(GeoPoint? before, GeoPoint? after, {double far = 500}) =>
      siteMoveWeather(before: before, after: after, farMeters: far);

  test('first coordinates offer a fetch', () {
    expect(move(null, here), SiteMoveWeather.offerFetch);
  });

  test('no coordinates, the same ones, or removed ones do nothing', () {
    expect(move(null, null), SiteMoveWeather.none);
    expect(move(here, here), SiteMoveWeather.none);
    expect(move(here, null), SiteMoveWeather.none);
  });

  test('a move asks only beyond the distance', () {
    // 0.004 degrees of latitude is about 445 m, 0.005 about 556 m.
    expect(move(here, const GeoPoint(46.504, 7.5)), SiteMoveWeather.none);
    expect(
      move(here, const GeoPoint(46.505, 7.5)),
      SiteMoveWeather.askToReplace,
    );
    expect(
      move(here, const GeoPoint(46.505, 7.5), far: 1000),
      SiteMoveWeather.none,
    );
  });

  test('a short move across the date line is short', () {
    expect(
      move(const GeoPoint(-17, 179.9999), const GeoPoint(-17, -179.9999)),
      SiteMoveWeather.none,
    );
  });
}
