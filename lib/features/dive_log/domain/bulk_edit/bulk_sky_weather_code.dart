import 'package:flutter/foundation.dart' show setEquals;

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/domain/weather_conditions.dart';

/// Whether [write] sets the sky of a dive (its cloud cover, precipitation or
/// weather conditions) and leaves the forecast's weather code to the rule
/// below. A write that names the code itself, as a conditions fetch does,
/// is left as written.
///
/// Bulk edit, the table editor and logbook rules write through here, so a
/// sky they change reads on the dive page as the diver's own does in the
/// dive editor (`weatherSkyEdited`, issue #5683).
bool writesSky(DivesCompanion write) =>
    (write.cloudCover.present ||
        write.precipitation.present ||
        write.weatherConditions.present) &&
    !write.weatherCode.present;

/// Whether [write] onto the dive stored as [row] must clear its weather code:
/// the dive has one, and [write] changes its sky. The dive page names the
/// sky from the code before the diver's own values, and a refetch reads Fog
/// and Thunderstorm back from it, so a sky the diver changes cannot keep the
/// forecast's code. A dive whose sky [write] leaves as it was keeps its code.
///
/// Conditions compare as sets, so the same conditions in another order, or
/// none stored as an empty list, are not a change.
bool clearsWeatherCode(DivesCompanion write, Dive row) {
  if (row.weatherCode == null || !writesSky(write)) return false;
  return (write.cloudCover.present &&
          write.cloudCover.value != row.cloudCover) ||
      (write.precipitation.present &&
          write.precipitation.value != row.precipitation) ||
      (write.weatherConditions.present &&
          !setEquals(
            decodeWeatherConditions(write.weatherConditions.value),
            decodeWeatherConditions(row.weatherConditions),
          ));
}
