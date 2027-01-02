import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/universal_import/data/services/divemate_values.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_cylinder_systems.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_note_lines.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_place_values.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_raw_types.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_weather_values.dart';

/// Optional Dive Log fields. Text parsers are shared with DiveMate, but
/// source-specific codes and column names are kept separate.
abstract final class DivingLogDiveFields {
  static void apply(
    Map<String, dynamic> dive,
    DivingLogRawDive raw,
    DivingLogLogbook book,
  ) {
    if (book.isDiveMate) return;
    final notes = <String>[];
    final waterCode = raw.waterCode == null || raw.waterCode == 0
        ? book.placesById[raw.placeId]?.water
        : raw.waterCode;
    final water = DivingLogPlaceValues.waterType(waterCode);
    if (water != null) {
      dive['waterType'] = water.name;
    } else if (waterCode == 4) {
      notes.add('Water type: Chlorinated');
    } else if (waterCode != null && waterCode != 0) {
      notes.add('Water type (Dive Log): $waterCode');
    }
    final rating = DiveMateValues.rating(raw.rating);
    if (rating != null) {
      dive['rating'] = rating;
    } else if (raw.rating != null && raw.rating != 0) {
      notes.add('Rating (Dive Log): ${raw.rating}');
    }
    final entry = switch (raw.entryCode) {
      1 => 'shore',
      2 => 'boat',
      5 => 'jetty',
      _ => null,
    };
    if (entry != null) {
      dive['entryMethod'] = entry;
    } else if (raw.entryCode == 3) {
      // Submersion has no Pool entry method.
      notes.add('Entry type: Pool');
    } else if (raw.entryCode != null && raw.entryCode != 0) {
      notes.add('Entry type (Dive Log): ${raw.entryCode}');
    }
    // Recognised weather words fill the structured fields; any word that is
    // not recognised keeps the whole text, so nothing is lost (#5578).
    final weather = divingLogWeather(raw.weather);
    if (weather.cloudCover case final c?) dive['cloudCover'] = c.name;
    if (weather.precipitation case final p?) dive['precipitation'] = p.name;
    if (weather.conditions.isNotEmpty) {
      dive['weatherConditions'] = weather.conditions;
    }
    if (weather.leftoverText case final text?) {
      dive['weatherDescription'] = text;
    }
    if (raw.surface != null) dive['surfaceConditions'] = raw.surface;
    if (raw.boat != null) dive['boatName'] = raw.boat;
    final current = DiveMateValues.current(raw.current);
    if (current != null) {
      dive['currentStrength'] = current.name;
    } else if (raw.current != null) {
      notes.add('Current: ${raw.current}');
    }
    final visibility = DiveMateValues.visibility(raw.horizontalVisibility);
    if (visibility.meters != null) {
      dive['visibilityMeters'] = visibility.meters;
    } else if (visibility.level != null) {
      dive['visibility'] = visibility.level!.name;
    } else if (visibility.text != null) {
      notes.add('Visibility: ${visibility.text}');
    }
    final interval = DiveMateValues.surfaceInterval(raw.surfaceInterval);
    if (interval != null) {
      dive['surfaceInterval'] = interval;
    } else if (raw.surfaceInterval != null && raw.surfaceInterval != '00:00') {
      notes.add('Surface interval: ${raw.surfaceInterval}');
    }

    // Dive Log also uses Altitude for measured pressure, with an mbar unit.
    final altitude = raw.altitude?.trim();
    if (altitude != null) {
      final pressureMatch = RegExp(
        r'^(\d+(?:[.,]\d+)?)\s*mbar$',
        caseSensitive: false,
      ).firstMatch(altitude);
      final pressure = pressureMatch == null
          ? null
          : double.tryParse(pressureMatch.group(1)!.replaceAll(',', '.'));
      final height = DivingLogPlaceValues.altitudeMeters(altitude);
      if (pressure != null && pressure.isFinite && pressure > 0) {
        dive['surfacePressure'] = pressure / 1000;
      } else if (height != null) {
        dive['altitude'] = height;
      } else if (!DivingLogNoteLines.isLowestAltitudeRange(altitude)) {
        notes.add('${DivingLogNoteLines.altitudePrefix}$altitude');
      }
    }

    final gas = raw.gasDescription?.trim();
    if (gas != null && gas.isNotEmpty) {
      // A computer that names only Buhlmann (a Halcyon Symbios writes
      // `BUHLMANN GF: 20/85`, #5278) gives no ZHL-16 variant; it maps to the
      // generic `buhlmann` that libdivecomputer imports also record. The
      // umlaut may arrive precomposed or as U plus a combining diaeresis.
      final factors = RegExp(
        r'^(ZHL-16[ABC]|B(?:U\u0308?|\u00DC|UE)HLMANN)\s+GF:\s*(\d{1,3})\s*/\s*(\d{1,3})$',
        caseSensitive: false,
        unicode: true,
      ).firstMatch(gas);
      final low = factors == null ? null : int.parse(factors.group(2)!);
      final high = factors == null ? null : int.parse(factors.group(3)!);
      if (gas.toLowerCase() == 'gauge') {
        dive['diveMode'] = 'gauge';
      } else if (low != null &&
          high != null &&
          low > 0 &&
          low <= high &&
          high <= 100) {
        final algorithm = factors!.group(1)!.toUpperCase();
        dive['decoAlgorithm'] = algorithm.startsWith('ZHL')
            ? algorithm
            : 'buhlmann';
        dive['gradientFactorLow'] = low;
        dive['gradientFactorHigh'] = high;
      } else if (!DivingLogNoteLines.isPlainGasName(
        gas,
        recorded: _recordedGases(dive),
      )) {
        notes.add('${DivingLogNoteLines.gasPrefix}$gas');
      }
    }
    // After the computer settings, so a gauge-mode dive stays gauge.
    notes.addAll(DivingLogCylinderSystems.apply(dive, raw));
    if (notes.isNotEmpty) {
      dive['notes'] = [
        if (dive['notes'] case final String previous when previous.isNotEmpty)
          previous,
        notes.join('\n'),
      ].join('\n\n');
    }
  }

  /// The gases other than air in the cylinders of [dive].
  static RecordedGases _recordedGases(Map<String, dynamic> dive) {
    final tanks = dive['tanks'];
    final mixes = [
      if (tanks is List)
        for (final tank in tanks)
          if (tank is Map)
            if (tank['gasMix'] case final GasMix mix) mix,
    ];
    return (
      nitrox: mixes.any((mix) => mix.isNitrox),
      helium: mixes.any((mix) => mix.isTrimix),
    );
  }
}
