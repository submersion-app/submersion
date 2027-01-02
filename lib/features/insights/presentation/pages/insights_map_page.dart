import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/geo_math.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/domain/map/map_view.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame_points.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_legend.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_panel.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/time/map_time_button.dart';
import 'package:submersion/features/insights/presentation/map/time/map_time_strip.dart';
import 'package:submersion/features/insights/presentation/map/open_map_dives.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/features/insights/presentation/widgets/insights_filter_action.dart';
import 'package:submersion/features/insights/presentation/widgets/insights_filter_bar.dart';
import 'package:submersion/features/maps/domain/map_utils.dart';
import 'package:submersion/features/maps/presentation/widgets/map_attribution.dart';
import 'package:submersion/features/maps/presentation/widgets/map_camera_animator.dart';
import 'package:submersion/features/maps/presentation/widgets/map_corner_controls.dart';
import 'package:submersion/features/maps/presentation/widgets/map_interaction_options.dart';
import 'package:submersion/features/maps/presentation/widgets/submersion_map_layers.dart';
import 'package:submersion/features/maps/presentation/widgets/trackpad_zoom_map.dart';
import 'package:submersion/features/maps/presentation/widgets/world_copies.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Page width at and above which the layers panel docks beside the map.
const double kInsightsMapDockWidth = 840;

/// The docked panel's width.
const double kInsightsMapPanelWidth = 280;

/// The bottom panel's tallest, and its share of the page at most.
const double _bottomPanelMaxHeight = 360;
const double _bottomPanelShare = 0.45;

/// Room the off-map chip leaves for the corner controls: their margin, the
/// 44 px round buttons, and a gap.
const double _cornerControlsClearance = Spacing.s16 + 44 + Spacing.s16;

/// The corner's round buttons: layers, fit-all, time and the compass.
const int _cornerButtons = 4;

/// The time slider's share of the page at most; past it, it scrolls.
const double _stripShare = 0.5;

/// The legend's share of the map's height at most.
const double _legendShare = 0.4;

/// What a tapped cluster's sites keep clear of on every side, as on the
/// app's other maps, and what fit-all keeps.
const double _clusterPadding = 120;
const double _fitAllPadding = 50;

/// The zoom fit-all shows a single spot at, as MapCameraAnimator.fitAll does.
const double _singleSiteZoom = 12;

/// The world view the map opens on when nothing is on it.
const LatLng _worldCenter = LatLng(20, 0);
const double _worldZoom = 2;
const double _maxZoom = 18;

/// Insights' map (issue #5871): the diver's dives drawn as layers they can
/// switch on and combine, under the Insights filter.
class InsightsMapPage extends ConsumerStatefulWidget {
  const InsightsMapPage({super.key, this.embedded = false});

  /// True inside the Insights master-detail pane, which supplies the filter
  /// bar; false as a page of its own on a phone.
  final bool embedded;

  @override
  ConsumerState<InsightsMapPage> createState() => _InsightsMapPageState();
}

