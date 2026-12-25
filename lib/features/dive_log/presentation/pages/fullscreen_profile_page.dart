import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/platform/immersive_system_ui.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/data/services/profile_markers_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart';
import 'package:submersion/features/dive_log/domain/services/source_name_resolver.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_gate.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_providers.dart';
import 'package:submersion/features/dive_log/presentation/info/dive_profile_info.dart';
import 'package:submersion/features/dive_log/presentation/providers/active_source_provider.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_event.dart';
import 'package:submersion/features/dive_log/presentation/providers/annotation_focus_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/annotation_placement_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_annotations_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/species_profile_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/annotation_placement_banner.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_annotation_actions.dart';
import 'package:submersion/features/dive_log/presentation/providers/chart_tank_pressures_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_health_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_switch_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_legend_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_playback_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_range_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_review_provider.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/dive_log/presentation/providers/safety_review_providers.dart';
import 'package:submersion/features/dive_log/presentation/utils/profile_extent_sync.dart';
import 'package:submersion/features/dive_log/presentation/utils/sac_curve_volume.dart';
import 'package:submersion/features/dive_log/presentation/widgets/cell_divergence_highlight.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart.dart';
import 'package:submersion/features/dive_log/presentation/widgets/planned_profile_overlay.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_cursor_tooltip.dart'
    show TooltipCard, computeTooltipCardSize;
import 'package:submersion/features/dive_log/presentation/widgets/photo_marker_layout.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_transport_bar.dart';
import 'package:submersion/features/dive_log/presentation/widgets/range_stats_panel.dart';
import 'package:submersion/features/dive_log/presentation/widgets/safety_finding_highlight.dart';
import 'package:submersion/features/dive_log/presentation/widgets/source_bar.dart';
import 'package:submersion/features/equipment/presentation/providers/dive_sensor_summary_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/unfilled_dive_chip.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/viewer_fullscreen_mode_provider.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import 'package:submersion/features/dive_log/presentation/widgets/chart_buoyancy_inputs.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/annotation_edits.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_annotations_sitting.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_gas_switch_sitting.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// Fullscreen dive review: full-height profile chart with a dive-computer
/// instrument bar, playback, and scrubbing (issues #443, #169).
class FullscreenProfilePage extends ConsumerStatefulWidget {
  final String diveId;

  /// Takes the diver to an annotation's passage, after this page has popped.
  /// Null where no Notes card sits underneath (the dashboard's recent dive),
  /// which leaves Open in Notes out of the marker popup.
  final ValueChanged<String>? onOpenInNotes;

  /// The open Profile card's sitting (issue #4527): annotations placed,
  /// moved and removed here are held in it, and the sitting's annotations
  /// and gas switches are drawn. Without one (a locked dive, a closed
  /// Profile card, the dashboard) the page shows no control that writes.
  final EditSession<Dive>? session;

  /// Takes the close button's place, and turns off Escape's pop: in a
  /// desktop pop-out window (issue #5078) the page is the whole window, so
  /// there is nothing to go back to. Null keeps the close button.
  final Widget? leading;

  /// Whether the playback bar sits under the chart (phones never show it).
  /// A desktop pop-out (issue #5078) is a chart to look at beside the main
  /// window and leaves it out.
  final bool showTransport;

  const FullscreenProfilePage({
    super.key,
    required this.diveId,
    this.onOpenInNotes,
    this.session,
    this.leading,
    this.showTransport = true,
  });

  @override
  ConsumerState<FullscreenProfilePage> createState() =>
      _FullscreenProfilePageState();
}

class _FullscreenProfilePageState extends ConsumerState<FullscreenProfilePage> {
  /// The sitting's changes are drawn as they are made.
  void _onSession() {
    if (mounted) setState(() {});
  }

  /// Width the chart header leaves for the legend and its zoom controls
  /// (plus the page's side padding) before the title starts to ellipsize.
  /// The controls, with the series filter's badge, need about 166 of it.
  static const double _legendReservedWidth = 176;

  late final AppLifecycleListener _lifecycleListener;

  // Captured in initState rather than looked up via `ref` in dispose:
  // Riverpod asserts on `ref.read`/`ref.watch` once the widget is
  // unmounting. The notifier references are plain Dart objects and safe to
  // hold onto; playback's current `isActive` is tracked via [addListener]
  // (StateNotifier's public API) rather than its `@protected` `state`
  // getter.
  late final PlaybackNotifier _playbackNotifier;
  late final StateController<int?> _reviewController;
  late final void Function() _removePlaybackListener;
  late final ViewerWindowFullscreen _windowFullscreen;

