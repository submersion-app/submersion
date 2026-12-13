import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/pages/new_dive_after_create.dart';

/// Issue #5578: weather conditions the diver picked count as weather they
/// entered, so a new dive holding only them is not fetched over.
void main() {
  final dive = Dive(id: 'd', dateTime: DateTime.utc(2026, 4, 1, 9));

  test('a new dive with only conditions has weather', () {
    expect(
      NewDiveAfterCreate.hasWeather(
        dive.copyWith(weatherConditions: {WeatherCondition.haze}),
      ),
      isTrue,
    );
  });

  test('a new dive with nothing has no weather', () {
    expect(NewDiveAfterCreate.hasWeather(dive), isFalse);
  });
}
