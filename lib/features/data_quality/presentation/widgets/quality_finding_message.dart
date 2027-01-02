import 'package:submersion/core/utils/elapsed_duration_format.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/utils/minutes_seconds.dart';
import 'package:submersion/core/utils/gas_percent.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding_subjects.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart'
    show GasMix;
import 'package:submersion/features/dive_log/presentation/widgets/tank_enum_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

class QualityUnitFormatters {
  const QualityUnitFormatters({
    required this.depth,
    required this.depthRate,
    required this.pressure,
    required this.temperature,
    required this.temperatureDelta,
    required this.sac,
    required this.date,
    required this.dateTime,
    required this.limitDepth,
    required this.time,
  });
  final String Function(double meters) depth;

  /// Formats a vertical rate given in m/min, including the rate unit.
  final String Function(double metersPerMinute) depthRate;

  /// Formats a limit depth such as a MOD, rounded DOWN so it never reads
  /// deeper than the gas may be taken. Required, so no formatter set can
  /// silently round a limit to nearest.
  final String Function(double meters) limitDepth;
  final String Function(double bar) pressure;
  final String Function(double celsius) temperature;

  /// Formats a temperature DIFFERENCE given in Celsius. Not [temperature]:
  /// a difference scales without the offset a reading's conversion adds, so
  /// a 3 C jump reads 5.4 F, never 37.4 F (issue #4209).
  final String Function(double celsiusDelta) temperatureDelta;

  /// Formats an RMV given in L/min into the diver's preferred volume unit
  /// (L/min vs cuft/min), including the unit suffix.
  final String Function(double litersPerMin) sac;

  /// Formats a (UTC) calendar date in the diver's configured date-format
  /// preference, so a clock finding reads "01/06/1900" or "1900-06-01" to
  /// match the rest of the app instead of an ISO timestamp.
  final String Function(DateTime date) date;

  /// Formats a calendar date together with its clock time, in the diver's
  /// date-format and 12h/24h preferences. Identifying a dive needs the time
  /// as well as the day: repetitive dives share a date, and the findings that
  /// pair two of them are exactly the ones minutes apart.
  final String Function(DateTime dateTime) dateTime;

  /// Formats a clock time alone in the diver's 12h/24h preference, for a
  /// finding that already names the day (issue #2853).
  final String Function(DateTime time) time;
}

class QualityFindingMessage {
  const QualityFindingMessage({required this.title, required this.detail});
  final String title;
  final String detail;
}

String detectorTitle(AppLocalizations l10n, String detectorId) =>
    switch (detectorId) {
      'clock_offset' => l10n.dataQuality_detector_clock_offset,
      'duplicate' => l10n.dataQuality_detector_duplicate,
      'split_pair' => l10n.dataQuality_detector_split_pair,
      'sample_gap' => l10n.dataQuality_detector_sample_gap,
      'depth_spike' => l10n.dataQuality_detector_depth_spike,
      'impossible_rate' => l10n.dataQuality_detector_impossible_rate,
      'temp_anomaly' => l10n.dataQuality_detector_temp_anomaly,
      'pressure_anomaly' => l10n.dataQuality_detector_pressure_anomaly,
      'gas_mod' => l10n.dataQuality_detector_gas_mod,
      'impossible_gas_mix' => l10n.dataQuality_detector_impossible_gas_mix,
      'tank_assignment' => l10n.dataQuality_detector_tank_assignment,
      'missing_gas_switch' => l10n.dataQuality_detector_missing_gas_switch,
      'transmitter_role' => l10n.dataQuality_detector_transmitter_role,
      'unknown_transmitter' => l10n.dataQuality_detector_unknown_transmitter,
      'transmitter_gear_serial_mismatch' =>
        l10n.dataQuality_detector_transmitter_gear_serial_mismatch,
      'teric_serial_order' => l10n.dataQuality_detector_teric_serial_order,
      'source_conflict' => l10n.dataQuality_detector_source_conflict,
      'shared_gear_overlap' => l10n.dataQuality_detector_shared_gear_overlap,
      'starter_cylinder' => l10n.dataQuality_detector_starter_cylinder,
      _ => detectorId,
    };

