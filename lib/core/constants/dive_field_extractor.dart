import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/domain/services/dive_participant_names.dart';
import 'package:submersion/features/dive_log/domain/services/exposure_protection_from_gear.dart';
import 'package:submersion/core/text/markdown/notes_plain_text.dart';
import 'package:submersion/core/utils/gas_compressibility.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart';
import 'package:submersion/features/dive_log/presentation/widgets/environment_enum_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Extension providing raw value extraction from [Dive] and [DiveSummary]
/// entities for each [DiveField].
extension DiveFieldExtractor on DiveField {
  /// Extract the raw value for this field from a full [Dive] entity.
  ///
  /// [DiveField.sac] yields bar/min from [Dive.sac] (in bar of one reference
  /// tank, no volume needed for it); [DiveField.rmv] yields L/min from
  /// [Dive.rmvFor] under [gasModel] (every tank with a volume). The two are
  /// separate columns, so there is no unit preference to thread through
  /// here.
  ///
  /// [diveTypeLabel] resolves a dive-type slug to its display label for
  /// [DiveField.diveTypeName]. On-screen callers pass the localizing resolver
  /// (`diveTypeLabel` in `dive_log/presentation/formatters/`) so the column
  /// honors the active locale (issue #643). Omitting it keeps the English slug
  /// capitalization, which is what locale-independent consumers want.
  /// [l10n] names [DiveField.primaryGas] and [DiveField.diluentGas] in the
  /// app language (issue #5744); on-screen callers pass it, and without it
  /// a gas keeps its English [GasMix.name]. It also names
  /// [DiveField.entryMethod] and [DiveField.exitMethod] as the dive detail
  /// page does (issue #6380); without it a method keeps its English
  /// [EntryMethod.displayName].
  /// [gasModel] selects the equation of state behind the RMV and gas consumed
  /// values and is ignored for every other field. Defaults to [GasModel.real]
  /// to match the AppSettings default (issue #828).
  /// [roleRanks] (`diveRoleRanksProvider`) lists the people of
  /// [DiveField.buddy] and [DiveField.diveMaster] in the diver's own order
  /// of dive roles, as the dive detail's Buddies card does (issue #5938);
  /// on-screen callers pass it, and without it they keep [Dive.buddies]'s
  /// order.
  dynamic extractFromDive(
    Dive dive, {
    GasModel gasModel = GasModel.real,
    String Function(String id)? diveTypeLabel,
    AppLocalizations? l10n,
    Map<String, int> roleRanks = const {},
  }) {
    String? gasName(GasMix? mix) => mix == null
        ? null
        : l10n == null
        ? mix.name
        : mix.localizedName(l10n);
    // On screen a method is named as the dive detail page names it: the
    // column header says entry or exit, so the cell holds the method alone
    // (issue #6380). The English displayName says "Shore Entry" and "Boat
    // Entry", which read wrong in the Exit Method column.
    String? methodName(EntryMethod? method) => method == null
        ? null
        : l10n == null
        ? method.displayName
        : method.localizedName(l10n);
    switch (this) {
      case DiveField.diveNumber:
        return dive.diveNumber;
      case DiveField.dateTime:
        return dive.effectiveEntryTime;
      case DiveField.siteName:
        return dive.site?.name;
      case DiveField.diveName:
        return dive.effectiveName ?? dive.site?.name;
      case DiveField.maxDepth:
        return dive.maxDepth;
      case DiveField.avgDepth:
        return dive.avgDepth;
      case DiveField.bottomTime:
        return dive.bottomTime;
      case DiveField.runtime:
        return dive.measuredRuntime;
      case DiveField.waterTemp:
        return dive.waterTemp;
      case DiveField.airTemp:
        return dive.airTemp;
      case DiveField.visibility:
        // Raw metric value, consistent with maxDepth and swellHeight: the
        // UnitFormatter converts at render time. Pre-v144 dives have no
        // measurement, so they fall back to the legacy bucket's English label.
        // A band-picked dive (issue #3226) yields its VisibilityRange, which
        // sorts after measured values and before legacy text.
        return dive.visibilityMeters ??
            dive.visibilityRange ??
            dive.visibility?.displayName;
      case DiveField.currentDirection:
        return dive.currentDirection?.displayName;
      case DiveField.currentStrength:
        return dive.currentStrength?.displayName;
      case DiveField.swellHeight:
        // A band pick (issue #5197) yields its range, as visibility's does.
        return dive.swellHeight ?? dive.swellRange;
      case DiveField.entryMethod:
        return methodName(dive.effectiveEntryMethod);
      case DiveField.exitMethod:
        return methodName(dive.exitMethod);
      case DiveField.waterType:
        return dive.effectiveWaterType?.displayName;
      case DiveField.altitude:
        return dive.effectiveAltitude;
      case DiveField.surfacePressure:
        return dive.surfacePressure;
      case DiveField.windSpeed:
        return dive.windSpeed;
      case DiveField.cloudCover:
        return dive.cloudCover?.displayName;
      case DiveField.precipitation:
        return dive.precipitation?.displayName;
      case DiveField.weatherConditions:
        return dive.weatherConditions.isEmpty
            ? null
            : [
                for (final c in WeatherCondition.values)
                  if (dive.weatherConditions.contains(c)) c.displayName,
              ].join(', ');
      case DiveField.humidity:
        return dive.humidity;
      case DiveField.weatherDescription:
        return dive.weatherDescription;
      case DiveField.surfaceConditions:
        return dive.surfaceConditions;
      // The gas columns read the first breathing cylinder: a suit inflation
      // bottle listed first is not the gas the dive was on (issue #4243).
      case DiveField.primaryGas:
        return gasName(dive.breathingTanks.firstOrNull?.gasMix);
      case DiveField.diluentGas:
        return gasName(dive.diluentGas);
      case DiveField.tankCount:
        return dive.tanks.length;
      case DiveField.startPressure:
        return dive.breathingTanks.firstOrNull?.startPressure;
      case DiveField.endPressure:
        return dive.breathingTanks.firstOrNull?.endPressure;
      case DiveField.sac:
        return dive.sac;
      case DiveField.rmv:
        return dive.rmvFor(gasModel);
      case DiveField.gasConsumed:
        return _computeGasConsumed(dive, gasModel);
      case DiveField.totalWeight:
        return dive.recordedWeightKg;
      case DiveField.diveComputerModel:
        return dive.diveComputerModel;
      case DiveField.gradientFactorLow:
        return dive.gradientFactorLow;
      case DiveField.gradientFactorHigh:
        return dive.gradientFactorHigh;
      case DiveField.decoAlgorithm:
        return dive.decoAlgorithm;
      case DiveField.decoConservatism:
        return dive.decoConservatism;
      case DiveField.cnsStart:
        return null;
      case DiveField.cnsEnd:
        return null;
      case DiveField.otu:
        return null;
      case DiveField.diveMode:
        return dive.diveMode.name.toUpperCase();
      case DiveField.setpointLow:
        return dive.setpointLow;
      case DiveField.setpointHigh:
        return dive.setpointHigh;
      case DiveField.setpointDeco:
        return dive.setpointDeco;
      // With name suffixes (issue #5795); the exports read the bare names.
      case DiveField.buddy:
        return dive.resolvedBuddyLabels(roleRanks: roleRanks);
      case DiveField.diveMaster:
        return dive.resolvedDiveMasterLabels(roleRanks: roleRanks);
      case DiveField.siteLocation:
        return dive.site?.locationString;
      case DiveField.diveCenterName:
        return dive.diveCenter?.name;
      case DiveField.diveOperator:
        return dive.diveOperator;
      case DiveField.boatName:
        return dive.boatName;
      case DiveField.boatCaptain:
        return dive.boatCaptain;
      case DiveField.siteLatitude:
        return dive.site?.location?.latitude;
      case DiveField.siteLongitude:
        return dive.site?.location?.longitude;
      case DiveField.tripName:
        return dive.trip?.name;
      case DiveField.ratingStars:
        return dive.rating;
      case DiveField.isFavorite:
        return dive.isFavorite;
      case DiveField.excludedFromStats:
        return dive.excludedFromStats;
      case DiveField.excludedFromGasStats:
        return dive.excludedFromGasStats;
      case DiveField.windDirection:
        return dive.windDirection?.displayName;
      case DiveField.scrubberType:
        return dive.scrubber?.type;
      case DiveField.scrubberDuration:
        return dive.scrubber?.ratedMinutes;
      case DiveField.exposureProtection:
        return dive.effectiveExposureProtection?.displayName;
      case DiveField.notes:
        return dive.notes.isNotEmpty ? markdownToPlainText(dive.notes) : null;
      case DiveField.tags:
        return dive.tags.map((t) => t.name).toList();
      case DiveField.importSource:
        return dive.importSource;
      case DiveField.diveTypeName:
        return diveTypeLabel == null
            ? dive.diveTypeNames.join(', ')
            : dive.diveTypeIds.map(diveTypeLabel).join(', ');
      case DiveField.surfaceInterval:
        return dive.surfaceInterval;
    }
  }

