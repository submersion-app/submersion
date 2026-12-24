import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'package:submersion/core/theme/chart_tooltip_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_gate.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_title.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/dive_log/presentation/utils/chart_drag_crossing.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_event.dart';
import 'package:submersion/features/dive_log/domain/services/estimated_profile.dart';
import 'package:submersion/features/dive_log/presentation/providers/active_source_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/chart_tank_pressures_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_annotations_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_health_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_switch_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/highlight_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_tracking_provider.dart';
import 'package:submersion/features/dive_log/data/services/profile_markers_service.dart';
import 'package:submersion/features/dive_log/presentation/utils/sac_curve_volume.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart.dart';
import 'package:submersion/features/dive_log/presentation/widgets/estimated_profile_chart.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/dive_log/presentation/widgets/chart_buoyancy_inputs.dart';

/// Panel that displays the dive profile chart for the currently highlighted
/// dive, while the active filter lists it. Tooltip floats as an Overlay on
/// top of all content below.
class DiveProfilePanel extends ConsumerWidget {
  const DiveProfilePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlightedId = ref.watch(listedHighlightedDiveIdProvider);

    if (highlightedId == null) {
      return _buildEmptyState(context);
    }

    return _DiveProfilePanelContent(diveId: highlightedId);
  }

  Widget _buildEmptyState(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      height: 100,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: colorScheme.outlineVariant, width: 1),
        ),
      ),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.area_chart,
              size: 32,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
            ),
            const SizedBox(height: 8),
            Text(
              context.l10n.diveLog_profilePanel_selectDive,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DiveProfilePanelContent extends ConsumerStatefulWidget {
  final String diveId;

  const _DiveProfilePanelContent({required this.diveId});

  @override
  ConsumerState<_DiveProfilePanelContent> createState() =>
      _DiveProfilePanelContentState();
}

class _DiveProfilePanelContentState
    extends ConsumerState<_DiveProfilePanelContent> {
  Dive? _lastDive;
  List<TooltipRow>? _tooltipRows;
  Offset _globalCursorPos = Offset.zero;
  OverlayEntry? _overlayEntry;
  final GlobalKey _chartAreaKey = GlobalKey();

  @override
  void didUpdateWidget(_DiveProfilePanelContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.diveId != oldWidget.diveId) {
      _removeOverlay();
      _tooltipRows = null;
    }
  }

  @override
  void dispose() {
    _removeOverlay();
    super.dispose();
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  void _onTooltipData(List<TooltipRow>? rows) {
    _tooltipRows = rows;
    if (rows == null || rows.isEmpty) {
      _removeOverlay();
      return;
    }
    // Schedule overlay update after current frame completes
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_tooltipRows == null || _tooltipRows!.isEmpty) {
        _removeOverlay();
        return;
      }
      if (_overlayEntry == null) {
        _overlayEntry = OverlayEntry(builder: (_) => _buildOverlayTooltip());
        Overlay.of(context).insert(_overlayEntry!);
      } else {
        _overlayEntry!.markNeedsBuild();
      }
    });
  }

  void _onPointerUpdate(Offset globalPos) {
    _globalCursorPos = globalPos;
    _overlayEntry?.markNeedsBuild();
  }

  Widget _buildOverlayTooltip() {
    final rows = _tooltipRows;
    if (rows == null || rows.isEmpty) return const SizedBox.shrink();

    // Get chart area bottom in global coordinates
    final chartBox =
        _chartAreaKey.currentContext?.findRenderObject() as RenderBox?;
    if (chartBox == null || !chartBox.attached) return const SizedBox.shrink();

    final chartBottomLeft = chartBox.localToGlobal(
      Offset(0, chartBox.size.height),
    );

    const rowStyle = TextStyle(
      fontFamily: 'RobotoMono',
      fontSize: 14,
      color: ChartTooltipColors.text,
      fontFeatures: [FontFeature.tabularFigures()],
    );

    // Convert global coords to overlay-local and clamp within chart bounds
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    final overlayOffset =
        overlay?.globalToLocal(_globalCursorPos) ?? _globalCursorPos;
    final overlayChartBottom =
        overlay?.globalToLocal(chartBottomLeft) ?? chartBottomLeft;
    final overlayChartTopLeft =
        overlay?.globalToLocal(chartBox.localToGlobal(Offset.zero)) ??
        Offset.zero;
    final chartRight = overlayChartTopLeft.dx + chartBox.size.width;

    // Estimate tooltip width (~220px) and clamp so it stays in frame
    const tooltipWidth = 220.0;
    const halfTooltip = tooltipWidth / 2;
    final clampedX = overlayOffset.dx.clamp(
      overlayChartTopLeft.dx + halfTooltip,
      chartRight - halfTooltip,
    );

    return Positioned(
      left: clampedX,
      top: overlayChartBottom.dy + 4,
      child: FractionalTranslation(
        translation: const Offset(-0.5, 0),
        child: IgnorePointer(
          child: Material(
            elevation: 8,
            shape: RoundedRectangleBorder(
              side: const BorderSide(color: ChartTooltipColors.outline),
              borderRadius: BorderRadius.circular(Radii.r8),
            ),
            color: ChartTooltipColors.background,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: rows.map((row) {
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '\u25CF ',
                        style: TextStyle(color: row.bulletColor, fontSize: 12),
                      ),
                      Text(row.label.padRight(8), style: rowStyle),
                      Text(row.value, style: rowStyle),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    // diveProvider loads the full dive with profile data
    final fullDive = ref.watch(diveProvider(widget.diveId)).valueOrNull;
    if (fullDive != null) {
      _lastDive = fullDive;
    }
    final dive = _lastDive;

    if (dive == null) {
      return const SizedBox(
        height: 100,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (dive.profile.isEmpty) {
      // A dive logged by hand or imported without samples (#4112): an
      // outline from its depth and times, drawn only, never stored. Not for
      // a dive whose stored series is unreadable: it reads empty too.
      final storedSeries = ref.watch(diveHasProfileSeriesProvider(dive.id));
      final estimate = EstimatedProfile.forDive(
        dive,
        hasStoredSeries: storedSeries.value,
      );
      if (estimate != null) {
        return _framed(context, dive, [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 12, 8),
            child: EstimatedProfileChart(profile: estimate, height: 160),
          ),
        ]);
      }
      // Each dive asks afresh, so until the check answers, a dive that could
      // be drawn says nothing: "No profile data" would blink before every
      // estimated outline.
      final awaitingCheck =
          !storedSeries.hasValue &&
          !storedSeries.hasError &&
          EstimatedProfile.forDive(dive, hasStoredSeries: false) != null;
      if (awaitingCheck) return const SizedBox(height: 100);
      return SizedBox(
        height: 100,
        child: Center(
          child: Text(
            context.l10n.diveLog_profilePanel_noProfileData,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
            ),
          ),
        ),
      );
    }
    return _buildProfileContent(context, dive);
  }

  Widget _buildProfileContent(BuildContext context, Dive dive) {
    // The active source's own series on a multi-source dive, dive.profile
    // (identical to the primary's) otherwise. Never the merged union: on a
    // consolidated dive it interleaves two computers' samples, and this
    // panel drew that as a full-band sawtooth with a doubled point count
    // (#543). The analysis is computed over the same series so its curves
    // stay index-aligned with what is drawn: sourceProfileAnalysisProvider
    // resolves a stale selection to the primary the same way the provider
    // above does.
    final activeSourceProfile = ref.watch(
      activeSourceProfileProvider(widget.diveId),
    );
    // Heart rate from Apple Health fills a profile that has none (issue
    // #637); the length and order are unchanged, so the analysis stays
    // index-aligned.
    final chartProfile = withHealthHeartRate(
      ref,
      dive,
      activeSourceProfile?.points ?? dive.profile,
    );
    // The net buoyancy line (issue #4593), modelled on the drawn series.
    final buoyancy = watchChartBuoyancy(ref, widget.diveId, chartProfile);

    // AsyncValue.value, not the valueOrNull polyfill: it keeps the previous
    // value across a provider reload so the chart does not drop a series for
    // a frame when a background write ticks the dive.
    //
    // That retention cannot cross a source switch: the analysis is keyed by
    // source, so switching moves to a different family instance, which starts
    // with no value. The outgoing source's curves are therefore never paired
    // with the incoming source's series. Retention is scoped to a reload of
    // ONE source's own analysis, where the series is the same one.
    final analysis = ref
        .watch(
          sourceProfileAnalysisProvider((
            diveId: widget.diveId,
            sourceId: ref.watch(activeDiveSourceProvider(widget.diveId)),
          )),
        )
        .value;
    // As the detail and fullscreen charts (#4109): only the annotations the
    // Notes still link.
    final chartEvents = mergeChartEvents(
      analysis?.events,
      ref.watch(diveAnnotationsProvider(widget.diveId)).value ??
          const <ProfileEvent>[],
    );
    final gasSwitches = ref.watch(gasSwitchesProvider(widget.diveId)).value;
    final tankPressures = ref
        .watch(activeSourceTankPressuresProvider(widget.diveId))
        .value;
    // Chart-only: real pressures augmented with linear estimates (#197).
    final chartTankPressures = watchChartTankSeries(ref, widget.diveId);
    final trackingIndex = ref.watch(
      profileTrackingIndexProvider(widget.diveId),
    );

    // Profile markers (same as dive detail page)
    // The chart's own switches, which the chart preset in effect sets
    // (issue #5504); both seed from the diver's defaults.
    final showMaxDepthMarker = ref.watch(
      profileLegendProvider.select((s) => s.showMaxDepthMarker),
    );
    final showPressureThresholdMarkers = ref.watch(
      profileLegendProvider.select((s) => s.showPressureMarkers),
    );
    final markers = <ProfileMarker>[];
    if (chartProfile.isNotEmpty) {
      if (showMaxDepthMarker && analysis != null) {
        final m = ProfileMarkersService.getMaxDepthMarker(
          profile: chartProfile,
          maxDepthTimestamp: analysis.maxDepthTimestamp,
          maxDepth: analysis.maxDepth,
        );
        if (m != null) markers.add(m);
      }
      if (showPressureThresholdMarkers && dive.tanks.isNotEmpty) {
        markers.addAll(
          ProfileMarkersService.getPressureThresholdMarkers(
            profile: chartProfile,
            tanks: dive.tanks,
            tankPressures: tankPressures,
          ),
        );
      }
    }

    return _framed(context, dive, [
      // Chart with cursor tracking
      MouseRegion(
        onExit: (event) {
          // A drag that strays off the chart is still a scrub; the chart
          // clears the cursor through onPointSelected when it ends (#4611).
          if (isDragCrossing(event)) return;
          ref.read(profileTrackingIndexProvider(widget.diveId).notifier).state =
              null;
        },
        child: Listener(
          key: _chartAreaKey,
          onPointerHover: (e) => _onPointerUpdate(e.position),
          onPointerMove: (e) => _onPointerUpdate(e.position),
          child: Padding(
            padding: const EdgeInsets.only(left: 4, right: 4),
            child: ChartPresetGate(
              dive: dive,
              child: DiveProfileChart(
                profile: chartProfile,
                activeComputerId: activeSourceProfile?.computerId,
                diveDuration: dive.effectiveRuntime,
                maxDepth: dive.maxDepth,
                ceilingCurve: analysis?.ceilingCurve,
                decoZoneCurve: analysis?.decoZoneCurve,
                decoZoneEntry: analysis?.decoZoneEntry,
                decoStopCurve: analysis?.decoStopCurve,
                labelCeilingAsCalculated:
                    analysis?.computerStopsWithCalculatedCeiling ?? false,
                hasComputerStopInfo: analysis?.hasComputerStopInfo,
                decoIsPlanned: analysis?.decoIsPlanned ?? true,
                recordedComputerMetrics: analysis?.recordedComputerMetrics,
                ascentRates: analysis?.ascentRates,
                events: chartEvents,
                ndlCurve: analysis?.displayNdlCurve,
                sacCurve: analysis?.smoothedSacCurve,
                environment: analysis?.environment ?? DiveEnvironment.standard,
                ppO2Curve: analysis?.ppO2Curve,
                o2SensorCurves: analysis?.o2SensorCurves,
                o2CellMvCurves: analysis?.o2CellMvCurves,
                ppO2FromSensorAverage: analysis?.ppO2FromSensorAverage ?? false,
                ppN2Curve: analysis?.ppN2Curve,
                ppHeCurve: analysis?.ppHeCurve,
                modCurve: analysis?.modCurve,
                densityCurve: analysis?.densityCurve,
                buoyancyCurve: buoyancy.curve,
                buoyancyAvailable: buoyancy.available,
                gfCurve: analysis?.gfCurve,
                surfaceGfCurve: analysis?.surfaceGfCurve,
                meanDepthCurve: analysis?.meanDepthCurve,
                ttsCurve: analysis?.displayTtsCurve,
                gasSwitchEfficiency: analysis?.gasSwitchEfficiency,
                counterdiffusion: analysis?.counterdiffusion,
                gtrCurve: analysis?.gtrCurve,
                cnsCurve: analysis?.displayCnsCurve,
                otuCurve: analysis?.otuCurve,
                // As the detail and fullscreen charts (#3109, #5308): the
                // curve is in bar of the reference cylinder, and the dive's
                // own litres per bar convert it under the gas model.
                tankVolume: sacCurveLitersPerBar(
                  dive,
                  ref.watch(gasModelProvider),
                ),
                markers: markers,
                showMaxDepthMarker: showMaxDepthMarker,
                showPressureThresholdMarkers: showPressureThresholdMarkers,
                tanks: dive.tanks,
                onLoop: dive.isRebreather,
                tankPressures: chartTankPressures?.pressures,
                estimatedTankIds: chartTankPressures?.estimatedTankIds,
                gasSwitches: gasSwitches,
                gasSegments: (dive.tanks.isEmpty || chartProfile.isEmpty)
                    ? null
                    : activeGasUsageSegments(
                        dive,
                        gasSwitches: gasSwitches,
                        profile: chartProfile,
                        computerId: activeSourceProfile?.computerId,
                      ),
                diveDurationSeconds: chartProfile.isEmpty
                    ? null
                    : chartProfile.last.timestamp,
                tooltipPresentation: TooltipPresentation.external,
                highlightedTimestamp:
                    trackingIndex != null && trackingIndex < chartProfile.length
                    ? chartProfile[trackingIndex].timestamp
                    : null,
                onPointSelected: (index) {
                  ref
                          .read(
                            profileTrackingIndexProvider(
                              widget.diveId,
                            ).notifier,
                          )
                          .state =
                      index;
                },
                onTooltipData: _onTooltipData,
              ),
            ),
          ),
        ),
      ),
      // Tiny spacer
      const SizedBox(height: 4),
    ]);
  }

  /// The strip's frame, recorded or estimated: [_buildHeaderBar] above
  /// [body], with a rule along the bottom.
  Widget _framed(BuildContext context, Dive dive, List<Widget> body) {
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
            width: 1,
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [_buildHeaderBar(context, dive), ...body],
      ),
    );
  }

  /// The dive number, title, date, max depth and runtime above the chart.
  Widget _buildHeaderBar(BuildContext context, Dive dive) {
    final units = ref.watch(unitFormatterProvider);
    final textTheme = Theme.of(context).textTheme;
    final diveNumber = dive.diveNumber;
    final runtime = dive.effectiveRuntime;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: [
          if (diveNumber != null) ...[
            Text(
              '#$diveNumber',
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              // Its name, or its site without one, as its card names it
              // (issue #5470).
              diveTitle(context, dive),
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            units.formatDateTime(dive.dateTime, l10n: context.l10n),
            style: textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            units.formatDepth(dive.maxDepth),
            style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 8),
          Text(
            runtime != null ? '${runtime.inMinutes} min' : '--',
            style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