/// Renders a finding's numeric params into localized copy. Facts in, prose
/// out -- the row itself never stores prose, so a finding synced from a
/// metric German desktop renders correctly on an imperial English phone.
/// [sourceName] names the source a source finding is about, as the card's
/// "Recorded by" line does.
/// [tanks] are the cylinders as they are now, by id: a finding stores each
/// one's place as of its scan, which numbers it only when the cylinder is
/// gone or [tanks] is not at hand (issue #5806).
QualityFindingMessage buildFindingMessage(
  AppLocalizations l10n,
  QualityFinding f,
  QualityUnitFormatters fmt, {
  String? sourceName,
  Map<String, QualityTankRef> tanks = const {},
}) {
  final p = f.params;
  final numberOf = _CylinderNumbers(tanks);
  double d(String key) => (p[key] as num?)?.toDouble() ?? 0;
  int i(String key) => (p[key] as num?)?.toInt() ?? 0;
  // Absent on gas findings stored before the detector recorded helium.
  final he = (p['hePercent'] as num?)?.toDouble();

  final title = detectorTitle(l10n, f.detectorId);
  String detail;
  switch (f.detectorId) {
    case 'clock_offset':
      if (p.containsKey('profileOffsetSeconds')) {
        // How far the source's samples sit from where they fit (#4296).
        final minutes = (i('profileOffsetSeconds').abs() / 60).round();
        detail = l10n.dataQuality_msg_clock_profileFit(minutes);
      } else if (p.containsKey('offsetHours')) {
        // The secondary source reads `offsetHours` later than the primary, so
        // a positive offset is a clock running ahead.
        final hours = i('offsetHours');
        detail = hours < 0
            ? l10n.dataQuality_msg_clock_offsetBehind(-hours)
            : l10n.dataQuality_msg_clock_offsetAhead(hours);
      } else if (p.containsKey('overlapMinutes')) {
        detail = l10n.dataQuality_msg_clock_overlap(i('overlapMinutes'));
      } else {
        // Stored as UTC epoch millis; reconstruct with isUtc so the displayed
        // year/date and the ancient-vs-future split don't drift by timezone.
        // Render through the diver's date formatter (not an ISO timestamp);
        // the UTC calendar fields format as-is, preserving the stored
        // wall-clock.
        final date = DateTime.fromMillisecondsSinceEpoch(
          i('entryTimeMs'),
          isUtc: true,
        );
        final dateText = fmt.date(date);
        detail = date.year < 1950
            ? l10n.dataQuality_msg_clock_ancient(dateText)
            : l10n.dataQuality_msg_clock_future(dateText);
      }
    case 'duplicate' when p['profileMatch'] == true:
      final clocks = Duration(seconds: i('clockDiffSeconds'));
      detail = clocks < const Duration(minutes: 1)
          ? l10n.dataQuality_msg_duplicateProfile_sameClock
          : l10n.dataQuality_msg_duplicateProfile(formatElapsed(l10n, clocks));
    case 'duplicate':
      detail = l10n.dataQuality_msg_duplicate(
        (d('score') * 100).round(),
        i('timeDiffMinutes'),
      );
    case 'split_pair':
      detail = l10n.dataQuality_msg_split((i('gapSeconds') / 60).round());
    case 'sample_gap':
      detail = l10n.dataQuality_msg_gap(
        i('gapCount'),
        qualityDurationLabel(l10n, i('longestGapSeconds')),
      );
    case 'depth_spike':
      if (p.containsKey('storedMaxDepth')) {
        detail = l10n.dataQuality_msg_maxDepthMismatch(
          fmt.depth(d('storedMaxDepth')),
          fmt.depth(d('profileMaxDepth')),
        );
      } else if (p.containsKey('minDepth')) {
        detail = l10n.dataQuality_msg_negativeDepth(i('sampleCount'));
      } else {
        final at = i('atSeconds');
        detail = l10n.dataQuality_msg_spike(
          fmt.depth(d('depth')),
          '${at ~/ 60}:${(at % 60).toString().padLeft(2, '0')}',
        );
      }
    case 'impossible_rate':
      detail = l10n.dataQuality_msg_rate(
        fmt.depthRate(d('maxRateMetersPerMinute')),
        qualityDurationLabel(l10n, i('durationSeconds')),
      );
    case 'temp_anomaly':
      if (p.containsKey('deltaC')) {
        detail = l10n.dataQuality_msg_tempJump(
          fmt.temperatureDelta(d('deltaC')),
        );
      } else if (p.containsKey('waterTempC')) {
        detail = l10n.dataQuality_msg_tempScalar(
          fmt.temperature(d('waterTempC')),
        );
      } else {
        detail = l10n.dataQuality_msg_tempRange(
          fmt.temperature(d('minTempC')),
          fmt.temperature(d('maxTempC')),
        );
        if (p['fahrenheitAsKelvinSuspected'] == true) {
          detail = '$detail ${l10n.dataQuality_msg_tempUnitBug}';
        }
      }
    case 'pressure_anomaly':
      if (p.containsKey('crossedTankIdB')) {
        detail = l10n.dataQuality_msg_pressureCrossed(
          numberOf(p, position: 'tankPositionA'),
          numberOf(p, id: 'crossedTankIdB', position: 'tankPositionB'),
        );
      } else if (p.containsKey('startBar') && p.containsKey('endBar')) {
        detail = l10n.dataQuality_msg_pressureSwap(
          fmt.pressure(d('endBar')),
          fmt.pressure(d('startBar')),
        );
      } else if (p.containsKey('recordBar')) {
        detail = l10n.dataQuality_msg_pressureEndpoint(
          fmt.pressure(d('recordBar')),
          fmt.pressure(d('seriesBar')),
        );
      } else if (p.containsKey('mixedSources')) {
        detail = l10n.dataQuality_msg_pressureMixed;
      } else if (p.containsKey('dropoutCount')) {
        detail = l10n.dataQuality_msg_pressureDropout(
          (p['dropoutCount'] as num?)?.toInt() ?? 1,
        );
      } else if (p.containsKey('riseBar')) {
        detail = l10n.dataQuality_msg_pressureRise(fmt.pressure(d('riseBar')));
      } else {
        detail = l10n.dataQuality_msg_sac(fmt.sac(d('surfaceLpm')));
      }
    case 'gas_mod':
      if (p.containsKey('peakPpO2')) {
        detail = l10n.dataQuality_msg_ppo2(
          d('peakPpO2').toStringAsFixed(2),
          qualityGasLabel(l10n, d('o2Percent'), he),
          fmt.depth(d('depthAtPeak')),
        );
      } else if (p.containsKey('switchDepth')) {
        detail = l10n.dataQuality_msg_switchMod(
          fmt.depth(d('switchDepth')),
          fmt.limitDepth(d('modMeters')),
        );
      } else {
        detail = l10n.dataQuality_msg_hypoxic(
          qualityGasLabel(l10n, d('o2Percent'), he),
        );
      }
    case 'impossible_gas_mix':
      detail = _impossibleGasMixDetail(l10n, p, numberOf);
    case 'starter_cylinder':
      detail = l10n.dataQuality_msg_starterCylinder(numberOf(p));
    case 'unknown_transmitter':
      detail = l10n.dataQuality_msg_unknownTransmitter(
        (p['serial'] as String?) ?? '',
      );
    case 'transmitter_gear_serial_mismatch':
      detail = l10n.dataQuality_msg_transmitterGearSerialMismatch(
        (p['serial'] as String?) ?? '',
      );
    case 'teric_serial_order':
      final serials = p['serials'];
      detail = l10n.dataQuality_msg_tericSerialOrder(
        [
          if (serials is Map)
            for (final MapEntry(:key, :value) in serials.entries)
              l10n.dataQuality_msg_tericSerialPair('$key', '$value'),
        ].join(l10n.dataQuality_msg_tericSerialListSeparator),
      );
    case 'missing_gas_switch':
      detail = _missingSwitchDetail(l10n, p, fmt, numberOf);
    case 'tank_assignment':
      detail = p.containsKey('inactiveDropBar')
          ? l10n.dataQuality_msg_tankInactive(
              fmt.pressure(d('inactiveDropBar')),
            )
          : p['copiedSeries'] == true
          ? (_copiedOntoOneGas(p)
                ? l10n.dataQuality_msg_copiedSeriesRoles
                : l10n.dataQuality_msg_copiedSeries)
          : l10n.dataQuality_msg_twinTanks;
    case 'transmitter_role':
      final role = TankRole.values.asNameMap()[p['role']];
      detail = l10n.dataQuality_msg_transmitterRoleBailout(
        numberOf(p),
        role?.localizedName(l10n) ?? '',
        fmt.pressure(d('ocDropBar')),
      );
    case 'source_conflict':
      // With the source's name known, each value says whose it is, so the
      // diver can tell the plausible side at a glance (issue #4574).
      // A reference that is only the longest source (no source is marked
      // primary) is not called primary. A depth read within a partial
      // recording's window is the primary's over that stretch only.
      String primary(String value) {
        if (sourceName == null || p['referenceIsPrimary'] == false) {
          return value;
        }
        return p['primaryWindowed'] == true
            ? l10n.dataQuality_msg_sourceValuePrimaryWindow(value)
            : l10n.dataQuality_msg_sourceValuePrimary(value);
      }

      String other(String value) => sourceName == null
          ? value
          : l10n.dataQuality_msg_sourceValueNamed(value, sourceName);
      if (p.containsKey('primaryMaxDepth')) {
        detail = l10n.dataQuality_msg_sourceDepth(
          primary(fmt.depth(d('primaryMaxDepth'))),
          other(fmt.depth(d('sourceMaxDepth'))),
        );
        if (p['salinitySettingSuspected'] == true) {
          detail = '$detail ${l10n.dataQuality_msg_salinityHint}';
        }
      } else if (p.containsKey('primarySeconds')) {
        detail = l10n.dataQuality_msg_sourceDuration(
          primary(qualityDurationLabel(l10n, i('primarySeconds'))),
          other(qualityDurationLabel(l10n, i('sourceSeconds'))),
        );
      } else {
        detail = l10n.dataQuality_msg_sourceTemp(
          primary(fmt.temperature(d('primaryTempC'))),
          other(fmt.temperature(d('sourceTempC'))),
        );
      }
    case 'shared_gear_overlap':
      detail = _sharedGearDetail(l10n, p, fmt);
    default:
      detail = '';
  }
  return QualityFindingMessage(title: title, detail: detail);
}

