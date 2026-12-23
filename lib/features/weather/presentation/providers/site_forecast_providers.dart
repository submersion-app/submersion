import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/site_detail_sections.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/local_cache_database_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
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

/// A place to forecast for, and what is known of its water: its type, null
/// when not known, and whether it is cut off from any sea or lake beside it.
typedef SiteForecastPlace = ({
  GeoPoint location,
  WaterType? waterType,
  bool enclosed,
});

/// The forecast for a place, kept current for as long as something watches it.
///
/// Sends nothing until the current diver's settings are in and show the
/// Weather card. Until then the page may draw the card on the defaults, or on
/// the settings of the diver switched from.
// no-tick: forecasts come from a REMOTE service, saved on this device by
// rounded coordinate. Nothing the app writes can change one, so there is no
// table to subscribe to.
final siteForecastProvider = StreamProvider.autoDispose
    .family<SiteForecastSnapshot, SiteForecastPlace>((ref, place) {
      final lookedAt = clock.now();
      final recheck = Timer(kForecastRecheck, ref.invalidateSelf);
      ref.onDispose(recheck.cancel);
      // Timers stand still while a phone sleeps, so a page opened last night
      // would show that weather as now. The age keeps every other return to
      // the app, such as a change of window, from asking again.
      final lifecycle = AppLifecycleListener(
        onResume: () {
          final age = clock.now().difference(lookedAt);
          if (age.isNegative || age >= kForecastRecheck) ref.invalidateSelf();
        },
      );
      ref.onDispose(lifecycle.dispose);
      return _onceWanted(ref, ref.watch(siteForecastRepositoryProvider), place);
    });

Stream<SiteForecastSnapshot> _onceWanted(
  Ref ref,
  SiteForecastRepository repository,
  SiteForecastPlace place,
) async* {
  final settingsRead = await awaitCurrentDiverSettings(ref);
  if (!ref.mounted) return;
  if (!settingsRead) {
    // Whether the diver hid the card is not known, so nothing may be sent.
    yield const SiteForecastSnapshot(weatherFailed: true);
    return;
  }
  // The page takes a hidden card away, but only in its next frame.
  if (!ref.read(settingsProvider).showsSiteWeather) return;
  yield* repository.watch(
    place.location,
    waterType: place.waterType,
    enclosed: place.enclosed,
  );
}

extension SiteWeatherSetting on AppSettings {
  /// Whether the diver has the Weather card on their site pages.
  bool get showsSiteWeather => siteDetailSections.any(
    (section) => section.id == SiteDetailSectionId.weather && section.visible,
  );
}
