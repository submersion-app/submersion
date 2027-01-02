import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/garmin_connect/garmin_connect_client.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_import/domain/entities/imported_dive.dart';

/// A dive mapped from a Garmin FIT export, plus the device identity fields
/// needed to resolve/create the owning [DiveComputer] record (kept separate
/// from [DownloadedDive], which has no computer-identity fields of its own).
class GarminParsedDive {
  const GarminParsedDive({
    required this.dive,
    this.deviceModel,
    this.serialNumber,
    this.firmwareVersion,
    this.notes,
    this.weightKg,
    this.profileMissing = false,
  });

  final DownloadedDive dive;
  final String? deviceModel;
  final String? serialNumber;
  final String? firmwareVersion;

  /// The notes the diver wrote in Connect. Kept beside [dive] rather than on
  /// it because [DownloadedDive] has no notes field: a dive computer never
  /// reports any (issue #2410).
  final String? notes;

  /// The dive weight the diver entered in Connect, in kilograms.
  final double? weightKg;

  /// Whether the dive came from its Connect summary because Connect had no
  /// FIT file for it, so it has no depth profile (issue #2410).
  final bool profileMissing;
}

/// Converts an [ImportedDive] (as produced by the existing
/// `FitParserService.parseFitFile` from a downloaded Garmin FIT file) into a
/// [DownloadedDive], the same shape a BLE/USB dive computer download
/// produces -- so the rest of the import pipeline (tanks, gas switches,
/// duplicate detection, consolidation) is shared with [DiveComputerAdapter]
/// and the Suunto cloud adapter, rather than falling back to the
/// [ImportedDiveConverter] path that drops tanks and gas switches.
class GarminDiveMapper {
  const GarminDiveMapper._();

  /// Builds a dive from [summary] alone, for an activity Connect has no FIT
  /// file for, such as one entered by hand (issue #2410). The summary gives
  /// the date, duration, max depth and positions; there is no profile, and
  /// the device is plain "Garmin", since only a FIT file names the watch.
  static GarminParsedDive fromSummary(GarminActivitySummary summary) {
    final hasEntry = summary.latitude != null && summary.longitude != null;
    final hasExit =
        summary.exitLatitude != null && summary.exitLongitude != null;

    final dive = DownloadedDive(
      // Dive times are wall-clock-as-UTC; startTime is a real instant and
      // only stands in when Connect gave no local start.
      startTime: summary.localStartTime ?? summary.startTime,
      durationSeconds: summary.durationSeconds ?? 0,
      maxDepth: summary.maxDepth ?? 0,
      entryLatitude: hasEntry ? summary.latitude : null,
      entryLongitude: hasEntry ? summary.longitude : null,
      exitLatitude: hasExit ? summary.exitLatitude : null,
      exitLongitude: hasExit ? summary.exitLongitude : null,
      profile: const [],
      // The same fingerprint the FIT route uses, so a re-import finds it.
      rawFingerprint: _fingerprintFor(summary.activityId),
    );

    return GarminParsedDive(
      dive: dive,
      deviceModel: 'Garmin',
      notes: summary.notes,
      weightKg: summary.weightKg,
      profileMissing: true,
    );
  }

  static GarminParsedDive map(
    ImportedDive imported, {
    required int activityId,
    double? fallbackLatitude,
    double? fallbackLongitude,
    double? fallbackExitLatitude,
    double? fallbackExitLongitude,
    String? notes,
    double? weightKg,
  }) {
    final tanks = _mapTanks(imported.tanks);
    final gasSwitches = _mapGasSwitches(imported.gasSwitches);
    final profile = _mapProfile(imported.profile);

    // The FIT file's own entry position is only set when the watch already
    // had a GPS fix the instant it started recording -- easy to miss
    // underwater/on descent. Connect's activity list carries its own
    // start-position estimate (derived from the full track or phone-assisted
    // positioning), which fills the gap when the FIT file's is missing.
    // Both the FIT file's own position and the fallback are used as pairs --
    // never mixing a lat from one source with a long from the other.
    final hasFitEntryPosition =
        imported.latitude != null && imported.longitude != null;
    final hasFallbackEntryPosition =
        fallbackLatitude != null && fallbackLongitude != null;
    final entryLatitude = hasFitEntryPosition
        ? imported.latitude
        : (hasFallbackEntryPosition ? fallbackLatitude : null);
    final entryLongitude = hasFitEntryPosition
        ? imported.longitude
        : (hasFallbackEntryPosition ? fallbackLongitude : null);

    // The exit position works the same way: the FIT file's own end position
    // needs a fix after surfacing, and Connect's end estimate covers the gap.
    final hasFitExitPosition =
        imported.exitLatitude != null && imported.exitLongitude != null;
    final hasFallbackExitPosition =
        fallbackExitLatitude != null && fallbackExitLongitude != null;
    final exitLatitude = hasFitExitPosition
        ? imported.exitLatitude
        : (hasFallbackExitPosition ? fallbackExitLatitude : null);
    final exitLongitude = hasFitExitPosition
        ? imported.exitLongitude
        : (hasFallbackExitPosition ? fallbackExitLongitude : null);

    final dive = DownloadedDive(
      diveNumber: imported.diveNumber,
      startTime: imported.startTime,
      durationSeconds: imported.durationSeconds,
      maxDepth: imported.maxDepth,
      avgDepth: imported.avgDepth,
      minTemperature: imported.minTemperature,
      maxTemperature: imported.maxTemperature,
      entryLatitude: entryLatitude,
      entryLongitude: entryLongitude,
      exitLatitude: exitLatitude,
      exitLongitude: exitLongitude,
      profile: profile,
      tanks: tanks,
      gasSwitches: gasSwitches,
      events: _mapAlerts(imported.alerts),
      // A Garmin activity ID is stable and unique per dive, so it makes an
      // exact-match fingerprint for detectDuplicate -- re-running the import
      // skips already-imported dives instantly instead of relying solely on
      // fuzzy time/depth/duration matching.
      rawFingerprint: _fingerprintFor(activityId),
      decoAlgorithm: (imported.decoModel?.isNotEmpty ?? false)
          ? imported.decoModel
          : null,
      gfLow: imported.gfLow,
      gfHigh: imported.gfHigh,
      // The FIT dive_summary and dive_settings values a FIT file import keeps
      // (issue #1798). Without them the import derives a shorter bottom time
      // from the profile and drops the rest.
      bottomTimeSeconds: imported.bottomTimeSeconds,
      surfaceIntervalSeconds: imported.surfaceIntervalSeconds,
      waterType: _waterType(imported.waterType),
      cnsStart: imported.cnsStart,
      cnsEnd: imported.cnsEnd,
      otu: imported.otu,
      // The dive_summary N2 loading (issue #1977), which the download path
      // stores like any computer's tissue snapshot.
      computerTissue: imported.computerTissue,
    );

    return GarminParsedDive(
      dive: dive,
      deviceModel: imported.computerModel,
      serialNumber: imported.computerSerial,
      firmwareVersion: imported.computerFirmware,
      notes: notes,
      weightKg: weightKg,
    );
  }