/// The number a message gives a cylinder, from 1.
class _CylinderNumbers {
  const _CylinderNumbers(this.tanks);

  final Map<String, QualityTankRef> tanks;

  /// The number of the cylinder [entry] names under [id] as its dive lists
  /// it now, else its place stored under [position], 0-based. A stored value
  /// of the wrong type reads as missing.
  int call(
    Map<String, Object?> entry, {
    String id = 'tankId',
    String position = 'tankPosition',
  }) =>
      tanks[entry[id]]?.number ??
      switch (entry[position]) {
        final num v => v.toInt() + 1,
        _ => 1,
      };
}

/// Whether a copied-series finding's two cylinders hold one gas, so only
/// their roles told them apart (issue #5608).
bool _copiedOntoOneGas(Map<String, Object?> p) {
  double mix(String key) => (p[key] as num?)?.toDouble() ?? 0;
  return (mix('o2PercentA') - mix('o2PercentB')).abs() <= 0.5 &&
      (mix('hePercentA') - mix('hePercentB')).abs() <= 0.5;
}

/// What making a Conflicting sources finding's source primary changes: the
/// value the finding compares becomes that source's (issue #4574). Null for
/// any other finding.
String? setPrimarySourceEffect(
  AppLocalizations l10n,
  QualityFinding f,
  QualityUnitFormatters fmt,
) {
  if (f.detectorId != 'source_conflict') return null;
  final p = f.params;
  return switch (p) {
    {'sourceMaxDepth': final num depth} =>
      l10n.dataQuality_setPrimary_effectDepth(fmt.depth(depth.toDouble())),
    {'sourceSeconds': final num seconds} =>
      l10n.dataQuality_setPrimary_effectDuration(
        qualityDurationLabel(l10n, seconds.toInt()),
      ),
    {'sourceTempC': final num temp} => l10n.dataQuality_setPrimary_effectTemp(
      fmt.temperature(temp.toDouble()),
    ),
    _ => null,
  };
}

