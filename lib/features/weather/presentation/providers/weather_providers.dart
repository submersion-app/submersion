import 'package:http/http.dart' as http;
import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/weather/data/repositories/weather_repository.dart';
import 'package:submersion/features/weather/data/services/bulk_conditions_service.dart';
import 'package:submersion/features/weather/data/services/elevation_service.dart';
import 'package:submersion/features/weather/data/services/site_weather_service.dart';
import 'package:submersion/features/weather/data/services/weather_service.dart';

/// HTTP client provider (allows injection for testing)
final weatherHttpClientProvider = Provider<http.Client>((ref) {
  return http.Client();
});

/// WeatherService provider
final weatherServiceProvider = Provider<WeatherService>((ref) {
  final client = ref.watch(weatherHttpClientProvider);
  return WeatherService(client: client);
});

/// ElevationService provider
final elevationServiceProvider = Provider<ElevationService>((ref) {
  final client = ref.watch(weatherHttpClientProvider);
  return ElevationService(client: client);
});

/// WeatherRepository provider
final weatherRepositoryProvider = Provider<WeatherRepository>((ref) {
  final weatherService = ref.watch(weatherServiceProvider);
  final diveRepository = ref.watch(diveRepositoryProvider);
  return WeatherRepository(
    weatherService: weatherService,
    diveRepository: diveRepository,
  );
});

/// Bulk conditions backfill across the whole logbook.
final bulkConditionsServiceProvider = Provider<BulkConditionsService>((ref) {
  return BulkConditionsService(
    diveRepository: ref.watch(diveRepositoryProvider),
    weatherService: ref.watch(weatherServiceProvider),
  );
});

/// The weather of the dives at a site whose coordinates changed (#6273).
final siteWeatherServiceProvider = Provider<SiteWeatherService>((ref) {
  return SiteWeatherService(
    diveRepository: ref.watch(diveRepositoryProvider),
    conditions: ref.watch(bulkConditionsServiceProvider),
  );
});

/// How many of an import's dives a conditions fetch could fill, kept live
/// for the import summary's row (#5336). Keyed by the sorted, comma-joined
/// dive ids (`importedDivesFindingsKey`) so equal id sets share one
/// subscription; an empty key counts nothing.
///
/// Scoped by dive ids alone, not by diver: an import can save dives to
/// several profiles, and the row offers to fill every one of them.
final importedDivesMissingConditionsCountProvider = StreamProvider.autoDispose
    .family<int, String>((ref, key) {
      if (key.isEmpty) return Stream.value(0);
      return ref
          .watch(bulkConditionsServiceProvider)
          .watchCandidateCount(diveIds: key.split(',').toSet());
    });
