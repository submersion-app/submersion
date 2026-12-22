import 'dart:async';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/local_cache_database_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/weather/data/repositories/forecast_cache_dao.dart';
import 'package:submersion/features/weather/data/repositories/site_forecast_repository.dart';
import 'package:submersion/features/weather/data/services/forecast_service.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';

/// How often a forecast on show is looked at again.
///
/// Much shorter than the hour a forecast is used for: most looks send
/// nothing, but one has to come soon after that hour ends, and soon after
/// the forecast's first day is over at the site.
const Duration kForecastRecheck = Duration(minutes: 10);

final siteForecastRepositoryProvider = Provider<SiteForecastRepository>((ref) {
  return SiteForecastRepository(
    cache: ForecastCacheDao(LocalCacheDatabaseService.instance.database),
    service: ForecastService(client: ref.watch(weatherHttpClientProvider)),
  );
});

/// The place a forecast is for. The sea is not asked for at a fresh-water
/// site.
typedef SiteForecastRequest = ({GeoPoint location, bool includeSea});

/// A site's forecast, kept current for as long as something watches it.
// no-tick: forecasts come from a REMOTE service, saved on this device by
// rounded coordinate. Nothing the app writes can change one, so there is no
// table to subscribe to.
final siteForecastProvider = StreamProvider.autoDispose
    .family<SiteForecastSnapshot, SiteForecastRequest>((ref, request) {
      final recheck = Timer(kForecastRecheck, ref.invalidateSelf);
      ref.onDispose(recheck.cancel);
      return ref
          .watch(siteForecastRepositoryProvider)
          .watch(request.location, includeSea: request.includeSea);
    });
