part of '../app_database_migrations.dart';

/// dives.weather_conditions (issue #5578).
extension DiveWeatherConditionsMigrations on AppDatabase {
  /// v441: dives.weather_conditions, a JSON array of WeatherCondition names,
  /// null for none. Idempotent, so the ladder and the beforeOpen backstop can
  /// both call it.
  Future<void> _assertDiveWeatherConditionsColumn() =>
      _addColumnIfMissing('dives', 'weather_conditions', 'TEXT');
}