  /// Whether playback mode was already active for this dive before the
  /// fullscreen page opened. If the page itself activates playback (see
  /// [ProfileTransportControls]), it must deactivate it again on dispose so
  /// the inline dive-detail page doesn't inherit playback mode it never
  /// asked for (and the 25ms ticker doesn't keep running in the background).
  late final bool _wasPlaybackActiveOnEntry;
  bool _isPlaybackActiveNow = false;
  List<TooltipRow>? _fixedTooltipRows;

  @override
  void initState() {
    super.initState();
    widget.session?.addListener(_onSession);
    _playbackNotifier = ref.read(playbackProvider(widget.diveId).notifier);
    _reviewController = ref.read(profileReviewProvider(widget.diveId).notifier);
    _wasPlaybackActiveOnEntry = ref
        .read(playbackProvider(widget.diveId))
        .isActive;
    _removePlaybackListener = _playbackNotifier.addListener((state) {
      _isPlaybackActiveNow = state.isActive;
    });
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    // Fullscreen means fullscreen: hide the status and navigation bars so
    // the chart owns the display (#811). Mirrors photo_viewer_page. The
    // call is a no-op on desktop platforms, where the window itself goes
    // fullscreen instead when the setting asks for it (#3178).
    enterImmersiveSystemUi(this);
    _windowFullscreen = ref.read(viewerWindowFullscreenProvider);
    _windowFullscreen.enter(this);
    _lifecycleListener = AppLifecycleListener(
      onInactive: () => _playbackNotifier.pause(),
    );
  }

