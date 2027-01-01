import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:submersion/core/constants/profile_metrics.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/computer_metric_visibility.dart';
import 'package:submersion/features/dive_log/presentation/widgets/right_axis_metric_menu.dart';

/// A metric an overlaid source can draw its own trace of, alongside the
/// active source's. Metrics missing here (heart rate, SAC, markers, tank
/// pressures) are only ever drawn for the active source.
enum LegendMetric {
  depth,
  temperature,
  decoStops,
  ceiling,
  ndl,
  tts,
  gtr,
  cns,
  otu,
  ppO2,
  ppN2,
  ppHe,
  mod,
  density,
  gf,
  surfaceGf,
  meanDepth,
}

/// An overlaid source as the legend sees it: its display name, which metrics
/// it has data for, and how its traces are coloured.
@immutable
class LegendOverlaySource {
  final String name;

  /// Metrics this source has data for; a trace is drawn (and listed) for each
  /// that is switched on.
  final Set<LegendMetric> metrics;

  /// When true the source's traces are lighter tints of each metric's own
  /// colour, by position in the overlay list. When false every trace uses
  /// [color] (a planned profile, for instance).
  final bool tintByMetric;
  final Color color;

  /// This source's band is its computer's stops while its ceiling line is
  /// calculated, so its ceiling entry says so (issue #2552).
  final bool labelCeilingAsCalculated;

  /// See [ProfileLegendConfig.hasComputerStopInfo].
  final bool? hasComputerStopInfo;

  /// See [ProfileLegendConfig.recordedComputerMetrics].
  final Set<ComputerMetric>? recordedComputerMetrics;

  const LegendOverlaySource({
    required this.name,
    required this.metrics,
    this.tintByMetric = true,
    this.color = Colors.transparent,
    this.labelCeilingAsCalculated = false,
    this.hasComputerStopInfo,
    this.recordedComputerMetrics,
  });
}

/// Configuration for what data is available in the chart.
/// This determines which toggles appear in the legend.
class ProfileLegendConfig {
  /// Display name of the active source's computer, used to label its entries
  /// on multi-source dives. Null when unknown; entries then stay unsuffixed.
  final String? activeSourceName;

  /// Sources overlaid on the active one, in drawing order. Empty for a
  /// single-source dive.
  final List<LegendOverlaySource> overlays;

  final bool hasTemperatureData;
  final bool hasPressureData;
  final bool hasHeartRateData;
  final bool hasSacCurve;
  final bool hasCeilingCurve;

  /// The dive owed deco, so the deco zone line can be offered (#5275).
  final bool hasDecoZone;

  /// The active source's band is the computer's stops while its ceiling line
  /// is calculated, so the ceiling is named "Ceiling (calc)" (issue #2552).
  final bool labelCeilingAsCalculated;

  /// Whether the active source says which stops its computer asked for; null
  /// when unknown.
  final bool? hasComputerStopInfo;

  /// Whether the deco stops can be switched to the computer (#5288).
  bool get canUseComputerDecoStops =>
      (hasComputerStopInfo ?? true) ||
      overlays.any((o) => o.hasComputerStopInfo ?? false);
  final bool hasDecoStopCurve;

  /// The active source's stops are left out of the chart (#5288).
  final bool hidesActiveDecoStops;

  /// The lines the active source's computer recorded; null when unknown.
  final Set<ComputerMetric>? recordedComputerMetrics;

  /// The active source's lines left out of the chart (#5299).
  final Set<ComputerMetric> hiddenActiveComputerMetrics;

  /// Whether [metric] can be switched to the computer (#5299).
  bool canUseComputer(ComputerMetric metric) => canUseComputerMetric(
    metric,
    recorded: recordedComputerMetrics,
    others: [for (final o in overlays) o.recordedComputerMetrics],
  );
  final bool hasAscentRates;
  final bool hasEvents;

  /// Whether the event set mixes the computer's own events with the app's
  /// auto-detected ones. When both are true the legend shows a separate
  /// "Computed events" toggle so the two can be hidden independently
  /// (issue #1523).
  final bool hasComputedEvents;
  final bool hasImportedEvents;

  /// Whether the dive carries annotations (#4109), which get their own
  /// toggle beside Events.
  final bool hasAnnotations;

  /// Whether the dive has a linked plan whose profile can be drawn beside
  /// it (#4215), which gets its own toggle in the Overlays section.
  final bool hasPlannedProfile;
  final bool hasMaxDepthMarker;
  final bool hasPressureMarkers;
  final bool hasGasSwitches;

  /// The dive has late or missed gas switch windows to shade (#2939).
  final bool hasLateGasSwitches;

  /// Helium is breathed or held in the tissues, so the counterdiffusion
  /// overlay has something to show (#4530).
  final bool hasCounterdiffusion;

  /// The dive can be modelled (a tank or an exposure suit), so the buoyancy
  /// line can be offered (#4593).
  final bool hasBuoyancy;

  /// A buoyancy curve the line can draw has arrived, so the legend and the
  /// info sheet can name it. Unlike [hasBuoyancy], false while the model
  /// is loading or if it failed (#4593).
  final bool hasBuoyancyLine;

  /// The samples carry the computer's Avelo buoyancy, gas remaining or RMV,
  /// so that line can be offered (#4664).
  final bool hasAveloBuoyancy;
  final bool hasAveloGasRemaining;
  final bool hasComputerRmv;

  /// The samples carry the trim angle the computer logged, so the trim line
  /// can be offered (#5098).
  final bool hasTrim;
  final bool hasPhotoMarkers;
  final bool hasMultiTankPressure;
  final bool hasGasData;
  final List<DiveTank>? tanks;
  final Map<String, List<TankPressurePoint>>? tankPressures;

