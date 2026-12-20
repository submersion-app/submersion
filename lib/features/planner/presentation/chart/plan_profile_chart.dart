import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/presentation/chart/plan_annotation_layer.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_annotation_gestures.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_backdrop_painter.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_empty_state.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_edit_controller.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_geometry.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_keyboard.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_overlay_painter.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_palette.dart';
import 'package:submersion/features/planner/presentation/chart/plan_rmv_band_painter.dart';
import 'package:submersion/features/planner/presentation/chart/plan_scrub_readout.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_series_painter.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_top_readouts.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_waypoint_actions.dart';
import 'package:submersion/features/planner/presentation/chart/plan_deco_zone_provider.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_hover_bands.dart';
import 'package:submersion/features/planner/presentation/chart/plan_issue_marker_layer.dart';
import 'package:submersion/features/planner/presentation/chart/plan_plot_clipper.dart';
import 'package:submersion/features/planner/presentation/chart/plan_stop_tags.dart';
import 'package:submersion/features/planner/presentation/chart/plan_worst_case_marker_layer.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_hover.dart';
import 'package:submersion/features/planner/presentation/providers/plan_issue_marker_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_results_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_worst_case_provider.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_returns_in_profile.dart';

/// The Precision Instrument plan chart: three painter layers split by repaint
/// frequency (backdrop / series / overlay), a scrub readout, waypoint handles,
/// and full on-chart editing (drag, double-click add, gas menu, keyboard).
class PlanProfileChart extends ConsumerStatefulWidget {
  const PlanProfileChart({super.key, this.showStopTags = true});

  /// False on a phone, where the readouts list the stops instead (#4981).
  final bool showStopTags;

  @override
  ConsumerState<PlanProfileChart> createState() => _PlanProfileChartState();
}