class _InsightsMapPageState extends ConsumerState<InsightsMapPage>
    with TickerProviderStateMixin {
  final MapController _mapController = MapController();
  late final MapCameraAnimator _camera = MapCameraAnimator(
    controller: _mapController,
    vsync: this,
  );

  /// Null until the diver opens or closes the panel: then it follows the
  /// width (open when docked, closed over a phone's map).
  bool? _panelOpen;

  /// Set when the filter changes, or when the map opened before its data;
  /// the next data frames the new set.
  bool _refitPending = false;

  /// Built once, with the first data's framing. flutter_map asserts the
  /// camera is inside the latitude constraint whenever its options change,
  /// and the opening world view is not on a pane taller than the world at
  /// the widest zoom, so new options on every rebuild would trip it there.
  MapOptions? _options;

  /// The height the bottom panel covers, from the last build: framing keeps
  /// sites above it.
  double _bottomInset = 0;

  /// The map's size at its last layout, null before the first.
  Size? _mapSize;

  /// Keeps the map's subtree, and so its camera, across layout changes.
  final GlobalKey _mapKey = GlobalKey();

  /// [side] on every edge, plus the bottom panel's height, but never more
  /// than a quarter of the room on either axis: on a short map (a landscape
  /// phone with the panel open) a fixed margin would leave the framed sites
  /// no room, and flutter_map would zoom out to the whole world.
  EdgeInsets _padded(double side) {
    final size = _mapSize;
    if (size == null) {
      return EdgeInsets.fromLTRB(side, side, side, side + _bottomInset);
    }
    final across = math.min(side, size.width / 4);
    final down = math.min(side, math.max(0.0, size.height - _bottomInset) / 4);
    return EdgeInsets.fromLTRB(across, down, across, down + _bottomInset);
  }

  /// Frames a tapped cluster's sites, always by zooming in. A cluster that
  /// still holds past the zoom a fit stops at would otherwise zoom the map
  /// out; left alone, the cluster plugin spreads its sites where they are.
  ///
  /// Nearer than that it comes in by a whole zoom level at least, as the
  /// plugin regroups once a level. On a short map the fit may not zoom in
  /// at all: sites merged at a wide distance can span more than the room it
  /// keeps, which is half the map's. One level more still shows most of
  /// them.
  void _zoomToCluster(
    LatLngBounds bounds, {
    double maxZoom = kInsightsClusterMaxZoom,
    double worldCentre = 0,
  }) {
    final zoom = _mapController.camera.zoom;
    if (zoom >= maxZoom) return;
    _camera.animateToBounds(
      bounds,
      padding: _padded(_clusterPadding),
      minZoom: math.min(zoom + 1, maxZoom),
      maxZoom: maxZoom,
      worldCentre: worldCentre,
    );
  }

  /// Frames every site clear of the edges and the bottom panel. One spot
  /// (a single site, or sites sharing coordinates) is centred in the room
  /// the panel leaves at the fit-all zoom; the shared fit centres it on the
  /// whole map, under an open panel on a short one.
  void _fitAll(List<LatLng> points) {
    final padding = _padded(_fitAllPadding);
    final usable = points.where(isUsableMapPoint).toList();
    if (usable.isNotEmpty && usable.every((p) => p == usable.first)) {
      _camera.dispose();
      _mapController.fitCamera(
        CameraFit.coordinates(
          coordinates: [usable.first],
          padding: padding,
          maxZoom: _singleSiteZoom,
        ),
      );
      return;
    }
    _camera.fitAll(points, padding: padding);
  }

  /// Where the map looks, for a saved view to keep.
  MapViewCamera _readCamera() {
    final camera = _mapController.camera;
    return MapViewCamera(
      latitude: camera.center.latitude,
      longitude: normalizeLongitude(camera.center.longitude),
      zoom: camera.zoom,
      rotation: camera.rotation,
    );
  }

  /// Takes the map to a saved view's place. A reframing that was waiting
  /// for data would only take it away again.
  void _moveCamera(MapViewCamera to) {
    _refitPending = false;
    _camera.animateToView(
      LatLng(to.latitude, to.longitude),
      zoom: to.zoom.clamp(_worldZoom, _maxZoom),
      rotation: to.rotation,
    );
  }

  MapOptions _mapOptions(List<LatLng> points) => MapOptions(
    initialCenter: _worldCenter,
    initialZoom: _worldZoom,
    initialCameraFit: MapCameraAnimator.fitAllCameraFit(points),
    minZoom: _worldZoom,
    maxZoom: _maxZoom,
    interactionOptions: rotatableMapInteraction,
    cameraConstraint: worldMapCameraConstraint,
    onTap: (_, _) => ref.read(selectedMapItemProvider.notifier).state = null,
  );

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  static List<LatLng> _points(List<SiteMapAggregate> sites) => [
    for (final s in sites) LatLng(s.latitude, s.longitude),
  ];

  @override
  Widget build(BuildContext context) {
    // A new filter or a different diver is a new set of sites: close the
    // card and frame the new set when it arrives.
    void startOver() {
      ref.read(selectedMapItemProvider.notifier).state = null;
      _refitPending = true;
    }

    ref.listen(insightsFilterProvider, (_, _) => startOver());
    ref.listen(currentDiverIdProvider, (_, _) => startOver());
    // Switching a layer off drops its selection, so switching it back on
    // does not reopen an old card.
    ref.listen(enabledInsightsMapLayersProvider, (_, next) {
      final selection = ref.read(selectedMapItemProvider);
      if (selection != null && !next.contains(selection.layerId)) {
        ref.read(selectedMapItemProvider.notifier).state = null;
      }
    });
    ref.listen(mapFramedSitesProvider, (_, next) {
      final sites = next.value;
      if (!_refitPending || next.isLoading || sites == null) return;
      _refitPending = false;
      _fitAll(_points(sites));
    });

    final content = LayoutBuilder(
      builder: (context, constraints) {
        final docked = constraints.maxWidth >= kInsightsMapDockWidth;
        // On a narrow page the time slider and the bottom panel take turns:
        // together they would leave the map no room.
        final strip = ref.watch(insightsMapTimeStripOpenProvider);
        final open = (_panelOpen ?? docked) && (docked || !strip);
        final stripOpen = ref.read(insightsMapTimeStripOpenProvider.notifier);
        void toggle() {
          if (!docked && !open) stripOpen.state = false;
          setState(() => _panelOpen = !open);
        }

        void toggleStrip() {
          if (!docked && !strip) setState(() => _panelOpen = false);
          stripOpen.state = !strip;
        }

        final panel = InsightsMapPanel(
          onClose: toggle,
          readCamera: _readCamera,
          moveCamera: _moveCamera,
        );
        // [map] with the time slider under it while that is open. Under, not
        // over: the legend, a card and the fit then need not know of it.
        Widget withStrip(Widget map) => Column(
          children: [
            Expanded(child: map),
            if (strip)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: constraints.maxHeight * _stripShare,
                ),
                child: SingleChildScrollView(
                  child: MapTimeStrip(
                    showBars: constraints.maxHeight >= kLowMapHeight,
                  ),
                ),
              ),
          ],
        );

        if (docked) {
          return Row(
            children: [
              Expanded(
                child: withStrip(
                  _mapStack(context, docked, open, toggle, toggleStrip, 0),
                ),
              ),
              if (open)
                SizedBox(
                  width: kInsightsMapPanelWidth,
                  child: Material(
                    color: Theme.of(context).colorScheme.surfaceContainerLow,
                    child: panel,
                  ),
                ),
            ],
          );
        }
        final panelHeight = math.min(
          _bottomPanelMaxHeight,
          constraints.maxHeight * _bottomPanelShare,
        );
        return withStrip(
          Stack(
            children: [
              Positioned.fill(
                child: _mapStack(
                  context,
                  docked,
                  open,
                  toggle,
                  toggleStrip,
                  open ? panelHeight : 0,
                ),
              ),
              if (open)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: panelHeight,
                  child: Material(
                    elevation: 8,
                    color: Theme.of(context).colorScheme.surfaceContainerLow,
                    child: panel,
                  ),
                ),
            ],
          ),
        );
      },
    );

    if (widget.embedded) return SizedBox.expand(child: content);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.insights_category_map_title),
        actions: const [InsightsFilterAction()],
      ),
      body: Column(
        children: [
          const InsightsFilterBar(),
          Expanded(child: content),
        ],
      ),
    );
  }

  /// The map and what floats over it. [bottomInset] is the height a bottom
  /// panel covers, which the legend and the site card stay above. Unless
  /// [docked], the legend collapses to a button.
  Widget _mapStack(
    BuildContext context,
    bool docked,
    bool panelOpen,
    VoidCallback togglePanel,
    VoidCallback toggleStrip,
    double bottomInset,
  ) {
    final l10n = context.l10n;
    final sitesAsync = ref.watch(siteMapAggregatesProvider);
    final sites = sitesAsync.value ?? const <SiteMapAggregate>[];
    final layers = enabledLayersInDrawOrder(
      ref.watch(enabledInsightsMapLayersProvider),
    );
    final offMapAsync = ref.watch(offMapDiveIdsProvider);
    final offMap = offMapAsync.value ?? const <String>[];
    // The card belongs to the selected mark's layer: with that layer off
    // there is no mark to show it for, and a card would hide the legends.
    final selection = ref.watch(selectedMapItemProvider);
    final card = selection == null
        ? null
        : layers
              .where((l) => l.id == selection.layerId)
              .firstOrNull
              ?.buildCardFor(context, selection);
    final points = _points(sites);
    // What fit-all frames and what the empty state looks for: everything
    // the layers that are on draw, not the sites alone.
    final frame = watchEnabledFramePoints(ref, layers);
    // With a filter on, an empty map means the filter matched nothing,
    // unless the dives it matched are all off the map: then, as without a
    // filter, their sites lack coordinates. Decided once the off-map count
    // has loaded, so the message does not change under the diver.
    final nothingMatched =
        ref.watch(insightsMapFilterProvider).hasActiveFilters && offMap.isEmpty;
    final emptyStateReady = offMapAsync.hasValue || offMapAsync.hasError;
    final narrowed = ref.watch(mapShownTimeRangeProvider) != null;
    _bottomInset = bottomInset;
    if (_options == null) {
      // Opened before the data, or while it reloads for a filter changed
      // elsewhere: frame it when it arrives.
      final framed = ref.watch(mapFramedSitesProvider);
      if (!framed.hasValue || framed.isLoading) _refitPending = true;
      _options = _mapOptions(_points(framed.value ?? sites));
    }

    // Keyed so the map moves, rather than being rebuilt, when the page
    // switches between the docked and the bottom panel layouts: a rebuilt
    // FlutterMap applies its opening fit again and loses the diver's view.
    return LayoutBuilder(
      key: _mapKey,
      builder: (context, constraints) {
        // Recorded for framing, which runs later from taps and data.
        _mapSize = constraints.biggest;
        // Too low for a column of round buttons: they lie in a row.
        final low = constraints.maxHeight < kLowMapHeight;
        return Stack(
          children: [
            InsightsMapFrame(
              zoomToBounds: _zoomToCluster,
              coveredBottom: bottomInset,
              child: TrackpadZoomMap(
                controller: _mapController,
                child: FlutterMap(
                  mapController: _mapController,
                  options: _options!,
                  children: [
                    const SubmersionMapLayers(overlays: MapOverlayScope.all),
                    for (final layer in layers)
                      KeyedSubtree(
                        key: ValueKey('insights_map_draw_${layer.id}'),
                        child: layer.buildMapLayer(context),
                      ),
                    const MapAttribution(),
                  ],
                ),
              ),
            ),
            Positioned(
              top: Spacing.s16,
              right: Spacing.s16,
              child: MapCornerControls(
                controller: _mapController,
                direction: low ? Axis.horizontal : Axis.vertical,
                moreButton: MapTimeButton(
                  open: ref.watch(insightsMapTimeStripOpenProvider),
                  onPressed: toggleStrip,
                ),
                layersButton: MapRoundControl(
                  child: IconButton(
                    iconSize: 22,
                    tooltip: panelOpen
                        ? l10n.insights_map_layers_hide
                        : l10n.insights_map_layers_show,
                    icon: const Icon(Icons.layers_outlined),
                    onPressed: togglePanel,
                  ),
                ),
                // What the layers that are on have drawn so far, without
                // waiting for one still loading; with none on, or none of
                // them drawing anything, the sites in scope, so the button
                // never does nothing.
                onFitAll: () =>
                    _fitAll(frame.ready.isNotEmpty ? frame.ready : points),
              ),
            ),
            if (offMap.isNotEmpty)
              Positioned(
                top: Spacing.s16,
                left: Spacing.s16,
                // Stops short of the corner controls, so a long translation
                // shortens the chip instead of covering the Layers button.
                right: low
                    ? MapCornerControls.extent(_cornerButtons) + Spacing.s32
                    : _cornerControlsClearance,
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: ActionChip(
                    avatar: const Icon(Icons.location_off_outlined),
                    label: Text(
                      l10n.insights_map_offMap(offMap.length),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    // Off while a new count loads: the list would read the
                    // new filter under the old count.
                    onPressed: offMapAsync.isLoading
                        ? null
                        : () => openMapDives(
                            context,
                            ref,
                            chart: l10n.insights_category_map_title,
                            row: l10n.insights_map_offMap(offMap.length),
                            load: (repository, diverId, scope) =>
                                repository.getOffMapDiveIds(
                                  diverId: diverId,
                                  filter: scope,
                                ),
                          ),
                  ),
                ),
              ),
            if (card != null)
              // Bounded by the map's own height, so a card with more rows
              // than fit (a flag holding every record, on a phone on its
              // side) scrolls inside the map and never runs off its top.
              // The slot takes no taps itself: the map stays draggable
              // around the card.
              Positioned(
                left: Spacing.s16,
                right: Spacing.s16,
                top: Spacing.s16,
                bottom: Spacing.s16 + bottomInset,
                child: Align(alignment: Alignment.bottomCenter, child: card),
              )
            else
              Positioned(
                left: Spacing.s16,
                bottom: Spacing.s16 + bottomInset,
                child: InsightsMapLegend(
                  maxHeight: constraints.maxHeight * _legendShare,
                  collapsible: !docked,
                ),
              ),
            if (sitesAsync case AsyncError(
              :final error,
            ) when !sitesAsync.hasValue)
              Center(
                child: Card(
                  key: const ValueKey('insights_map_error'),
                  margin: const EdgeInsets.all(Spacing.s32),
                  child: Padding(
                    padding: const EdgeInsets.all(Spacing.s24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.error_outline,
                          size: Spacing.s48,
                          color: Theme.of(context).colorScheme.error,
                        ),
                        const SizedBox(height: Spacing.s16),
                        Text(
                          l10n.diveLog_map_errorLoading(error),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: Spacing.s16),
                        FilledButton(
                          onPressed: () {
                            ref.invalidate(siteMapAggregatesReadProvider);
                            ref.invalidate(offMapDiveIdsReadProvider);
                          },
                          child: Text(l10n.diveLog_error_retry),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            // Nothing to draw at all: no site, and no layer that is on has
            // a position of its own (an entry fix, a photo, a track). Never
            // while the time range is narrowed: that is a stretch without
            // dives, which the slider says, not a log without a map.
            if (!narrowed &&
                sitesAsync.hasValue &&
                !sitesAsync.isLoading &&
                sites.isEmpty &&
                emptyStateReady &&
                !frame.pending &&
                frame.ready.isEmpty)
              Center(
                child: Card(
                  margin: const EdgeInsets.all(Spacing.s32),
                  child: Padding(
                    padding: const EdgeInsets.all(Spacing.s24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.map_outlined,
                          size: Spacing.s48,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: Spacing.s16),
                        Text(
                          nothingMatched
                              ? l10n.diveLog_emptyFiltered_title
                              : l10n.insights_map_empty_title,
                          style: Theme.of(context).textTheme.titleMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: Spacing.s8),
                        Text(
                          nothingMatched
                              ? l10n.diveLog_emptyFiltered_subtitle
                              : l10n.insights_map_empty_body,
                          style: Theme.of(context).textTheme.bodyMedium,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