/// A duration in a finding message: seconds while that is the natural unit,
/// whole minutes from two minutes on, so a 1620 s run reads "27 min".
String qualityDurationLabel(AppLocalizations l10n, int seconds) => seconds < 120
    ? l10n.dataQuality_unit_seconds(seconds)
    : l10n.dataQuality_unit_minutes((seconds / 60).round());

/// The missing-switch finding's text (issue #165): every switch it offers,
/// or the restart that kept it from offering any, then every start it held
/// back for being deeper than its gas's MOD.
String _missingSwitchDetail(
  AppLocalizations l10n,
  Map<String, Object?> p,
  QualityUnitFormatters fmt,
  _CylinderNumbers number,
) {
  List<Map<String, Object?>> entries(String key) => [
    if (p[key] case final List list)
      for (final e in list)
        if (e is Map) e.cast<String, Object?>(),
  ];
  // A stored value of the wrong type reads as missing, as the repair
  // mapping skips such an entry, rather than failing the card.
  num? n(Map<String, Object?> e, String k) => switch (e[k]) {
    final num v => v,
    _ => null,
  };
  double d(Map<String, Object?> e, String k) => n(e, k)?.toDouble() ?? 0;
  int seconds(Map<String, Object?> e) => n(e, 't')?.toInt() ?? 0;
  String gas(Map<String, Object?> e) =>
      qualityGasLabel(l10n, d(e, 'o2Percent'), n(e, 'hePercent')?.toDouble());

  final switches = entries('missingSwitches');
  final deep = entries('deepStarts');
  final restart = switch (p['unplacedRestart']) {
    final Map map => map.cast<String, Object?>(),
    _ => null,
  };
  final sentences = <String>[
    if (switches.isNotEmpty)
      l10n.dataQuality_msg_missingSwitches(
        switches.length,
        switches
            .map(
              (e) => l10n.dataQuality_msg_missingSwitchItem(
                number(e),
                gas(e),
                formatMinutesSeconds(seconds(e)),
                fmt.depth(d(e, 'depth')),
              ),
            )
            .join(l10n.dataQuality_msg_missingSwitchSeparator),
      ),
    if (restart != null)
      l10n.dataQuality_msg_missingSwitchUnplaced(
        number(restart),
        gas(restart),
        formatMinutesSeconds(seconds(restart)),
      ),
    // Every too-deep start, the first opening the message when nothing
    // before it does.
    for (final (i, e) in deep.indexed)
      (i == 0 && switches.isEmpty && restart == null
          ? l10n.dataQuality_msg_missingSwitchDeep
          : l10n.dataQuality_msg_missingSwitchDeepAlso)(
        number(e),
        gas(e),
        fmt.depth(d(e, 'depth')),
        fmt.limitDepth(d(e, 'modMeters')),
      ),
  ];
  return sentences.join(' ');
}