class _PlanProfileChartState extends ConsumerState<PlanProfileChart>
    with PlanChartWaypointActions, PlanChartAnnotationGestures {
  final _focusNode = FocusNode();
  int? _dragVertex;

  /// The segment under the drag, so a plan edited mid-drag (a segment
  /// removed before it, or the plan replaced) never redirects the drag to
  /// whichever waypoint now sits at the old index.
  String? _dragSegmentId;

  /// Axis extents captured when a waypoint drag starts and held until it
  /// ends. Mapping the pointer through axes that rescale as the plan grows
  /// turned each small move into a large jump in dive time (issue #3113),
  /// so both display and input use these until release, then refit.
  ({double time, double depth})? _frozenAxes;
  int? _hoverVertex;
  Offset? _downPosition;
  bool _moved = false;
  Duration? _lastTapAt;
  Offset? _lastTapPosition;

  /// Touch has no right button, so holding a finger still on a waypoint
  /// opens its menu instead (issue #3564).
  Timer? _longPressTimer;

  /// Set when a press already did its job (a right-click, or a long-press
  /// that opened the menu), so its pointer-up is not also read as a tap.
  bool _pressHandled = false;

  /// The warning marker under the mouse, and the one a press began on
  /// (#3738). A press on a marker is never a scrub, a selection or half of
  /// a double-tap. On a marker that sits on a waypoint, the press picks the
  /// marker only if it ends where it began: a drag moves the waypoint and a
  /// long-press opens its menu.
  int? _hoverMarker;
  int? _markerPress;

  /// The worst-case bailout pill under the mouse, a press begun on it, and
  /// the plan whose card a tap pinned open (#4211). A press on the pill is
  /// handled as one on a warning marker is.
  bool _hoverWorstCase = false;
  bool _worstCasePress = false;
  String? _worstCasePinnedFor;

  @override
  void dispose() {
    _longPressTimer?.cancel();
    _focusNode.dispose();
    super.dispose();
  }

  void _cancelLongPress() {
    _longPressTimer?.cancel();
    _longPressTimer = null;
  }

  void _scrubTo(PlanChartGeometry geometry, Offset local) {
    ref.read(scrubTimeProvider.notifier).state = geometry.timeAtDx(local.dx);
  }

  void _clearScrub() => ref.read(scrubTimeProvider.notifier).state = null;

  /// Picks out [placed]'s warnings on the chart and in the warnings list,
  /// scrolling the list to them, or clears them when they are already
  /// picked.
  void _toggleMarker(PlacedIssueMarker placed) {
    if (_worstCasePinnedFor != null) {
      setState(() => _worstCasePinnedFor = null);
    }
    final highlighted = ref.read(highlightedPlanIssuesProvider.notifier);
    final keys = placed.marker.keys;
    if (setEquals(highlighted.state, keys)) {
      highlighted.state = const {};
      return;
    }
    highlighted.state = keys;
    ref.read(planIssueRevealRequestProvider.notifier).state++;
  }

  /// Pins the worst-case card open for the plan on screen, or lets it go,
  /// letting go of picked warnings too so only one card shows.
  void _toggleWorstCase() {
    final planId = ref.read(divePlanNotifierProvider).id;
    setState(
      () => _worstCasePinnedFor = _worstCasePinnedFor == planId ? null : planId,
    );
    ref.read(highlightedPlanIssuesProvider.notifier).state = const {};
  }

  void _applyDrag(PlanChartGeometry geometry, Offset local) {
    final dragId = _dragSegmentId;
    if (dragId == null) return;
    final ordered = orderedSegments;
    final vertexIndex = ordered.indexWhere((s) => s.id == dragId);
    if (vertexIndex < 0) {
      // The dragged waypoint is gone: end the drag instead of editing
      // another one.
      _dragVertex = null;
      _dragSegmentId = null;
      return;
    }
    _dragVertex = vertexIndex;
    final result = dragVertex(
      ordered: ordered,
      vertexIndex: vertexIndex,
      newDepthMeters: geometry.dragDepthAtDy(local.dy),
      newTimeSeconds: geometry.dragTimeAtDx(local.dx),
      depthUnitScale: geometry.depthUnitScale,
    );
    final notifier = ref.read(divePlanNotifierProvider.notifier);
    for (final (id, segment) in result.updates) {
      // Most pointer moves snap to the waypoint it already has; publishing
      // it anyway would re-run the whole deco schedule for nothing.
      if (segment == ordered[vertexIndex]) continue;
      notifier.updateSegment(id, segment);
    }
    ref.read(selectedSegmentIdProvider.notifier).state =
        ordered[vertexIndex].id;
  }

  KeyEventResult _onKey(KeyEvent event, PlanChartGeometry geometry) {
    if (chartReadOnly) return KeyEventResult.ignored;
    return planChartKeyEdit(
      event,
      ordered: orderedSegments,
      selectedId: ref.read(selectedSegmentIdProvider),
      depthUnitScale: geometry.depthUnitScale,
      updateSegment: ref.read(divePlanNotifierProvider.notifier).updateSegment,
      removeWaypoint: removeWaypoint,
    );
  }

  @override
  Widget build(BuildContext context) {
    final series = ref.watch(planCanvasSeriesProvider);
    final ghost = ref.watch(contingencyGhostSeriesProvider);
    final sourceDive = ref.watch(sourceDiveOverlaySeriesProvider);
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final decoZone = ref.watch(planChartDecoZoneProvider);
    final palette = PlanChartPalette.of(theme, decoZone: decoZone.color);

    if (series.isEmpty) {
      // The Listener goes with the chart, so a drag in progress never sees
      // its pointer-up; drop it rather than freeze the next plan's axes.
      _cancelLongPress();
      _dragVertex = null;
      _dragSegmentId = null;
      _hoverVertex = null;
      _hoverMarker = null;
      _markerPress = null;
      notePress = null;
      _hoverWorstCase = false;
      _worstCasePress = false;
      _worstCasePinnedFor = null;
      _frozenAxes = null;
      return PlanChartEmptyState(theme: theme);
    }

    // Axes stretch to cover every drawn series: plan, ghost and the source
    // dive's actual profile.
    var (:maxTime, :maxDepth) = planChartExtent([series, ghost, sourceDive]);
    final labelStyle =
        theme.textTheme.labelSmall ?? const TextStyle(fontSize: 10);
    final tagStyle = (theme.textTheme.labelSmall ?? const TextStyle()).copyWith(
      fontSize: 9,
      fontWeight: FontWeight.w600,
    );
    final direction = Directionality.of(context);

    final stopTags = widget.showStopTags
        ? ref.watch(planChartStopTagsProvider)
        : const <PlanStopTag>[];
    final meanDepthLabel = context.l10n.plannerCanvas_chart_meanDepth(
      units.formatDepth(
        PlanChartGeometry.meanDepthMeters(series.profile),
        decimals: 0,
      ),
    );

    final selectedId = ref.watch(selectedSegmentIdProvider);
    final plan = ref.watch(divePlanNotifierProvider);
    // No vertices on a mission profile, or a locked plan (issue #3565): no
    // handles, no drag, no gas menu. Nor on an overhead plan whose profile
    // holds the planner's returns between its segments (issue #5534).
    final vertices =
        plan.mission == null &&
            !plan.overheadReturnsInProfile &&
            !ref.watch(planLockedProvider)
        ? planVertices(plan.segments)
        : const <PlanVertex>[];

    final issueMarkers = ref.watch(planIssueMarkersProvider);
    final highlightedIssues = ref.watch(highlightedPlanIssuesProvider);
    final worstCase = ref.watch(planChartWorstCaseProvider);
    final worstCaseLabel = context.l10n.plannerCanvas_chart_worstCase;

    final frozen = _frozenAxes;
    if (frozen != null) {
      maxTime = frozen.time;
      maxDepth = frozen.depth;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final geometry = PlanChartGeometry(
          size: constraints.biggest,
          maxTimeSeconds: maxTime,
          maxDepthMeters: maxDepth,
          depthUnitScale: units.convertDepth(1),
        );

        // On the profile the warnings describe: a previewed contingency's
        // when one is shown, as the warnings list then shows its warnings.
        final placedMarkers = placeIssueMarkers(
          markers: issueMarkers,
          geometry: geometry,
          depthAt: (ghost ?? series).depthAt,
          highlighted: highlightedIssues,
        );
        final hoverMarker = _hoverMarker;
        // A waypoint being dragged hides the warnings, which describe the
        // plan as it was.
        final dragging = _dragVertex != null && _moved;
        int? activeMarker =
            !dragging &&
                hoverMarker != null &&
                hoverMarker < placedMarkers.length
            ? hoverMarker
            : null;
        if (activeMarker == null && !dragging && highlightedIssues.isNotEmpty) {
          final picked = placedMarkers.indexWhere((p) => p.highlighted);
          if (picked >= 0) activeMarker = picked;
        }

        // On the line of the dive it belongs to: a previewed deviation's
        // (#5020) on the ghost, the plan's on the plan's line.
        final worstCaseLine = worstCase != null && worstCase.onDeviation
            ? ghost ?? series
            : series;
        final placedWorstCase = worstCase == null
            ? null
            : placeWorstCaseMarker(
                worstCase: worstCase,
                geometry: geometry,
                depthAt: worstCaseLine.depthAt,
                profileEndSeconds: worstCaseLine.profile.last.timeSeconds,
                pillSize: worstCasePillSize(
                  worstCaseLabel,
                  tagStyle,
                  direction,
                ),
              );
        // A marker gone takes its card along; one out of frozen axes, not.
        final notes = placePlanAnnotations(
          annotations: plan.annotations,
          geometry: geometry,
          tagStyle: tagStyle,
          textDirection: direction,
          avoid: [?placedWorstCase?.pill],
        );
        if (placedWorstCase == null && frozen == null) {
          _worstCasePinnedFor = null;
          _hoverWorstCase = false;
        }
        // One card at a time: the warnings' wins.
        final worstCaseActive =
            !dragging &&
            activeMarker == null &&
            (_hoverWorstCase || _worstCasePinnedFor == plan.id);
        bool onWorstCase(Offset position, {required bool mouse}) =>
            pointerOnWorstCase(
              placedWorstCase,
              placedMarkers,
              position,
              pillRadius: mouse ? 4 : 16,
              signRadius: mouse ? 16 : 24,
            );

        final handleOffsets = [
          for (final v in vertices)
            if (v.draggable) geometry.toPixel(v.timeSeconds, v.depth),
        ];
        final draggable = [
          for (final v in vertices)
            if (v.draggable) v,
        ];
        int? selectedHandleIndex;
        if (selectedId != null) {
          final idx = draggable.indexWhere((v) => v.segmentId == selectedId);
          if (idx >= 0) selectedHandleIndex = idx;
        }
        int? draggableHandleFor(int? vertexIndex) {
          // The plan can change under a stale drag or hover index.
          if (vertexIndex == null || vertexIndex >= vertices.length) {
            return null;
          }
          final id = vertices[vertexIndex].segmentId;
          final idx = draggable.indexWhere((v) => v.segmentId == id);
          return idx >= 0 ? idx : null;
        }

        // Raw pointer handling (not GestureDetector) so tap, double-tap,
        // drag, scrub, and right-click never fight in a gesture arena - the
        // soup of tap + double-tap + pan recognizers swallows single taps.
        void endDrag() {
          _dragVertex = null;
          _dragSegmentId = null;
          if (_frozenAxes != null) setState(() => _frozenAxes = null);
        }

        void onPointerDown(PointerDownEvent event) {
          _focusNode.requestFocus();
          _cancelLongPress();
          _pressHandled = false;
          if (event.buttons & kSecondaryButton != 0 &&
              (!chartReadOnly || notesEditable)) {
            // Off a waypoint the click opens a note there, and the pointer-up
            // still arrives; it must not also count as a tap.
            _pressHandled = true;
            final hit = chartReadOnly
                ? null
                : hitTestVertex(
                    vertices: vertices,
                    geometry: geometry,
                    position: event.localPosition,
                  );
            if (hit != null) {
              showWaypointMenuFor(
                context,
                vertices[hit].segmentId,
                event.position,
              );
            } else {
              openNoteAt(geometry, notes, event.localPosition);
            }
            return;
          }
          _downPosition = event.localPosition;
          _moved = false;
          _dragVertex = hitTestVertex(
            vertices: vertices,
            geometry: geometry,
            position: event.localPosition,
            // A fingertip needs the 48 px minimum touch target.
            radius: event.kind == PointerDeviceKind.mouse ? 16 : 24,
          );
          final hit = _dragVertex;
          _dragSegmentId = hit == null ? null : vertices[hit].segmentId;
          final mouse = event.kind == PointerDeviceKind.mouse;
          // A waypoint under the press keeps it: its handle sits on the line,
          // the pill well clear of it.
          _worstCasePress =
              hit == null && onWorstCase(event.localPosition, mouse: mouse);
          _markerPress = _worstCasePress
              ? null
              : hitTestIssueMarker(
                  placedMarkers,
                  event.localPosition,
                  radius: mouse ? 16 : 24,
                );
          // A note is hit before a waypoint, as the warning markers are: a
          // tap opens it, a drag still moves the waypoint under it.
          notePress = _markerPress == null && !_worstCasePress
              ? hitTestPlanAnnotation(
                  notes,
                  event.localPosition,
                  radius: mouse ? 4 : 16,
                )
              : null;
          if (hit == null) {
            if (_markerPress != null || _worstCasePress || notePress != null) {
              _clearScrub();
            } else {
              _scrubTo(geometry, event.localPosition);
            }
            // Touch has no right-click: holding still on an empty spot adds
            // a note there. A hold on a warning marker or the worst-case
            // pill stays a tap on it.
            if (!mouse &&
                notesEditable &&
                notePress == null &&
                _markerPress == null &&
                !_worstCasePress) {
              final local = event.localPosition;
              _longPressTimer = Timer(kLongPressTimeout, () {
                _longPressTimer = null;
                if (!mounted || _moved) return;
                _pressHandled = true;
                _clearScrub();
                Feedback.forLongPress(context);
                openNoteAt(geometry, notes, local);
              });
            }
          } else {
            _frozenAxes = (time: maxTime, depth: maxDepth);
            // A mouse has right-click, and holding its button still on a
            // handle is just a drag that has not moved yet.
            if (event.kind != PointerDeviceKind.mouse && !chartReadOnly) {
              final segmentId = vertices[hit].segmentId;
              final globalPosition = event.position;
              _longPressTimer = Timer(kLongPressTimeout, () {
                _longPressTimer = null;
                if (!mounted || _dragSegmentId != segmentId) return;
                _pressHandled = true;
                _markerPress = null;
                _worstCasePress = false;
                endDrag();
                _clearScrub();
                Feedback.forLongPress(context);
                showWaypointMenuFor(context, segmentId, globalPosition);
              });
            }
          }
        }

        void onPointerMove(PointerMoveEvent event) {
          final down = _downPosition;
          if (down != null &&
              !_moved &&
              (event.localPosition - down).distance > 6) {
            _markerPress = null;
            _worstCasePress = false;
            notePress = null;
            _cancelLongPress();
            // The warnings go before the waypoint moves. A touch shows them
            // only once it lifts, so a drag never flashes them up.
            setState(() {
              _moved = true;
              if (_dragVertex != null) _hoverMarker = null;
            });
          }
          if (_markerPress != null || _worstCasePress || notePress != null) {
            return;
          }
          // A touch still inside the slop may yet become a long-press, so
          // finger jitter must not edit the waypoint. The drag maps the
          // absolute position, so nothing is lost once it starts.
          if (_longPressTimer != null) return;
          if (_dragVertex != null) {
            _applyDrag(geometry, event.localPosition);
          } else {
            _scrubTo(geometry, event.localPosition);
          }
        }

        void onPointerUp(PointerUpEvent event) {
          _cancelLongPress();
          final wasDrag = _dragVertex != null;
          final markerTap = _markerPress;
          final worstCaseTap = _worstCasePress && placedWorstCase != null;
          final noteTap = _pressHandled ? null : notePress;
          _markerPress = null;
          _worstCasePress = false;
          notePress = null;
          endDrag();
          _clearScrub();
          if (worstCaseTap ||
              (noteTap != null && noteTap < notes.length) ||
              (markerTap != null && markerTap < placedMarkers.length)) {
            if (worstCaseTap) {
              _toggleWorstCase();
            } else if (noteTap != null) {
              openNote(notes[noteTap]);
            } else {
              _toggleMarker(placedMarkers[markerTap!]);
            }
            _downPosition = null;
            _lastTapAt = null;
            _lastTapPosition = null;
            return;
          }
          if (!wasDrag && !_moved && !_pressHandled) {
            // A tap anywhere else lets go of a picked marker or card.
            ref.read(highlightedPlanIssuesProvider.notifier).state = const {};
            if (_worstCasePinnedFor != null) {
              setState(() => _worstCasePinnedFor = null);
            }
          }
          if (wasDrag || _moved || chartReadOnly || _pressHandled) {
            _pressHandled = false;
            _downPosition = null;
            return;
          }
          // A stationary tap: select immediately. A second tap within the
          // double-tap window adds a waypoint (selecting first is harmless).
          final time = geometry.timeAtDx(event.localPosition.dx);
          ref.read(selectedSegmentIdProvider.notifier).state = segmentIdAtTime(
            orderedSegments,
            time,
          );
          final now = event.timeStamp;
          final last = _lastTapAt;
          final lastPos = _lastTapPosition;
          if (last != null &&
              lastPos != null &&
              now - last < const Duration(milliseconds: 300) &&
              (event.localPosition - lastPos).distance < 24) {
            doubleTapAt(geometry, event.localPosition);
            _lastTapAt = null;
            _lastTapPosition = null;
          } else {
            _lastTapAt = now;
            _lastTapPosition = event.localPosition;
          }
          _downPosition = null;
        }

        void onPointerHover(PointerHoverEvent event) {
          final hit = hitTestVertex(
            vertices: vertices,
            geometry: geometry,
            position: event.localPosition,
          );
          if (hit != _hoverVertex) setState(() => _hoverVertex = hit);
          // Within reach of a waypoint, or of a stop the deco schedule
          // added, the line locks onto it so its own time and depth can be
          // read; left where the cursor last was, it stopped short of the
          // waypoint (#3775).
          final lockTime = hit != null
              ? vertices[hit].timeSeconds
              : hitTestProfilePoint(
                  profile: series.profile,
                  geometry: geometry,
                  position: event.localPosition,
                )?.timeSeconds;
          // A warning marker on a waypoint or a deco stop shows its
          // warnings while the line stays locked onto that point (#3738).
          final onPill = onWorstCase(event.localPosition, mouse: true);
          final marker = onPill
              ? null
              : hitTestIssueMarker(placedMarkers, event.localPosition);
          if (marker != _hoverMarker || onPill != _hoverWorstCase) {
            setState(() {
              _hoverMarker = marker;
              _hoverWorstCase = onPill;
            });
          }
          if (lockTime != null) {
            ref.read(scrubTimeProvider.notifier).state = lockTime;
          } else if (marker != null || onPill) {
            _clearScrub();
          } else {
            _scrubTo(geometry, event.localPosition);
          }
        }

        return Focus(
          focusNode: _focusNode,
          onKeyEvent: (_, event) => _onKey(event, geometry),
          child: MouseRegion(
            onExit: (_) {
              if (_hoverVertex != null ||
                  _hoverMarker != null ||
                  _hoverWorstCase) {
                setState(() {
                  _hoverVertex = null;
                  _hoverMarker = null;
                  _hoverWorstCase = false;
                });
              }
              _clearScrub();
            },
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: onPointerDown,
              onPointerMove: onPointerMove,
              onPointerUp: onPointerUp,
              onPointerCancel: (_) {
                _cancelLongPress();
                _pressHandled = false;
                _worstCasePress = false;
                notePress = null;
                endDrag();
                _clearScrub();
                _downPosition = null;
                // A cancelled sequence must not pair with the next tap.
                _lastTapAt = null;
                _lastTapPosition = null;
              },
              onPointerHover: onPointerHover,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.backdrop,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          key: const Key('planChartBackdrop'),
                          painter: PlanChartBackdropPainter(
                            geometry: geometry,
                            palette: palette,
                            ceiling: ghost?.ceiling ?? series.ceiling,
                            depthUnitScale: units.convertDepth(1),
                            depthAxisLabel: units.depthSymbol,
                            timeAxisLabel:
                                context.l10n.divePlanner_label_timeAxis,
                            labelStyle: labelStyle,
                            textDirection: direction,
                          ),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: RepaintBoundary(
                        // While the axes are frozen the plan can outgrow
                        // them; keep it inside the plot until they refit.
                        child: ClipRect(
                          clipper: PlanPlotClipper(geometry.plotRect),
                          clipBehavior: frozen == null
                              ? Clip.none
                              : Clip.hardEdge,
                          child: CustomPaint(
                            key: const Key('planChartSeries'),
                            painter: PlanChartSeriesPainter(
                              geometry: geometry,
                              palette: palette,
                              series: series,
                              ghost: ghost,
                              sourceDive: sourceDive,
                              stopTags: stopTags,
                              decoZone: decoZone.line,
                              decoZoneEntry: decoZone.entry,
                              meanDepthLabel: meanDepthLabel,
                              labelStyle: labelStyle,
                              tagStyle: tagStyle,
                              textDirection: direction,
                              l10n: context.l10n,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (series.rmvBands.isNotEmpty)
                      Positioned.fill(
                        // Not colour alone: the phases and rates read out.
                        child: Semantics(
                          label: [
                            for (final band in series.rmvBands)
                              context.l10n.plannerCanvas_scrub_rmv(
                                rmvPhaseName(context.l10n, band.kind),
                                units.formatRmv(band.amv),
                              ),
                          ].join(', '),
                          child: IgnorePointer(
                            child: CustomPaint(
                              key: const Key('planChartRmvBand'),
                              painter: PlanRmvBandPainter(
                                geometry: geometry,
                                palette: palette,
                                bands: series.rmvBands,
                              ),
                            ),
                          ),
                        ),
                      ),
                    Positioned.fill(
                      child: Consumer(
                        builder: (context, ref, _) {
                          final scrubTime = ref.watch(scrubTimeProvider);
                          // The stretches another view points at (#5540)
                          // or a finger pinned.
                          final hoverRanges = planShadedRange(
                            ranges: ref.watch(planHoverRangeProvider),
                            scrub: scrubTime,
                            pinned: ref.watch(planPinnedRangeProvider),
                          );
                          return Stack(
                            children: [
                              ...planChartHoverBands(
                                geometry: geometry,
                                ranges: hoverRanges,
                                fill: planHoverFill(Theme.of(context)),
                              ),
                              // Under the handles sharing its point, and the
                              // warnings, whose card covers it.
                              if (placedWorstCase != null)
                                Positioned.fill(
                                  child: PlanWorstCaseMarkerLayer(
                                    placed: placedWorstCase,
                                    label: worstCaseLabel,
                                    active: worstCaseActive,
                                    palette: palette,
                                    units: units,
                                    labelStyle: tagStyle,
                                    onActivate: _toggleWorstCase,
                                  ),
                                ),
                              Positioned.fill(
                                // A handle dragged past the frozen axes
                                // must not paint over the axis labels or
                                // neighbouring panels. The margin keeps a
                                // handle on the plot edge (a surface
                                // waypoint) whole.
                                child: ClipRect(
                                  clipper: PlanPlotClipper(
                                    geometry.plotRect.inflate(8),
                                  ),
                                  clipBehavior: frozen == null
                                      ? Clip.none
                                      : Clip.hardEdge,
                                  child: CustomPaint(
                                    key: const Key('planChartOverlay'),
                                    painter: PlanChartOverlayPainter(
                                      geometry: geometry,
                                      palette: palette,
                                      scrubX: scrubTime == null
                                          ? null
                                          : geometry.xFor(scrubTime),
                                      handles: handleOffsets,
                                      activeHandle: draggableHandleFor(
                                        _dragVertex ?? _hoverVertex,
                                      ),
                                      selectedHandle: selectedHandleIndex,
                                    ),
                                  ),
                                ),
                              ),
                              Positioned.fill(
                                child: PlanAnnotationLayer(
                                  placed: notes,
                                  palette: palette,
                                  units: units,
                                  tagStyle: tagStyle,
                                  onActivate: notesEditable
                                      ? (i) => openNote(notes[i])
                                      : null,
                                ),
                              ),
                              Positioned.fill(
                                child: PlanIssueMarkerLayer(
                                  placed: placedMarkers,
                                  activeIndex: activeMarker,
                                  palette: palette,
                                  units: units,
                                  onActivate: (i) =>
                                      _toggleMarker(placedMarkers[i]),
                                ),
                              ),
                              PlanChartTopReadouts(
                                scrubTime: scrubTime,
                                series: series,
                                units: units,
                                palette: palette,
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
