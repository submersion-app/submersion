import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/weather/data/services/weather_mapper.dart';
import 'package:submersion/features/weather/data/services/weather_write_refresh.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The session note holding the diver's answer to [askToReplaceWeather] or
/// [askToReplaceWeatherForTime], asked before the save and read by it.
const replaceSiteWeatherKey = 'dive.replaceSiteWeather';

/// What a saved sitting does with the weather of a dive it moved to a
/// located site (#5427).
enum SiteWeatherAction {
  /// The site did not move and no replace was asked for, the dive has no
  /// location, or it is planned.
  none,

  /// Fetch and fill the weather columns that are empty.
  fill,

  /// Fetch and replace the weather, as the diver asked.
  replace,
}

/// Where the weather of [dive] is fetched for: its site's location, or the
/// one the save gave the site ([sitesLocated], written by the sitting's held
/// writes and not on [dive]'s copy of the site yet).
GeoPoint? siteWeatherLocation(Dive dive, Map<String, GeoPoint> sitesLocated) {
  final site = dive.site;
  if (site == null) return null;
  return site.location ?? sitesLocated[site.id];
}

/// Where the weather of [dive] is fetched for when it is replaced: its site's
/// location, else the dive's own entry or exit position, in the order the
/// bulk fetch takes them.
GeoPoint? diveWeatherLocation(Dive dive, Map<String, GeoPoint> sitesLocated) =>
    siteWeatherLocation(dive, sitesLocated) ??
    dive.entryLocation ??
    dive.exitLocation;

/// What to do with the weather of a dive saved as [after] from [before].
/// Only a save that moved the dive to another site, or gave its site a
/// location, fetches: the weather of a dive whose place did not change is
/// left to the diver, who is asked when its time moved. [replace] is the
/// diver's answer to [askToReplaceWeather] or [askToReplaceWeatherForTime].
SiteWeatherAction siteWeatherAction({
  required Dive before,
  required Dive after,
  required Map<String, GeoPoint> sitesLocated,
  required bool replace,
}) {
  if (after.isPlanned) return SiteWeatherAction.none;
  if (replace && diveWeatherLocation(after, sitesLocated) != null) {
    return SiteWeatherAction.replace;
  }
  if (siteWeatherLocation(after, sitesLocated) == null) {
    return SiteWeatherAction.none;
  }
  final moved =
      before.site?.id != after.site?.id ||
      sitesLocated.containsKey(after.site?.id);
  return moved ? SiteWeatherAction.fill : SiteWeatherAction.none;
}

/// Whether saving [working] over [stored] asks the diver if the weather is
/// to be replaced: the dive has weather, was at a located site, and moves to
/// another located site. Not when the sitting changed the weather itself:
/// the diver has just curated it.
bool shouldAskToReplaceWeather({required Dive stored, required Dive working}) {
  if (working.isPlanned) return false;
  final was = stored.site;
  final now = working.site;
  if (was == null || now == null || was.id == now.id) return false;
  if (was.location == null || now.location == null) return false;
  if (!hasReplaceableWeather(stored)) return false;
  return !_weatherEdited(stored, working);
}

/// Whether saving [working] over [stored] asks the diver if the weather is to
/// be fetched again for a corrected time (issue #6272): the dive holds weather
/// a fetch gave it, and its entry moved to another hour of the archive.
/// Weather the diver entered entirely themselves does not follow the clock,
/// and a sitting that changed the weather itself is not asked, as for a new
/// site.
bool shouldAskToReplaceWeatherForTime({
  required Dive stored,
  required Dive working,
}) {
  if (working.isPlanned) return false;
  if (!_holdsFetchedWeather(stored)) return false;
  if (diveWeatherLocation(working, const {}) == null) return false;
  if (WeatherMapper.sameSample(
    stored.effectiveEntryTime,
    working.effectiveEntryTime,
  )) {
    return false;
  }
  return !_weatherEdited(stored, working);
}

/// Whether [dive] holds weather a replace would overwrite: the columns
/// [DiveRepository.replaceDiveConditions] sets. The diver's own description
/// is never replaced, and a fetch stamp with no values beside it has
/// nothing to replace, so a dive with only those is not asked about.
bool hasReplaceableWeather(Dive dive) =>
    _hasFetchableValue(dive) || dive.weatherConditions.isNotEmpty;

/// Whether [dive] holds weather of which at least a part was fetched: the
/// rule the bulk questions use ([DiveConditionsQueries.getFetchedConditions]).
/// A description the diver typed turns the source to manual and leaves the
/// fetched values and their stamp, so the stamp counts as well.
bool _holdsFetchedWeather(Dive dive) =>
    (dive.weatherSource == WeatherSource.openMeteo ||
        dive.weatherFetchedAt != null) &&
    _hasFetchableValue(dive);

bool _hasFetchableValue(Dive dive) =>
    dive.windSpeed != null ||
    dive.windDirection != null ||
    dive.cloudCover != null ||
    dive.precipitation != null ||
    dive.humidity != null ||
    dive.weatherCode != null;

