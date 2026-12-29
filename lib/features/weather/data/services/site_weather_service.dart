import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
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

  /// Whether [candidate]'s dive still has the place its weather was fetched
  /// for: the site may have been moved again meanwhile.
  Future<bool> _isStillThere(ConditionsCandidate candidate) async =>
      (await _conditions.candidates(
        diveIds: {candidate.id},
        missingOnly: false,
      )).contains(candidate);

  /// Replaces the weather of [dives], all at [siteId], with the weather at
  /// the site's stored coordinates. A dive the archive has nothing for keeps
  /// what it has, as does one whose place, time or weather changed since
  /// [dives] was read.
  Future<BulkConditionsResult> replace(
    String siteId,
    List<SiteWeatherDive> dives, {
    void Function(BulkConditionsProgress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final weatherById = {for (final dive in dives) dive.id: dive.weather};
    final candidates = await _conditions.candidates(
      diveIds: weatherById.keys.toSet(),
      missingOnly: false,
    );
    var filled = 0;
    var unavailable = 0;
    var unchanged = 0;
    final cancelled = await _conditions.fetchEach(
      candidates,
      isCancelled: isCancelled,
      requestTimeout: requestTimeout,
      onEach: (candidate, weather) async {
        final replacing = weatherById[candidate.id];
        if (weather == null || !weather.hasReplacingValues) {
          unavailable++;
        } else if (replacing != null &&
            await _isStillThere(candidate) &&
            await _dives.replaceDiveConditions(
              candidate.id,
              fetchedFor: (siteId: siteId, entryTime: candidate.dateTime),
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
          unchanged++;
        }
        onProgress?.call(
          BulkConditionsProgress(
            completed: filled + unavailable + unchanged,
            total: candidates.length,
          ),
        );
      },
    );
    // Dives of a stalled request are not handed on.
    if (!cancelled) {
      unavailable = candidates.length - filled - unchanged;
    }
    return BulkConditionsResult(
      filled: filled,
      unavailable: unavailable,
      unchanged: unchanged,
      total: candidates.length,
      cancelled: cancelled,
    );
  }
}