/// "Cylinder {n} is recorded as {o2}% O2 and {he}% He ..." (issue #4714),
/// naming the mix meant when the finding carries one. The stored shares are
/// shown as the app shows any gas percentage, a tenth at most in the
/// locale's convention: 3200 reads 3200, an analysed 3212.5 keeps its half
/// (3212,5 under de), and an import's binary noise reads 2900.
String _impossibleGasMixDetail(
  AppLocalizations l10n,
  Map<String, Object?> p,
  _CylinderNumbers numberOf,
) {
  double? n(String key) => switch (p[key]) {
    final num v => v.toDouble(),
    _ => null,
  };
  // Rounded to a tenth first, the shared formatter's precision, so an
  // import's binary noise (2899.9999999999995) reads as a whole 2900.
  String share(String key) =>
      formatGasPercentValue(double.parse((n(key) ?? 0).toStringAsFixed(1)));

  final number = numberOf(p);
  final o2 = n('correctedO2Percent');
  final he = n('correctedHePercent');
  if (o2 != null && he != null) {
    return l10n.dataQuality_msg_impossibleGasMixScaled(
      number,
      share('o2Percent'),
      share('hePercent'),
      qualityGasLabel(l10n, o2, he),
    );
  }
  return l10n.dataQuality_msg_impossibleGasMix(
    number,
    share('o2Percent'),
    share('hePercent'),
  );
}