  /// Extract the raw value for this field from a [DiveSummary].
  ///
  /// Returns null for fields not available on [DiveSummary].
  ///
  /// See [extractFromDive] for [diveTypeLabel].
  dynamic extractFromSummary(
    DiveSummary summary, {
    String Function(String id)? diveTypeLabel,
  }) {
    switch (this) {
      case DiveField.diveNumber:
        return summary.diveNumber;
      case DiveField.dateTime:
        return summary.entryTime ?? summary.dateTime;
      case DiveField.siteName:
        return summary.siteName;
      case DiveField.diveName:
        return summary.effectiveName ?? summary.siteName;
      case DiveField.maxDepth:
        return summary.maxDepth;
      case DiveField.avgDepth:
        return null;
      case DiveField.bottomTime:
        return summary.bottomTime;
      case DiveField.runtime:
        return summary.runtime;
      case DiveField.waterTemp:
        return summary.waterTemp;
      case DiveField.ratingStars:
        return summary.rating;
      case DiveField.isFavorite:
        return summary.isFavorite;
      case DiveField.diveMode:
        return summary.diveMode.name.toUpperCase();
      case DiveField.diveTypeName:
        return summary.diveTypeIds
            .map(diveTypeLabel ?? Dive.diveTypeDisplayName)
            .join(', ');
      case DiveField.tags:
        return summary.tags.map((t) => t.name).toList();
      case DiveField.siteLocation:
        return summary.siteLocation;
      case DiveField.siteLatitude:
        return summary.siteLatitude;
      case DiveField.siteLongitude:
        return summary.siteLongitude;
      default:
        return null;
    }
  }
}

/// Compute the total gas consumed in liters across the breathing cylinders
/// of a [Dive]; a suit inflation bottle is not breathed (issue #4243), and an
/// Avelo Hydrotank's pressure drop is no gas consumed (issue #4657), so only
/// the cylinders that measure it count, as in the gas used statistics.
double? _computeGasConsumed(Dive dive, GasModel gasModel) {
  final tanks = dive.breathingTanks;
  if (tanks.isEmpty) return null;
  double total = 0;
  for (final tank in tanks) {
    if (!tank.role.pressureMeasuresGasUse) continue;
    final start = tank.startPressure;
    final end = tank.endPressure;
    final volume = consumptionVolume(tank, tanks);
    if (start == null || end == null || volume == null || end >= start) {
      continue;
    }
    total += gasVolumeBetween(
      tankSizeLiters: volume,
      startBar: start,
      endBar: end,
      o2Percent: tank.gasMix.o2,
      hePercent: tank.gasMix.he,
      model: gasModel,
    );
  }
  return total > 0 ? total : null;
}