  /// Tank IDs whose pressure series is a synthesized linear estimate (#197),
  /// labelled with a "(est.)" suffix in the Tank Pressures section.
  final Set<String> estimatedTankIds;

  /// Owning dive computer's colour for each tank id, on multi-source dives
  /// only. Lets the Cylinders / Tank Pressures rows mark which computer a
  /// tank belongs to when two computers logged tanks with the same gas mix
  /// (identical gas-colour swatches otherwise).
  final Map<String, Color>? tankSourceColors;

  // Advanced decompression/gas data availability
  final bool hasNdlData;
  final bool hasPpO2Data;
  final bool hasPpN2Data;
  final bool hasPpHeData;
  final bool hasModData;
  final bool hasDensityData;
  final bool hasGfData;
  final bool hasSurfaceGfData;
  final bool hasMeanDepthData;
  final bool hasTtsData;

  /// Whether any sample has a gas time remaining value (calculated or from
  /// the computer); a curve of nothing but blanks does not count.
  final bool hasGtrData;
  final bool hasCnsData;
  final bool hasOtuData;

  /// Whether any O2 cell reported anything: a ppO2 (issue #854) or a raw
  /// millivolt output (issue #810). Either alone earns the legend chip.
  final bool hasO2CellData;

  /// Whether the dive carries both units, so the unit is a real choice. A dive
  /// with only one renders that one and offers no switch.
  final bool hasBothO2CellUnits;

  /// The metrics the right axis can show on this dive, with their line
  /// colours, for the chart options' Right axis row (issue #5069). Empty when
  /// there is nothing to choose, and then the row is left out.
  final List<RightAxisChoice> rightAxisChoices;

  /// The metric the right axis shows (null when it shows none, chosen or
  /// because no line besides depth is drawn), for the Right axis row. A
  /// listenable, so an options dialog left open follows the chart.
  final ValueListenable<ProfileRightAxisMetric?>? shownRightAxisMetric;

  const ProfileLegendConfig({
    this.activeSourceName,
    this.overlays = const [],
    this.hasTemperatureData = false,
    this.hasPressureData = false,
    this.hasHeartRateData = false,
    this.hasSacCurve = false,
    this.hasCeilingCurve = false,
    this.hasDecoZone = false,
    this.labelCeilingAsCalculated = false,
    this.hasComputerStopInfo,
    this.hasDecoStopCurve = false,
    this.hidesActiveDecoStops = false,
    this.recordedComputerMetrics,
    this.hiddenActiveComputerMetrics = const {},
    this.hasAscentRates = false,
    this.hasEvents = false,
    this.hasComputedEvents = false,
    this.hasImportedEvents = false,
    this.hasAnnotations = false,
    this.hasPlannedProfile = false,
    this.hasMaxDepthMarker = false,
    this.hasPressureMarkers = false,
    this.hasGasSwitches = false,
    this.hasLateGasSwitches = false,
    this.hasCounterdiffusion = false,
    this.hasBuoyancy = false,
    this.hasBuoyancyLine = false,
    this.hasAveloBuoyancy = false,
    this.hasAveloGasRemaining = false,
    this.hasComputerRmv = false,
    this.hasTrim = false,
    this.hasPhotoMarkers = false,
    this.hasMultiTankPressure = false,
    this.hasGasData = false,
    this.tanks,
    this.tankPressures,
    this.estimatedTankIds = const {},
    this.tankSourceColors,
    this.hasNdlData = false,
    this.hasPpO2Data = false,
    this.hasPpN2Data = false,
    this.hasPpHeData = false,
    this.hasModData = false,
    this.hasDensityData = false,
    this.hasGfData = false,
    this.hasSurfaceGfData = false,
    this.hasMeanDepthData = false,
    this.hasTtsData = false,
    this.hasGtrData = false,
    this.hasCnsData = false,
    this.hasOtuData = false,
    this.hasO2CellData = false,
    this.hasBothO2CellUnits = false,
    this.rightAxisChoices = const [],
    this.shownRightAxisMetric,
  });

  bool get hasTankListSection =>
      hasGasSwitches && !hasMultiTankPressure && (tanks?.length ?? 0) > 1;

  /// The "Computed events" legend row is only meaningful when both kinds of
  /// event are present — otherwise the plain "Events" toggle covers everything.
  bool get hasSplitEvents => hasComputedEvents && hasImportedEvents;

  /// Whether any secondary toggles should be shown
  bool get hasSecondaryToggles =>
      hasCeilingCurve ||
      hasDecoZone ||
      hasDecoStopCurve ||
      hasHeartRateData ||
      hasSacCurve ||
      hasAscentRates ||
      hasMaxDepthMarker ||
      hasPressureMarkers ||
      hasGasSwitches ||
      hasLateGasSwitches ||
      hasCounterdiffusion ||
      hasBuoyancy ||
      hasAveloBuoyancy ||
      hasAveloGasRemaining ||
      hasComputerRmv ||
      hasTrim ||
      hasPhotoMarkers ||
      hasTankListSection ||
      hasGasData ||
      hasMultiTankPressure ||
      hasNdlData ||
      hasPpO2Data ||
      hasPpN2Data ||
      hasPpHeData ||
      hasModData ||
      hasDensityData ||
      hasGfData ||
      hasSurfaceGfData ||
      hasMeanDepthData ||
      hasTtsData ||
      hasGtrData ||
      hasCnsData ||
      hasOtuData ||
      hasO2CellData;
}