/// The mix a gas finding names. Air and oxygen are words and translate;
/// nitrox and trimix keep their international notation (EAN32, Tx 18/45),
/// so a trimix keeps its helium instead of reading as nitrox (issue #4209).
///
/// A null [hePercent] is a finding stored before the detector recorded it.
/// Its helium is unknown, so it names the oxygen share alone rather than
/// calling a Tx 21/35 "Air"; the next scan rewrites it.
String qualityGasLabel(
  AppLocalizations l10n,
  double o2Percent,
  double? hePercent,
) {
  if (hePercent == null) return '${o2Percent.round()}% O2';
  final mix = GasMix(o2: o2Percent, he: hePercent);
  if (mix.isAir) return l10n.gas_air_displayName;
  if (mix.isOxygen) return l10n.gas_oxygen_displayName;
  return mix.name;
}

/// "{item} is on {diverA}'s dive at {timeA} and {diverB}'s dive at
/// {timeB}." in the params' dive order (ascending dive id, so the same on
/// every device), plus the installed parts (issue #2853). Entry times are
/// UTC wall-clock instants, rebuilt with isUtc so they format as recorded.
String _sharedGearDetail(
  AppLocalizations l10n,
  Map<String, Object?> p,
  QualityUnitFormatters fmt,
) {
  final dives = p['dives'];
  final sides = dives is Map
      ? [
          for (final s in dives.values)
            if (s is Map) s,
        ]
      : const <Map>[];
  if (sides.length != 2) return '';
  String name(Map s) {
    final n = s['diverName'];
    return n is String && n.isNotEmpty ? n : l10n.sharedItems_ownerUnknown;
  }

  String time(Map s) => fmt.time(
    DateTime.fromMillisecondsSinceEpoch(
      (s['entryMs'] as num?)?.toInt() ?? 0,
      isUtc: true,
    ),
  );

  var detail = l10n.dataQuality_msg_shared_gear_overlap(
    p['itemName'] as String? ?? '',
    name(sides[0]),
    time(sides[0]),
    name(sides[1]),
    time(sides[1]),
  );
  final parts = (p['partIds'] as List?)?.length ?? 0;
  if (parts > 0) {
    detail = '$detail ${l10n.dataQuality_msg_shared_gear_overlap_parts(parts)}';
  }
  return detail;
}