bool _weatherEdited(Dive stored, Dive working) =>
    stored.windSpeed != working.windSpeed ||
    stored.windDirection != working.windDirection ||
    stored.cloudCover != working.cloudCover ||
    stored.precipitation != working.precipitation ||
    !setEquals(stored.weatherConditions, working.weatherConditions) ||
    stored.humidity != working.humidity ||
    stored.weatherDescription != working.weatherDescription ||
    stored.weatherCode != working.weatherCode ||
    stored.weatherSource != working.weatherSource ||
    stored.weatherFetchedAt != working.weatherFetchedAt ||
    stored.airTemp != working.airTemp ||
    stored.surfacePressure != working.surfacePressure;

/// Asks whether the weather of a dive moving to [site] is to be replaced
/// with the weather there. Dismissing the question keeps the weather: the
/// save itself is never held back by it.
Future<bool> askToReplaceWeather(BuildContext context, DiveSite site) => _ask(
  context,
  title: context.l10n.diveLog_edit_siteWeatherReplace_title,
  body: context.l10n.diveLog_edit_siteWeatherReplace_body(site.name),
);

/// Asks whether the weather of a dive is to be replaced with the weather at
/// its corrected time. Dismissing it keeps the weather, as above.
Future<bool> askToReplaceWeatherForTime(BuildContext context) => _ask(
  context,
  title: context.l10n.diveLog_edit_timeWeatherReplace_title,
  body: context.l10n.diveLog_edit_timeWeatherReplace_body,
);

Future<bool> _ask(
  BuildContext context, {
  required String title,
  required String body,
}) async {
  final l10n = context.l10n;
  final replace = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.diveLog_edit_siteWeatherReplace_keep),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(l10n.diveLog_edit_siteWeatherReplace_replace),
        ),
      ],
    ),
  );
  return replace ?? false;
}

/// Fetches the weather for a saved dive at [location] and writes it:
/// filling the empty columns, or replacing the weather when [replace].
/// Returns whether the archive had weather to write. A provider, so a test
/// can stand in for the network.
typedef DiveWeatherFetch =
    Future<bool> Function(
      Dive dive,
      GeoPoint location, {
      required bool replace,
    });

final diveWeatherFetchProvider = Provider<DiveWeatherFetch>(
  (ref) => (dive, location, {required replace}) async {
    // A fill has nothing to do for a dive with every column set.
    if (!replace && !_hasGap(dive)) return true;
    final data = await ref
        .read(weatherServiceProvider)
        .fetchWeather(
          latitude: location.latitude,
          longitude: location.longitude,
          date: dive.dateTime,
          entryTime: dive.effectiveEntryTime,
        );
    if (data == null) return false;
    // A later save may have moved the dive again while this was fetched:
    // the repository then writes nothing, and that save fetches its own.
    final fetchedFor = (
      siteId: dive.site?.id,
      entryTime: dive.effectiveEntryTime,
    );
    final repository = ref.read(diveRepositoryProvider);
    if (!replace) {
      final filled = await repository.fillDiveConditions(
        dive.id,
        fetchedFor: fetchedFor,
        windSpeed: data.windSpeed,
        windDirection: data.windDirection,
        cloudCover: data.cloudCover,
        precipitation: data.precipitation,
        humidity: data.humidity,
        weatherCode: data.weatherCode,
        airTemp: data.airTemp,
        surfacePressure: data.surfacePressure,
        source: WeatherSource.openMeteo,
        fetchedAt: DateTime.now(),
      );
      // After the save's own refresh, which the write has put out of date.
      if (filled) refreshAfterWeatherWrite({dive.id});
      return true;
    }
    // An hour the archive's models hold no values for (outside their
    // coverage) answers with an empty reading: that replaces nothing. Recent
    // hours are not such a case: the default model blend reaches the
    // present day (#5968).
    if (!data.hasReplacingValues) return false;
    final replaced = await repository.replaceDiveConditions(
      dive.id,
      fetchedFor: fetchedFor,
      // The weather the save left: one edited since wins over this fetch.
      replacing: replacedWeatherOf(dive),
      keepOwnDescription: true,
      windSpeed: data.windSpeed,
      windDirection: data.windDirection,
      cloudCover: data.cloudCover,
      precipitation: data.precipitation,
      humidity: data.humidity,
      weatherCode: data.weatherCode,
      airTemp: data.airTemp,
      surfacePressure: data.surfacePressure,
      source: WeatherSource.openMeteo,
      fetchedAt: DateTime.now(),
    );
    if (replaced) refreshAfterWeatherWrite({dive.id});
    return true;
  },
);

/// Whether the saved [dive] has a weather column a fill could still set.
bool _hasGap(Dive dive) =>
    dive.windSpeed == null ||
    dive.windDirection == null ||
    dive.cloudCover == null ||
    dive.precipitation == null ||
    dive.humidity == null ||
    dive.weatherCode == null ||
    dive.airTemp == null ||
    dive.surfacePressure == null;