  @override
  void dispose() {
    // First, so a failing step below cannot leave the bars held hidden.
    leaveImmersiveSystemUi(this);
    final session = widget.session;
    if (session != null && !session.isDisposed) {
      session.removeListener(_onSession);
    }
    _removePlaybackListener();
    _lifecycleListener.dispose();
    // Hand orientation back to the platform. Nothing locks the app at
    // launch, and the folded iPhone Duo's portrait lock lives in UIKit, so
    // it still applies, and lifts again if the phone unfolds later.
    SystemChrome.setPreferredOrientations(const []);
    _windowFullscreen.exit(this);
    // Riverpod forbids mutating provider state synchronously from a widget
    // lifecycle callback (dispose included), so the cleanup itself is
    // deferred to a microtask, which runs just after the current unmount
    // finishes. Guard with `mounted` in case the whole ProviderScope (and
    // thus these notifiers) is torn down in the same pass, e.g. in tests
    // that never navigate away before disposing the tree.
    final wasActiveOnEntry = _wasPlaybackActiveOnEntry;
    final isActiveNow = _isPlaybackActiveNow;
    final playbackNotifier = _playbackNotifier;
    final reviewController = _reviewController;
    Future.microtask(() {
      if (playbackNotifier.mounted) {
        playbackNotifier.pause();
        if (!wasActiveOnEntry && isActiveNow) {
          playbackNotifier.togglePlaybackMode();
        }
      }
      if (reviewController.mounted) {
        reviewController.state = null;
      }
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Phone layouts give the chart the entire screen: no transport strip
    // below it (#811). shortestSide rather than width so a phone held in
    // landscape -- where vertical room is scarcest -- still counts as one.
    final isPhone = MediaQuery.sizeOf(context).shortestSide < 600;
    // Render from AsyncValue.value so background reloads never flash the UI.
    final diveAsync = ref.watch(diveProvider(widget.diveId));
    final dive = diveAsync.value;
    // The fullscreen chart follows the same active source as the detail
    // page (shared family providers keyed by dive id).
    final activeSourceId = ref.watch(activeDiveSourceProvider(widget.diveId));
    final analysis = ref
        .watch(
          sourceProfileAnalysisProvider((
            diveId: widget.diveId,
            sourceId: activeSourceId,
          )),
        )
        .value;
    final sourceProfiles =
        ref.watch(sourceProfilesProvider(widget.diveId)).value ??
        const <String, SourceProfile>{};
    final dataSources =
        ref.watch(diveDataSourcesProvider(widget.diveId)).value ?? const [];
    final overlayIds = ref.watch(overlaySourcesProvider(widget.diveId));
    final session = widget.session;
    // A sitting that has ended (the dive changed elsewhere) edits nothing.
    final sitting = session == null || session.isDisposed ? null : session;
    // Annotations are edited only in a sitting, and only once it holds them:
    // until then a pin, a move or a removal would go nowhere.
    final annotationsReadOnly =
        sitting == null || sittingAnnotations(sitting) == null;
    final gasSwitches =
        (sitting == null ? null : sittingGasSwitchesWithTanks(sitting)) ??
        ref.watch(gasSwitchesProvider(widget.diveId)).value;
    final tankPressures = ref
        .watch(activeSourceTankPressuresProvider(widget.diveId))
        .value;
    // Chart-only: real pressures augmented with linear estimates (#197).
    final chartTankPressures = watchChartTankSeries(ref, widget.diveId);
    final reviewTimestamp = ref.watch(profileReviewProvider(widget.diveId));
    final playbackIsPlaying = ref.watch(
      playbackProvider(widget.diveId).select((s) => s.isPlaying),
    );
    // Shared with the detail page (keyed by dive id), so a range picked on
    // either screen is the one the other shows (#1577).
    final rangeState = ref.watch(rangeSelectionProvider(widget.diveId));
    final selectedFinding = ref.watch(
      selectedSafetyFindingProvider(widget.diveId),
    );
    // Narrow selects (not a full settings watch): this page deliberately
    // avoids rebuilding on unrelated settings writes.
    final safetyReviewEnabled = ref.watch(
      settingsProvider.select((s) => s.safetyReviewEnabled),
    );
    final safetyDisabledRules = ref.watch(
      settingsProvider.select((s) => s.safetyReviewDisabledRules),
    );
    final safetyReview = ref.watch(safetyReviewProvider(widget.diveId)).value;
    final sensorSummary = ref
        .watch(diveSensorSummaryProvider(widget.diveId))
        .value;
    final laneFindings = safetyReviewEnabled
        ? chartSafetyFindings(safetyReview, safetyDisabledRules)
        : const <SafetyFinding>[];
    // Gate the highlight on lane membership: with safety review (or the
    // finding's rule) disabled the lane disappears, so an ungated highlight
    // would be stuck on the chart with no UI to clear it.
    final visibleSelectedFinding =
        selectedFinding != null &&
            laneFindings.any((f) => f.id == selectedFinding.id)
        ? selectedFinding
        : null;
    // A finding dismissed elsewhere (callout, detail page, sync) must not
    // stay highlighted: drop a selection with no matching active row.
    ref.listen(safetyReviewProvider(widget.diveId), (previous, next) {
      final review = next.value;
      if (review == null) return;
      final selected = ref.read(selectedSafetyFindingProvider(widget.diveId));
      if (selected == null) return;
      final stillActive = review.findings.any(
        (f) => f.id == selected.id && !f.isDismissed,
      );
      if (!stillActive) {
        ref.read(selectedSafetyFindingProvider(widget.diveId).notifier).state =
            null;
      }
    });
    final tooltipFollowsCursor = ref.watch(
      profileLegendProvider.select((s) => s.tooltipFollowsCursor),
    );
    // Both markers are on offer wherever the chart picks presets (issue
    // #5504). Whether each is drawn is the chart state's own switch, which
    // the chart reads itself, so one switched off there can be switched
    // back on.
    final showMaxDepthMarker = watchChartOffersMarkers(ref);
    final showPressureThresholdMarkers = showMaxDepthMarker;
    final photoMedia =
        ref.watch(mediaForDiveProvider(widget.diveId)).value ?? const [];

    if (dive == null) {
      final colorScheme = Theme.of(context).colorScheme;
      return Scaffold(
        body: SafeArea(
          child: Stack(
            children: [
              Center(
                child: diveAsync.hasError
                    ? Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.error_outline,
                              size: 48,
                              color: colorScheme.error,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              '${diveAsync.error}',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      )
                    : const CircularProgressIndicator(),
              ),
              Positioned(
                top: 8,
                left: 8,
                child:
                    widget.leading ??
                    IconButton(
                      icon: const Icon(Icons.close),
                      style: IconButton.styleFrom(
                        backgroundColor: colorScheme.surface.withValues(
                          alpha: 0.8,
                        ),
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
              ),
            ],
          ),
        ),
      );
    }

    final notifier = ref.read(playbackProvider(widget.diveId).notifier);
    // Annotations (#4109): the same actions as the detail page's chart host.
    final openInNotes = widget.onOpenInNotes;
    final annotationActions = DiveDetailAnnotationActions(
      ref: ref,
      context: context,
      dive: dive,
      edits: sitting == null ? null : SittingAnnotationEdits(sitting),
      readOnly: annotationsReadOnly,
      onOpenInNotes: openInNotes == null
          ? null
          : (id) {
              Navigator.of(context).pop();
              openInNotes(id);
            },
    );
    final annotationPlacement = ref.watch(
      annotationPlacementProvider(widget.diveId),
    );
    final focusedAnnotation = ref.watch(annotationFocusProvider(widget.diveId));
    // `.value` keeps the previous annotations on screen through a reload.
    final storedAnnotations =
        ref.watch(diveAnnotationsProvider(widget.diveId)).value ??
        const <ProfileEvent>[];
    final chartEvents = mergeChartEvents(
      analysis?.events,
      sitting != null && sittingAnnotations(sitting) != null
          ? sittingAnnotationEvents(sitting)
          : storedAnnotations,
    );

    // Active source and overlays (mirrors the detail page's wiring).
    final labels = SourceNameLabels(
      unknownComputer: context.l10n.diveLog_sources_unknownComputer,
      manualEntry: context.l10n.diveLog_sources_manualEntry,
      importedFile: context.l10n.diveLog_sources_importedFile,
      editedSuffix: context.l10n.diveLog_sources_editedSuffix,
    );
    final primarySource =
        dataSources.where((s) => s.isPrimary).firstOrNull ??
        dataSources.firstOrNull;
    final activeSource = activeSourceId == null
        ? primarySource
        : dataSources.where((s) => s.id == activeSourceId).firstOrNull ??
              primarySource;
    // Attribution (activeComputerId) and the drawn points come from the same
    // provider result so they can never disagree; the direct lookup only
    // serves the dives where the provider yields null (single-source, and the
    // sequential halves of a Combine).
    final resolvedActive = ref.watch(
      activeSourceProfileProvider(widget.diveId),
    );
    final activeProfile =
        resolvedActive ??
        (activeSource == null ? null : sourceProfiles[activeSource.id]);
    // Same rule as the detail page: sources that never overlap in time are
    // consecutive halves of one dive, not alternative recordings of it, so
    // they are drawn as one series rather than one-at-a-time (#1451). Drives
    // the source switcher below; the drawn series comes from the provider,
    // which applies this same rule internally.
    final isMultiSource = usesPerSourceRendering(
      dataSources,
      sourceProfiles.values,
    );
    // A metadata-only active source has an entry with no points; the chart
    // then renders its empty-profile placeholder instead of silently
    // falling back to the primary's profile (mixed attribution).
    //
    // Everything overlaid on the chart is derived from THIS series, never
    // from dive.profile: the merged series spans every source, so markers
    // computed against it can report a depth the drawn curve never reaches
    // and photo pins scaled to it drift off the visible span (#1167).
    // activeSourceProfileProvider is the one rule for this, shared with the
    // detail page and the dive-list panel (#543).
    //
    // Heart rate from Apple Health fills a profile that has none (issue
    // #637), as on the detail page.
    final chartProfile = withHealthHeartRate(
      ref,
      dive,
      resolvedActive?.points ?? dive.profile,
    );
    // The net buoyancy line (issue #4593), modelled on the drawn series.
    final buoyancy = watchChartBuoyancy(ref, widget.diveId, chartProfile);

    final chartActions = annotationActions.onProfile(chartProfile);

    // Keep the range and playback extents on this page's own drawn series
    // rather than rely on the screen that opened it having set them.
    keepProfileExtentsOnDrawnSeries(
      context,
      ref,
      diveId: widget.diveId,
      chartProfile: chartProfile,
    );

    final photoMarkers = chartProfile.isEmpty
        ? const <PhotoChartMarker>[]
        : photoMarkersFromMedia(
            photoMedia,
            maxProfileSeconds: chartProfile.last.timestamp,
          );
    final sourceColorById = <String, Color>{
      for (final (index, s) in dataSources.indexed) s.id: sourceColorAt(index),
    };
    // Overlay ids are session state and can briefly outlive their source
    // rows (e.g. right after a split); skip any stale entries instead of
    // crashing on the lookup.
    final sourceById = {for (final s in dataSources) s.id: s};
    // The linked plan, drawn here as on the dive details card (#4215).
    final planned = watchPlannedProfileForChart(context, ref, widget.diveId);
    final overlays = <ChartSourceOverlay>[
      for (final id in overlayIds)
        if (id != activeSource?.id &&
            sourceProfiles[id] != null &&
            sourceById[id] != null)
          ChartSourceOverlay(
            sourceId: id,
            name: resolveSourceName(
              sourceById[id]!,
              labels,
              edited: sourceProfiles[id]!.isEdited,
            ),
            color: sourceColorById[id] ?? sourceColorAt(0),
            computerId: sourceProfiles[id]!.computerId,
            points: sourceProfiles[id]!.points,
            // The last analysis stays while it reloads, as on the detail
            // page, so its stops do not blink.
            analysis: ref.watch(
              sourceProfileAnalysisProvider((
                diveId: widget.diveId,
                sourceId: id,
              )).select((a) => a.value),
            ),
          ),
      ?planned.overlay,
    ];

    return Scaffold(
      body: ProfileLegendSnapshotScope(
        child: SafeArea(
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.space): () {
                final state = ref.read(playbackProvider(widget.diveId));
                if (state.isActive) notifier.togglePlayPause();
              },
              const SingleActivator(LogicalKeyboardKey.arrowLeft):
                  notifier.stepBackward,
              const SingleActivator(LogicalKeyboardKey.arrowRight):
                  notifier.stepForward,
              const SingleActivator(LogicalKeyboardKey.escape): () {
                if (widget.leading == null) Navigator.of(context).pop();
              },
            },
            child: Focus(
              autofocus: true,
              child: Column(
                children: [
                  Expanded(
                    child: Stack(
                      children: [
                        Padding(
                          // With no transport bar beneath, the time axis
                          // keeps the same margin from the edge as the top.
                          padding: isPhone
                              ? const EdgeInsets.all(4)
                              : EdgeInsets.fromLTRB(
                                  12,
                                  8,
                                  12,
                                  widget.showTransport ? 0 : 8,
                                ),
                          child: ChartPresetGate(
                            dive: dive,
                            child: DiveProfileChart(
                              profile: chartProfile,
                              overlays: overlays.isEmpty ? null : overlays,
                              hasPlannedProfile: planned.available,
                              activeComputerId: activeProfile?.computerId,
                              diveDuration: dive.effectiveRuntime,
                              maxDepth: dive.maxDepth,
                              // Cursor-following in-chart tooltip by default
                              // (TooltipPresentation.inChart, issue #2228
                              // follow-up): it clamps to the plot rect itself, so
                              // the old clipping concern that used to justify the
                              // external presentation here no longer applies.
                              // Optionally docked in a fixed corner instead (see
                              // "Tooltip follows cursor" in the chart's Display
                              // options), which never sits over the plot near
                              // the cursor -- requested after #2228 shipped.
                              tooltipPresentation: tooltipFollowsCursor
                                  ? TooltipPresentation.inChart
                                  : TooltipPresentation.external,
                              onTooltipData: tooltipFollowsCursor
                                  ? null
                                  : (rows) => setState(
                                      () => _fixedTooltipRows = rows,
                                    ),
                              playbackIsPlaying: playbackIsPlaying,
                              // Capped so the legend and its zoom controls keep
                              // room beside it on the narrowest phones: there the
                              // title ellipsizes rather than the header
                              // overflowing (#1577 added the range toggle here).
                              // The chart sits inside the SafeArea, so a side
                              // inset (the folded iPhone Duo's bar column)
                              // narrows the header too.
                              legendLeading: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: math.max(
                                    0,
                                    MediaQuery.sizeOf(context).width -
                                        MediaQuery.paddingOf(
                                          context,
                                        ).horizontal -
                                        _legendReservedWidth,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    widget.leading ??
                                        IconButton(
                                          icon: const Icon(Icons.close),
                                          tooltip: context
                                              .l10n
                                              .diveLog_fullscreenProfile_close,
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () =>
                                              Navigator.of(context).pop(),
                                        ),
                                    Flexible(
                                      child: Padding(
                                        padding: const EdgeInsets.only(
                                          right: 4,
                                        ),
                                        // A planned or draft entry has no
                                        // number yet.
                                        child: Text(
                                          unfilledDiveTitle(
                                                context,
                                                isPlanned: dive.isPlanned,
                                                isDraft: dive.isDraft,
                                              ) ??
                                              context.l10n
                                                  .diveLog_fullscreenProfile_title(
                                                    dive.diveNumber ?? 0,
                                                  ),
                                          style: Theme.of(
                                            context,
                                          ).textTheme.titleSmall,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: _RangeModeToggle(
                                        diveId: widget.diveId,
                                        isEnabled: rangeState.isEnabled,
                                      ),
                                    ),
                                    // No trailing gap: the info icon's slot
                                    // after it spaces the pair, and the group
                                    // must fit a 320 pt phone.
                                    if (!annotationsReadOnly)
                                      AnnotationPinButton(
                                        active: annotationPlacement != null,
                                        onPressed: chartActions.onPinPressed,
                                      ),
                                    HeaderInfoButton(
                                      title: context
                                          .l10n
                                          .diveLog_detail_section_diveProfile,
                                      height: 40,
                                      // Its icon ends the row; the gap to the compact button
                                      // before it stays as between those buttons (issue #5242).
                                      width: HeaderInfoButton.endAlignedWidth(
                                        40,
                                      ),
                                      content: diveProfileInfoFor,
                                    ),
                                  ],
                                ),
                              ),
                              // Analysis curves: identical wiring to the chart on
                              // the dive detail page (DiveProfileChartHost)
                              ceilingCurve: analysis?.ceilingCurve,
                              decoZoneCurve: analysis?.decoZoneCurve,
                              decoZoneEntry: analysis?.decoZoneEntry,
                              decoStopCurve: analysis?.decoStopCurve,
                              labelCeilingAsCalculated:
                                  analysis
                                      ?.computerStopsWithCalculatedCeiling ??
                                  false,
                              hasComputerStopInfo:
                                  analysis?.hasComputerStopInfo,
                              decoIsPlanned: analysis?.decoIsPlanned ?? true,
                              recordedComputerMetrics:
                                  analysis?.recordedComputerMetrics,
                              ascentRates: analysis?.ascentRates,
                              events: chartEvents,
                              annotationPlacement: annotationPlacement != null,
                              onAnnotationPlaced: chartActions.place,
                              onAnnotationTap: chartActions.onMarkerTap,
                              onSecondaryTapAt: chartActions.onSecondaryTap,
                              focusedAnnotationId: focusedAnnotation,
                              ndlCurve: analysis?.displayNdlCurve,
                              sacCurve: analysis?.smoothedSacCurve,
                              environment:
                                  analysis?.environment ??
                                  DiveEnvironment.standard,
                              ppO2Curve: analysis?.ppO2Curve,
                              o2SensorCurves: analysis?.o2SensorCurves,
                              o2CellMvCurves: analysis?.o2CellMvCurves,
                              ppO2FromSensorAverage:
                                  analysis?.ppO2FromSensorAverage ?? false,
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
                              gasSwitchEfficiency:
                                  analysis?.gasSwitchEfficiency,
                              counterdiffusion: analysis?.counterdiffusion,
                              gtrCurve: analysis?.gtrCurve,
                              cnsCurve: analysis?.displayCnsCurve,
                              otuCurve: analysis?.otuCurve,
                              // In bar of the reference cylinder (#3109),
                              // converted under the gas model (#5308).
                              tankVolume: sacCurveLitersPerBar(
                                dive,
                                ref.watch(gasModelProvider),
                              ),
                              markers: _calculateMarkers(
                                profile: chartProfile,
                                tanks: dive.tanks,
                                analysis: analysis,
                                tankPressures: tankPressures,
                                showMaxDepth: showMaxDepthMarker,
                                showPressureThresholds:
                                    showPressureThresholdMarkers,
                              ),
                              photoMarkers: photoMarkers.isEmpty
                                  ? null
                                  : photoMarkers,
                              showMaxDepthMarker: showMaxDepthMarker,
                              showPressureThresholdMarkers:
                                  showPressureThresholdMarkers,
                              tanks: dive.tanks,
                              onLoop: dive.isRebreather,
                              tankPressures: chartTankPressures?.pressures,
                              estimatedTankIds:
                                  chartTankPressures?.estimatedTankIds,
                              gasSwitches: gasSwitches,
                              gasSegments:
                                  (dive.tanks.isEmpty || chartProfile.isEmpty)
                                  ? null
                                  : activeGasUsageSegments(
                                      dive,
                                      gasSwitches: gasSwitches,
                                      profile: chartProfile,
                                      computerId: resolvedActive?.computerId,
                                    ),
                              diveDurationSeconds: chartProfile.isEmpty
                                  ? null
                                  : chartProfile.last.timestamp,
                              highlightedTimestamp: reviewTimestamp,
                              // Range handles, drawn by the chart itself so they
                              // land on the plot rect at any zoom (#1579).
                              rangeSelection: rangeState.isEnabled
                                  ? (
                                      startSeconds:
                                          rangeState.startTimestamp ??
                                          rangeState.minTimestamp,
                                      endSeconds:
                                          rangeState.endTimestamp ??
                                          rangeState.maxTimestamp,
                                      minSeconds: rangeState.minTimestamp,
                                      maxSeconds: rangeState.maxTimestamp,
                                    )
                                  : null,
                              onRangeChanged: (start, end) => ref
                                  .read(
                                    rangeSelectionProvider(
                                      widget.diveId,
                                    ).notifier,
                                  )
                                  .setRange(start, end),
                              highlightRange: profileHighlightRangeFor(
                                visibleSelectedFinding,
                                Theme.of(context).colorScheme,
                              ),
                              secondaryRanges: cellDivergenceHighlightRanges(
                                sensorSummary,
                                Theme.of(context).colorScheme,
                              ),
                              safetyFindings: laneFindings.isEmpty
                                  ? null
                                  : laneFindings,
                              selectedSafetyFindingId:
                                  visibleSelectedFinding?.id,
                              // The one rule the detail page uses: a finding
                              // clears a highlighted species (issue #5092).
                              onSafetyFindingTap: (finding) =>
                                  toggleSafetyFinding(
                                    ref,
                                    widget.diveId,
                                    finding,
                                  ),
                              // No onSafetyFindingDismiss: findings are
                              // dismissed in the open Safety review card
                              // (issue #4527).
                              // Time, not sample index: the surface lead-in
                              // before the first sample reports 0, so playback
                              // and the tooltip agree on 00:00.
                              onTimeSelected: (timestamp) {
                                if (timestamp == null) return;
                                ref
                                        .read(
                                          profileReviewProvider(
                                            widget.diveId,
                                          ).notifier,
                                        )
                                        .state =
                                    timestamp;
                                // Keep playback in sync so play resumes from here.
                                final playback = ref.read(
                                  playbackProvider(widget.diveId),
                                );
                                if (playback.isActive) {
                                  notifier.seekTo(timestamp);
                                }
                              },
                            ),
                          ),
                        ),
                        if (!tooltipFollowsCursor)
                          _FixedTooltipPanel(rows: _fixedTooltipRows),
                        if (annotationPlacement != null)
                          Positioned(
                            top: 56,
                            left: 16,
                            right: 16,
                            child: AnnotationPlacementBanner(
                              moving: annotationPlacement.isMove,
                              onCancel: ref
                                  .read(
                                    annotationPlacementProvider(
                                      widget.diveId,
                                    ).notifier,
                                  )
                                  .cancel,
                            ),
                          ),
                      ],
                    ),
                  ),
                  // Source switching and overlay comparison, mirroring the
                  // detail page (management actions stay on the detail page).
                  if (isMultiSource)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: SourceBar(
                        // No Set as primary on this page.
                        operationReason: null,
                        sources: [
                          for (final s in dataSources)
                            SourceBarItem(
                              sourceId: s.id,
                              label: resolveSourceName(
                                s,
                                labels,
                                edited: sourceProfiles[s.id]?.isEdited ?? false,
                              ),
                              color: sourceColorById[s.id] ?? sourceColorAt(0),
                              isActive: s.id == activeSource?.id,
                              isPrimary: s.isPrimary,
                              isOverlaid: overlayIds.contains(s.id),
                              hasProfile:
                                  sourceProfiles[s.id]?.points.isNotEmpty ??
                                  false,
                            ),
                        ],
                        onActivate: (id) {
                          ref
                                  .read(
                                    activeDiveSourceProvider(
                                      widget.diveId,
                                    ).notifier,
                                  )
                                  .state =
                              id;
                          final current = ref.read(
                            overlaySourcesProvider(widget.diveId),
                          );
                          if (current.contains(id)) {
                            ref
                                .read(
                                  overlaySourcesProvider(
                                    widget.diveId,
                                  ).notifier,
                                )
                                .state = {...current}
                              ..remove(id);
                          }
                        },
                        onToggleOverlay: (id, overlaid) {
                          final current = ref.read(
                            overlaySourcesProvider(widget.diveId),
                          );
                          ref
                              .read(
                                overlaySourcesProvider(widget.diveId).notifier,
                              )
                              .state = overlaid
                              ? {...current, id}
                              : ({...current}..remove(id));
                        },
                      ),
                    ),
                  // Range statistics for the selected segment, below the chart
                  // so they never cover the trace being measured (#1577).
                  if (rangeState.isEnabled && rangeState.hasSelection)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                      child: _RangeStatsStrip(
                        diveId: widget.diveId,
                        profile: chartProfile,
                        tanks: dive.tanks,
                        isRebreather: dive.isRebreather,
                        environment: dive.environment,
                      ),
                    ),
                  if (!isPhone && widget.showTransport)
                    ProfileTransportBar(
                      diveId: widget.diveId,
                      // The same profile the chart renders: the scrub minimap
                      // and seek range must match what is on screen.
                      profile: chartProfile,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Markers to overlay on the profile chart.
  ///
  /// [profile] must be the series the chart is actually drawing (the active
  /// source's points), not `dive.profile`. The analysis these markers are
  /// positioned from is the active source's, so indexing it into the merged
  /// series would place the max-depth flag at another computer's reading
  /// (#1167).
  List<ProfileMarker> _calculateMarkers({
    required List<DiveProfilePoint> profile,
    required List<DiveTank> tanks,
    required ProfileAnalysis? analysis,
    required Map<String, List<TankPressurePoint>>? tankPressures,
    required bool showMaxDepth,
    required bool showPressureThresholds,
  }) {
    final markers = <ProfileMarker>[];
    if (profile.isEmpty) return markers;

    if (showMaxDepth && analysis != null) {
      final maxDepthMarker = ProfileMarkersService.getMaxDepthMarker(
        profile: profile,
        maxDepthTimestamp: analysis.maxDepthTimestamp,
        maxDepth: analysis.maxDepth,
      );
      if (maxDepthMarker != null) markers.add(maxDepthMarker);
    }

    if (showPressureThresholds && tanks.isNotEmpty) {
      markers.addAll(
        ProfileMarkersService.getPressureThresholdMarkers(
          profile: profile,
          tanks: tanks,
          tankPressures: tankPressures,
        ),
      );
    }

    return markers;
  }
}

/// The range-statistics on/off switch in the chart header, styled like the
/// detail page's so the two read as the same control.
class _RangeModeToggle extends ConsumerWidget {
  final String diveId;
  final bool isEnabled;

  const _RangeModeToggle({required this.diveId, required this.isEnabled});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    return IconButton(
      icon: const Icon(Icons.straighten),
      tooltip: context.l10n.diveLog_detail_button_rangeAnalysis,
      visualDensity: VisualDensity.compact,
      isSelected: isEnabled,
      style: IconButton.styleFrom(
        backgroundColor: isEnabled ? colorScheme.secondaryContainer : null,
        foregroundColor: isEnabled ? colorScheme.onSecondaryContainer : null,
      ),
      onPressed: () {
        final notifier = ref.read(rangeSelectionProvider(diveId).notifier);
        isEnabled ? notifier.disableRangeMode() : notifier.enableRangeMode();
      },
    );
  }
}

/// [RangeStatsPanel] laid out as a full-width strip.
///
/// Its own widget so the settings watch the unit formatter needs rebuilds
/// only the strip: the page itself narrows every settings read to a select.
class _RangeStatsStrip extends ConsumerWidget {
  final String diveId;
  final List<DiveProfilePoint> profile;
  final List<DiveTank> tanks;
  final bool isRebreather;
  final DiveEnvironment environment;

  const _RangeStatsStrip({
    required this.diveId,
    required this.profile,
    required this.tanks,
    required this.isRebreather,
    required this.environment,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RangeStatsPanel(
      diveId: diveId,
      profile: profile,
      units: ref.watch(unitFormatterProvider),
      tanks: tanks,
      isRebreather: isRebreather,
      environment: environment,
      maxColumns: 8,
    );
  }
}

/// The cursor readout for [TooltipPresentation.external]: docked in the
/// chart's top-left corner instead of following the cursor, so it never
/// covers the plot area the user is currently scrubbing through (requested
/// after #2228 shipped -- the cursor-following tooltip made it hard to see
/// what lies just ahead of or behind the touched sample, and on narrow
/// screens it could sit on top of the touch point itself).
class _FixedTooltipPanel extends StatefulWidget {
  final List<TooltipRow>? rows;

  const _FixedTooltipPanel({required this.rows});

  @override
  State<_FixedTooltipPanel> createState() => _FixedTooltipPanelState();
}

class _FixedTooltipPanelState extends State<_FixedTooltipPanel> {
  Offset _offset = const Offset(8, 8);

  // The chart reports null the instant the pointer leaves its own
  // hit-testable area -- which includes the moment it moves onto this very
  // panel, since the panel sits on top of the chart to be draggable. Without
  // this cache, that transition cleared widget.rows and unmounted the panel
  // (and its in-progress drag) the instant the user tried to reach for it
  // (issue #2228 follow-up). Kept until the next real reading, not cleared
  // back to null, so the panel reads as a static readout of the
  // last-touched sample rather than flickering in and out.
  List<TooltipRow>? _lastRows;

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows ?? _lastRows;
    if (rows == null || rows.isEmpty) return const SizedBox.shrink();
    if (widget.rows != null) _lastRows = widget.rows;

    return LayoutBuilder(
      builder: (context, constraints) {
        // Same size cap as ProfileCursorTooltip (see [computeTooltipCardSize]):
        // switching "Tooltip follows cursor" off must not also lift the limit
        // on how much of the chart the tooltip can occlude.
        final shortSide = math.min(constraints.maxWidth, constraints.maxHeight);
        final boxSize = computeTooltipCardSize(
          rowCount: rows.length,
          maxWidth: constraints.maxWidth,
          shortSideForCap: shortSide,
          hardMaxHeight: constraints.maxHeight,
        );
        final maxLeft = math.max(0.0, constraints.maxWidth - boxSize.width);
        final maxTop = math.max(0.0, constraints.maxHeight - boxSize.height);
        final left = _offset.dx.clamp(0.0, maxLeft);
        final top = _offset.dy.clamp(0.0, maxTop);

        // Positioned needs a Stack as its direct parent, not the
        // LayoutBuilder this widget is only using to read the available
        // area -- this inner Stack is that parent (this widget itself is a
        // plain, unpositioned child of the fullscreen page's outer Stack).
        return Stack(
          children: [
            // A Stack with only Positioned children collapses to zero size
            // (RenderStack sizes itself to constraints.smallest when it has
            // no non-positioned child, regardless of what its Positioned
            // children paint). That left the panel visible -- painting
            // ignores a zero-size ancestor -- but not draggable: the outer
            // Stack's hit-testing only descends into a child's subtree
            // within that child's own reported bounds, which was nowhere
            // near where the panel actually rendered. This invisible filler
            // gives the Stack a real size to hit-test against.
            const SizedBox.expand(),
            Positioned(
              left: left,
              top: top,
              child: GestureDetector(
                onPanUpdate: (details) =>
                    setState(() => _offset += details.delta),
                child: TooltipCard(
                  rows: rows,
                  maxWidth: constraints.maxWidth,
                  shortSideForCap: shortSide,
                  hardMaxHeight: constraints.maxHeight,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