  /// Maps FIT's water type name onto the log's [WaterType]. FIT's
  /// `en13319` (the EN 13319 standard density) and `custom` have no log
  /// equivalent and stay unset, as they do on a FIT file import.
  static WaterType? _waterType(String? fitName) {
    for (final type in WaterType.values) {
      if (type.name == fitName) return type;
    }
    return null;
  }

  static Uint8List _fingerprintFor(int activityId) =>
      Uint8List.fromList(utf8.encode('garmin-activity-$activityId'));

  static List<DownloadedTank> _mapTanks(List<ImportedTank> tanks) {
    return [
      for (final tank in tanks)
        DownloadedTank(
          index: tank.order,
          o2Percent: tank.o2Percent ?? 21.0,
          hePercent: tank.hePercent ?? 0.0,
          startPressure: tank.startPressureBar,
          endPressure: tank.endPressureBar,
          volumeLiters: tank.volumeLiters,
          transmitterSerial: tank.transmitterSerial,
        ),
    ];
  }

  static List<GasSwitchEvent> _mapGasSwitches(
    List<ImportedGasSwitch> gasSwitches,
  ) {
    return [
      for (final gasSwitch in gasSwitches)
        GasSwitchEvent(
          timeSeconds: gasSwitch.timeSeconds,
          depth: gasSwitch.depth ?? 0.0,
          toTankIndex: gasSwitch.tankIndex,
        ),
    ];
  }

  /// The watch's own alerts as download events, named by the event type they
  /// are stored as (issue #5447).
  static List<DownloadedEvent> _mapAlerts(List<ImportedDiveAlert> alerts) => [
    for (final alert in alerts)
      DownloadedEvent(
        timeSeconds: alert.timeSeconds,
        type: alert.alert.eventType.name,
        value: alert.alert.nativeCode,
        severity: alert.alert.severity,
      ),
  ];

  /// Maps profile samples 1:1. A sample with more than one simultaneous
  /// tank-pressure reading (multiple air-integration transmitters) carries
  /// them all in [ProfileSample.tankPressures] (issue #1223), as libdivecomputer
  /// downloads and Suunto Cloud imports do; a row per extra reading would
  /// repeat the sample's timestamp in the stored profile. The single
  /// pressure/tankIndex pair holds the last reading, as that field documents.
  static List<ProfileSample> _mapProfile(List<ImportedProfileSample> profile) {
    return [
      for (final sample in profile)
        ProfileSample(
          timeSeconds: sample.timeSeconds,
          depth: sample.depth,
          temperature: sample.temperature,
          heartRate: sample.heartRate,
          cns: sample.cns,
          ndl: sample.ndlSeconds,
          tts: sample.ttsSeconds,
          ceiling: sample.ceiling,
          pressure: sample.tankPressures?.lastOrNull?.pressureBar,
          tankIndex: sample.tankPressures?.lastOrNull?.tankIndex,
          tankPressures: _byTankIndex(sample.tankPressures),
        ),
    ];
  }

  /// [readings] as a list indexed by tank index, null where a tank has none,
  /// or null when there are fewer than two readings to hold. The FIT parser
  /// buckets readings by whole second, so one transmitter can land twice in
  /// a sample; its tank then holds the later reading, as the single pair
  /// does.
  static List<double?>? _byTankIndex(
    List<ImportedTankPressureSample>? readings,
  ) {
    if (readings == null || readings.length < 2) return null;
    final highest = readings.map((r) => r.tankIndex).reduce(math.max);
    final byTank = List<double?>.filled(highest + 1, null);
    for (final reading in readings) {
      byTank[reading.tankIndex] = reading.pressureBar;
    }
    return List.unmodifiable(byTank);
  }
}
