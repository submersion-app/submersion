import 'dart:typed_data';

import 'package:submersion/core/profile/event_depth_at_time.dart';
import 'package:submersion/features/dive_import/data/services/fit_parser_service.dart';
import 'package:submersion/features/dive_import/domain/entities/imported_dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_options.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/models/import_warning.dart';
import 'package:submersion/features/universal_import/data/parsers/import_parser.dart';
import 'package:submersion/features/universal_import/data/services/import_site_location.dart';

/// Parser adapter for Garmin FIT binary files.
///
/// Wraps [FitParserService] and converts its enriched [ImportedDive] output
/// into the unified [ImportPayload] format using the same keys UDDF imports
/// produce, so the shared `UddfEntityImporter` persists tanks, gas, deco, GPS
/// and CNS/OTU without any FIT-specific persistence code.
class FitImportParser implements ImportParser {
  final FitParserService _service;

  const FitImportParser({FitParserService service = const FitParserService()})
    : _service = service;

  @override
  List<ImportFormat> get supportedFormats => [ImportFormat.fit];

  @override
  Future<ImportPayload> parse(
    Uint8List fileBytes, {
    ImportOptions? options,
  }) async {
    final dive = await _service.parseFitFile(fileBytes);

    if (dive == null) {
      return const ImportPayload(
        entities: {},
        warnings: [
          ImportWarning(
            severity: ImportWarningSeverity.error,
            message:
                'Could not parse FIT file. '
                'The file may be corrupt or not contain dive data.',
          ),
        ],
      );
    }

    final sourceUuid = dive.sourceUuid ?? dive.sourceId;

    // FIT files carry no user-facing dive name (the sport message only holds
    // the sport profile, e.g. "Multi-Gas"). Garmin Connect encodes the dive
    // name in the exported filename, so seed the dive name from there.
    final nameFromFile = _diveNameFromFileName(options?.fileName);

    final diveData = <String, dynamic>{
      'name': ?nameFromFile,
      'dateTime': dive.startTime,
      'maxDepth': dive.maxDepth,
      'avgDepth': dive.avgDepth,
      // `duration` is bottom time (distinct from runtime); fall back to elapsed.
      'duration': dive.bottomTimeSeconds != null
          ? Duration(seconds: dive.bottomTimeSeconds!)
          : dive.duration,
      'runtime': dive.duration,
      'waterTemp': dive.minTemperature,
      'sourceId': dive.sourceId,
      'sourceUuid': sourceUuid,
    };

    if (dive.avgHeartRate != null) diveData['avgHeartRate'] = dive.avgHeartRate;
    if (dive.diveNumber != null) diveData['diveNumber'] = dive.diveNumber;
    if (dive.surfaceIntervalSeconds != null) {
      diveData['surfaceInterval'] = Duration(
        seconds: dive.surfaceIntervalSeconds!,
      );
    }
    if (dive.waterType != null) diveData['waterType'] = dive.waterType;
    if (dive.decoModel != null) diveData['decoAlgorithm'] = dive.decoModel;
    if (dive.gfLow != null) diveData['gradientFactorLow'] = dive.gfLow;
    if (dive.gfHigh != null) diveData['gradientFactorHigh'] = dive.gfHigh;
    if (dive.cnsStart != null) diveData['cnsStart'] = dive.cnsStart;
    if (dive.cnsEnd != null) diveData['cnsEnd'] = dive.cnsEnd;
    if (dive.otu != null) diveData['otu'] = dive.otu;
    if (dive.computerTissue != null) {
      diveData['computerTissue'] = dive.computerTissue;
    }
    if (dive.computerModel != null) {
      diveData['diveComputerModel'] = dive.computerModel;
    }
    if (dive.computerManufacturer != null) {
      diveData['diveComputerManufacturer'] = dive.computerManufacturer;
    }
    if (dive.computerSerial != null) {
      diveData['diveComputerSerial'] = dive.computerSerial;
    }
    if (dive.computerFirmware != null) {
      diveData['diveComputerFirmware'] = dive.computerFirmware;
    }
    // FIT is the one registered format that records a position without ever
    // describing a site, so the dive's own fix is all there is. It is judged
    // by the same rule a site's coordinates are, or a watch that wrote 0/0
    // for "no fix" would put the dive in the Atlantic (#2232).
    final entryFix = ImportSiteLocation.fix(dive.latitude, dive.longitude);
    if (entryFix != null) {
      diveData['latitude'] = entryFix.latitude;
      diveData['longitude'] = entryFix.longitude;
    }
    final exitFix = ImportSiteLocation.fix(
      dive.exitLatitude,
      dive.exitLongitude,
    );
    if (exitFix != null) {
      diveData['exitLatitude'] = exitFix.latitude;
      diveData['exitLongitude'] = exitFix.longitude;
    }

    if (dive.tanks.isNotEmpty) {
      diveData['tanks'] = dive.tanks.map((t) {
        final tank = <String, dynamic>{'order': t.order};
        if (t.startPressureBar != null) {
          tank['startPressure'] = t.startPressureBar;
        }
        if (t.endPressureBar != null) tank['endPressure'] = t.endPressureBar;
        if (t.volumeLiters != null) tank['volume'] = t.volumeLiters;
        if (t.transmitterSerial != null) {
          tank['transmitterSerial'] = t.transmitterSerial;
        }
        if (t.o2Percent != null || t.hePercent != null) {
          tank['gasMix'] = GasMix(
            o2: t.o2Percent ?? 21.0,
            he: t.hePercent ?? 0.0,
          );
        }
        return tank;
      }).toList();
    }

    if (dive.gasSwitches.isNotEmpty) {
      diveData['gasSwitches'] = dive.gasSwitches.map((s) {
        final gs = <String, dynamic>{
          'timestamp': s.timeSeconds,
          'tankIndex': s.tankIndex,
        };
        if (s.depth != null) gs['depth'] = s.depth;
        return gs;
      }).toList();
    }

    if (dive.alerts.isNotEmpty) {
      diveData['events'] = [
        for (final alert in dive.alerts)
          <String, dynamic>{
            'timestamp': alert.timeSeconds,
            'eventType': alert.alert.eventType.name,
            'value': alert.alert.nativeCode.toDouble(),
            'severity': alert.alert.severity.name,
            'depth': ?eventDepthAtTime(
              dive.profile,
              alert.timeSeconds,
              time: (s) => s.timeSeconds,
              depth: (s) => s.depth,
            ),
          },
      ];
    }

    if (dive.profile.isNotEmpty) {
      diveData['profile'] = dive.profile.map((s) {
        final point = <String, dynamic>{
          'timestamp': s.timeSeconds,
          'depth': s.depth,
        };
        if (s.temperature != null) point['temperature'] = s.temperature;
        if (s.heartRate != null) point['heartRate'] = s.heartRate;
        if (s.cns != null) point['cns'] = s.cns;
        if (s.n2Load != null) point['n2Load'] = s.n2Load;
        if (s.ndlSeconds != null) point['ndl'] = s.ndlSeconds;
        if (s.ttsSeconds != null) point['tts'] = s.ttsSeconds;
        if (s.ceiling != null) point['ceiling'] = s.ceiling;
        final tankPressures = s.tankPressures;
        if (tankPressures != null && tankPressures.isNotEmpty) {
          point['allTankPressures'] = tankPressures
              .map(
                (p) => <String, dynamic>{
                  'tankIndex': p.tankIndex,
                  'pressure': p.pressureBar,
                },
              )
              .toList();
        }
        return point;
      }).toList();
    }

    return ImportPayload(
      entities: {
        ImportEntityType.dives: [diveData],
      },
      warnings: [
        // A dive logged without a recorded profile still imports (#1605),
        // but the diver should know why its chart is empty.
        if (dive.profile.isEmpty)
          const ImportWarning(
            severity: ImportWarningSeverity.warning,
            code: ImportWarningCode.profileUnreadable,
            entityType: ImportEntityType.dives,
            message:
                'This file contains no depth samples, so the dive was '
                'imported without a profile.',
          ),
        if (_hasNoTankPressure(dive))
          const ImportWarning(
            severity: ImportWarningSeverity.info,
            code: ImportWarningCode.noTankPressure,
            entityType: ImportEntityType.dives,
            field: 'startPressure',
            message:
                'This file contains no tank pressure, so air consumption '
                'and SAC cannot be calculated.',
          ),
      ],
      metadata: {
        'sourceApp': 'Garmin',
        'sourceId': dive.sourceId,
        'sourceUuid': sourceUuid,
      },
    );
  }

