import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/weather/domain/entities/forecast_series.dart';
import 'package:submersion/features/weather/domain/services/site_water.dart';

/// What the marine service answers: one hour with these figures, or no hours
/// when it has none.
ForecastSeries<SeaHour> _sea({double? waves, double? temp}) => ForecastSeries(
  utcOffset: Duration.zero,
  hours: [
    if (waves != null || temp != null)
      SeaHour(
        time: DateTime.utc(2026, 12, 21, 12),
        waveHeight: waves,
        waterTemp: temp,
      ),
  ],
);

void main() {
  final openSea = _sea(waves: 1.4, temp: 28);
  final greatLake = _sea(waves: 1.7);
  final shelteredBay = _sea(temp: 27);
  final inland = _sea();

  bool over(
    ForecastSeries<SeaHour>? sea,
    WaterType? water, {
    bool enclosed = false,
  }) => isOverWater(sea, water, enclosed: enclosed);

  test('salt and brackish water is over water whatever the answer', () {
    for (final water in [WaterType.salt, WaterType.brackish]) {
      for (final sea in [null, openSea, shelteredBay, inland]) {
        expect(over(sea, water), isTrue);
      }
    }
  });

  test('fresh water is over water on a great lake only', () {
    expect(over(greatLake, WaterType.fresh), isTrue);
    // A lake a few kilometres from the coast is answered with the sea.
    expect(over(openSea, WaterType.fresh), isFalse);
    expect(over(shelteredBay, WaterType.fresh), isFalse);
    expect(over(inland, WaterType.fresh), isFalse);
    expect(over(null, WaterType.fresh), isFalse);
  });

  test('with no water type, wherever the service has figures', () {
    expect(over(openSea, null), isTrue);
    expect(over(greatLake, null), isTrue);
    expect(over(shelteredBay, null), isTrue);
    // A mountain lake: asked for water there, the weather service gives the
    // nearest cell, which may be a mountainside.
    expect(over(inland, null), isFalse);
    expect(over(null, null), isFalse);
  });

  test('an enclosed site never is', () {
    for (final water in [null, ...WaterType.values]) {
      expect(over(openSea, water, enclosed: true), isFalse);
      expect(over(greatLake, water, enclosed: true), isFalse);
    }
  });
}
