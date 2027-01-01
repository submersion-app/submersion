import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/weather/data/services/bulk_conditions_service.dart';

/// The weather of the dives at a site whose coordinates changed (issue
/// #6273).
class SiteWeatherService {
  SiteWeatherService({
    required DiveRepository diveRepository,
    required BulkConditionsService conditions,
    this.requestTimeout = const Duration(seconds: 30),
  }) : _dives = diveRepository,
       _conditions = conditions;

  final DiveRepository _dives;
  final BulkConditionsService _conditions;

  /// How long one request may take before its dives count as unavailable.
  final Duration requestTimeout;

  /// The logged dives of [diverId] at [siteId].
  Future<List<SiteWeatherDive>> divesAt(String siteId, {String? diverId}) =>
      _dives.getSiteWeatherDives(siteId, diverId: diverId);

  /// Replaces the weather of [dives], all at [siteId], with the weather at
  /// [position], the one the diver was asked about. A dive the archive has
  /// nothing for keeps what it has, as does one whose place, time or weather
  /// changed since [dives] was read. So do all of them when the site is no
  /// longer at [position]: a dive's own GPS fix does not stand in for it.
  Future<BulkConditionsResult> replace(
    String siteId,
    List<SiteWeatherDive> dives, {
    required GeoPoint position,
    void Function(BulkConditionsProgress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final weatherById = {for (final dive in dives) dive.id: dive.weather};
    final ConditionsPlace place = (
      latitude: position.latitude,
      longitude: position.longitude,
    );
    final located = await _conditions.candidates(
      diveIds: weatherById.keys.toSet(),
      missingOnly: false,
    );
    final candidates = [
      for (final dive in located)
        if (dive.siteId == siteId &&
            (latitude: dive.latitude, longitude: dive.longitude) == place)
          dive,
    ];
    final total = weatherById.length;
    final elsewhere = total - candidates.length;
    var filled = 0;
    var unavailable = 0;
    var changedMeanwhile = elsewhere;
    final cancelled = await _conditions.fetchEach(
      candidates,
      isCancelled: isCancelled,
      requestTimeout: requestTimeout,
      onEach: (candidate, weather) async {
        final replacing = weatherById[candidate.id];
        if (weather == null || !weather.hasReplacingValues) {
          unavailable++;
        } else if (replacing != null &&
            await _dives.replaceDiveConditions(
              candidate.id,
              fetchedFor: (siteId: siteId, entryTime: candidate.dateTime),
              place: place,
              replacing: replacing,
              windSpeed: weather.windSpeed,
              windDirection: weather.windDirection,
              cloudCover: weather.cloudCover,
              precipitation: weather.precipitation,
              humidity: weather.humidity,
              weatherCode: weather.weatherCode,
              airTemp: weather.airTemp,
              surfacePressure: weather.surfacePressure,
              source: WeatherSource.openMeteo,
              fetchedAt: DateTime.now(),
            )) {
          filled++;
        } else {
          changedMeanwhile++;
        }
        onProgress?.call(
          BulkConditionsProgress(
            completed: filled + unavailable + changedMeanwhile,
            total: total,
          ),
        );
      },
    );
    // Dives of a stalled request are not handed on.
    if (!cancelled) {
      unavailable = total - filled - changedMeanwhile;
    }
    return BulkConditionsResult(
      filled: filled,
      unavailable: unavailable,
      unchanged: 0,
      changedMeanwhile: changedMeanwhile,
      total: total,
      cancelled: cancelled,
    );
  }
}