  /// Whether the dive carries no usable cylinder pressure.
  ///
  /// FIT keeps pressure in `tank_summary` (323) and `tank_update` (319), which
  /// only air-integrated computers write. A file may still describe its gases
  /// through `dive_gas` (259), which yields tanks with a mix and nothing else;
  /// an empty tank list means not even that was present. Both cases leave the
  /// diver with no consumption figures, so both are worth reporting.
  static bool _hasNoTankPressure(ImportedDive dive) => dive.tanks.every(
    (t) => t.startPressureBar == null && t.endPressureBar == null,
  );

  /// Derives a dive name from the source [fileName]: drops the extension and
  /// a leading Garmin dive-number prefix (`22 `, `#7 `), which is redundant
  /// with the separately stored dive number. Returns null when nothing
  /// name-like remains (e.g. the stem is only a number or the file is
  /// unnamed), so the dive is simply left unnamed rather than labelled with a
  /// bare number.
  ///
  /// The prefix must be followed by whitespace, so a date-led name such as
  /// `2024-10-13 Night Dive` is preserved intact.
  static String? _diveNameFromFileName(String? fileName) {
    if (fileName == null) return null;
    var stem = fileName.trim();
    final dot = stem.lastIndexOf('.');
    if (dot > 0) stem = stem.substring(0, dot);
    stem = stem.replaceFirst(RegExp(r'^#?\d{1,4}\s+'), '').trim();
    if (stem.isEmpty || RegExp(r'^\d+$').hasMatch(stem)) return null;
    return stem;
  }
}
