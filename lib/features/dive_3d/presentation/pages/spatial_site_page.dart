import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/constants/map_tile_config.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/async_value_extensions.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_3d/application/spatial_providers.dart';
import 'package:submersion/features/dive_3d/application/terrain_drag_provider.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_appearance.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_axes.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_surface.dart';
import 'package:submersion/features/dive_3d/domain/tissue/tissue_surface_picker.dart';
import 'package:submersion/features/dive_3d/presentation/scene_player.dart';
import 'package:submersion/features/dive_3d/presentation/seascape_chrome.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/seascape_depth_legend.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/seascape_hover_tooltip.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/terrain_appearance_sheet.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/tissue_tooltip_layout.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';
import 'package:submersion/features/dive_3d/presentation/renderer/hover_picker.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/dive_3d_interactive_viewport.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/scene_player_bar.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_playback_context.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_providers.dart';
import 'package:submersion/features/site_scape/presentation/folding_overlay_bar.dart';
import 'package:submersion/features/site_scape/presentation/lake_position_pane.dart';
import 'package:submersion/features/site_scape/presentation/path_provenance_chip.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/sea_terrain_providers.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_source_sheet.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_overlay_chips.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_pane.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Fullscreen spatial seascape for one dive: the dive's reconstructed swim
/// path, threaded through real terrain when the dive has a site to place
/// `SiteTerrainPane`'s site-level markers, features and LOD against, or
/// through a synthesized seafloor otherwise (a dive need not have a site).
///
/// Routes to whichever the dive actually has:
/// - a site with renderable terrain -> `SiteTerrainPane` with a
///   [DivePlaybackContext], the same
///   shared base `SiteTerrainPane` gives the site-only view and the
///   underwater-route view, extended with this dive's path and timeline.
///   A linked measured route rides on it as that path overlay too: it
///   used to get its own route-scale scene (#1445) back when the site
///   seascape was one kilometres-wide grid, but the inner detail grid and
///   zoom now read it fine, and the standalone scene lacked the detail
///   levels, markers and features (#3219).
///   A site in a lake of the lake pack (issue #5327) goes there directly:
///   the pane draws it with the lake renderer, whatever the seascape has.
/// - no site, or one with no coordinates, but a start in a lake of the lake
///   pack -> the lake renderer around that start (issue #6203).
/// - otherwise no site, or one with no coordinates or bathymetry ->
///   [_DiveSeascapeStandalone], this page's original
///   self-contained implementation (own terrain fetch centered on the
///   dive's own entry fix, no markers/features/LOD -- there is no site
///   record to hang those on).
class SpatialSitePage extends ConsumerWidget {
  final String diveId;

  const SpatialSitePage({super.key, required this.diveId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final diveAsync = ref.watch(diveProvider(diveId));
    // Waits for the dive to resolve rather than reading .valueOrNull before
    // routing: that would read as "no site" while still loading and start
    // the standalone implementation's own expensive terrain/path fetch,
    // only to discard it a frame later once the dive (with a site) actually
    // resolves and this switches to SiteTerrainPane instead (code review).
    if (!diveAsync.hasSettled) {
      return Scaffold(
        appBar: AppBar(title: Text(context.l10n.dive3d_spatial_title)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final dive = diveAsync.valueOrNull;
    final siteId = dive?.site?.id;
    final ownView = siteId == null
        ? _DiveSeascapeStandalone(diveId: diveId)
        : _DiveAtSite(diveId: diveId, siteId: siteId);
    if (dive?.site?.location == null) {
      // No site to place the dive at: its own start may still lie in a lake
      // of the lake pack (issue #6203).
      return LakePositionPage(
        position: divePositionProvider(diveId),
        playbackContext: DivePlaybackContext(diveId),
        title: context.l10n.dive3d_spatial_title,
        fallback: ownView,
      );
    }
    return ownView;
  }
}

/// The 3D page of a dive with a site: [SiteTerrainPane] when it has anything
/// to show there, the standalone view otherwise.
class _DiveAtSite extends ConsumerWidget {
  const _DiveAtSite({required this.diveId, required this.siteId});

  final String diveId;
  final String siteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pane = Scaffold(
      appBar: AppBar(title: Text(context.l10n.dive3d_spatial_title)),
      body: SiteTerrainPane(
        siteId: siteId,
        playbackContext: DivePlaybackContext(diveId),
      ),
    );
    // A device that cannot draw the lake keeps the rule below: the pane
    // would fall back to a seascape that may have no data for the dive.
    if (ref.watch(lakeMapOfferedProvider) &&
        !ref.watch(lakeRendererUnsupportedProvider)) {
      final lakeAsync = ref.watch(siteLakeProvider(siteId));
      if (!lakeAsync.hasSettled) {
        return Scaffold(
          appBar: AppBar(title: Text(context.l10n.dive3d_spatial_title)),
          body: const Center(child: CircularProgressIndicator()),
        );
      }
      // The value kept through a reload (its site or the pack changed):
      // valueOrNull is null then, and the lake would give way to the
      // seascape until the reload ends.
      final lake = lakeAsync.value;
      // A lake whose terrain could not be loaded keeps the rule below too.
      if (lake != null && !ref.watch(lakeTerrainUnavailableProvider(lake.id))) {
        return pane;
      }
      // Where the build offers sea sites in the lake renderer, a place
      // with a sea terrain goes to the pane as well.
      if (ref.watch(seaTerrainOfferedProvider)) {
        final seaAsync = ref.watch(siteSeaGroundProvider(siteId));
        if (!seaAsync.hasSettled) {
          return Scaffold(
            appBar: AppBar(title: Text(context.l10n.dive3d_spatial_title)),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        if (seaAsync.value != null) return pane;
      }
    }
    // A site that cannot render terrain (no coordinates, or no bathymetry
    // reachable) would leave SiteTerrainPane showing only a message, with
    // no path or timeline at all; the standalone view still shows the
    // dive's path there, over terrain centered on its own fix or a
    // synthesized seafloor.
    // isolatePaths matches the key SiteTerrainPane itself uses below for
    // this DivePlaybackContext, so this pre-check and the pane's own watch
    // share one cache entry instead of the pre-check forcing a second,
    // full-site reconstruction (issue #3571).
    final siteSceneAsync = ref.watch(
      siteSeascapeProvider((siteId: siteId, isolatePaths: true)),
    );
    if (!siteSceneAsync.hasSettled) {
      return Scaffold(
        appBar: AppBar(title: Text(context.l10n.dive3d_spatial_title)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (siteSceneAsync.valueOrNull is! SiteSeascapeReady) {
      return _DiveSeascapeStandalone(diveId: diveId);
    }
    return pane;
  }
}

class _DiveSeascapeStandalone extends ConsumerStatefulWidget {
  final String diveId;

  const _DiveSeascapeStandalone({required this.diveId});

  @override
  ConsumerState<_DiveSeascapeStandalone> createState() =>
      _DiveSeascapeStandaloneState();
}

class _DiveSeascapeStandaloneState
    extends ConsumerState<_DiveSeascapeStandalone>
    with SingleTickerProviderStateMixin {
  final ValueNotifier<double> _position = ValueNotifier(0);
  final ValueNotifier<ScenePick?> _hoverPick = ValueNotifier(null);
  late final ScenePlayer _player;

  @override
  void initState() {
    super.initState();
    _player = ScenePlayer(
      vsync: this,
      duration: const Duration(seconds: 45),
      position: _position,
    );
  }

  @override
  void dispose() {
    _player.dispose();
    _position.dispose();
    _hoverPick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sceneAsync = ref.watch(spatialGeometryProvider(widget.diveId));
    final appearance = ref.watch(
      settingsProvider.select((s) => s.seascapeAppearance),
    );
    // This view has switches for the contours and the steep walls alone, so
    // nothing else follows the shared choice: markers hidden in another view
    // could not be brought back here.
    final visible = {
      SceneOverlay.markers,
      SceneOverlay.water,
      for (final overlay in const [
        SceneOverlay.contours,
        SceneOverlay.steepWalls,
      ])
        if (appearance.visibleOverlays.contains(overlay)) overlay,
    };
    final depthUnit = ref.watch(settingsProvider.select((s) => s.depthUnit));
    // Only a dive with a linked route can toggle between it and the
    // dead-reckoned estimate; a dive with none never shows this chip.
    final hasLinkedRoute =
        ref.watch(primaryNavTrackForDiveProvider(widget.diveId)).value != null;
    final showMeasuredRoute = ref.watch(
      showMeasuredRouteProvider(widget.diveId),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.dive3d_spatial_title),
        actions: [
          IconButton(
            key: const ValueKey('seascapeAppearanceButton'),
            icon: const Icon(Icons.tune),
            tooltip: context.l10n.dive3d_seascape_viewSettings,
            // No siteId here (the standalone, no-site dive view): the
            // vertical-exaggeration section never renders, so isolatePaths
            // has no effect either way.
            onPressed: () => showTerrainAppearanceSheet(
              context,
              isolatePaths: false,
              lakeRenderer: false,
            ),
          ),
        ],
      ),
      body: sceneAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) {
          // The fallback text blames missing data; surface the real error
          // in debug builds so a provider failure is never mistaken for it.
          assert(() {
            debugPrint('spatialGeometryProvider failed: $e');
            return true;
          }());
          return Center(child: Text(context.l10n.dive3d_spatial_noPath));
        },
        data: (result) {
          final scene = result?.scene;
          if (scene == null || scene.layers.isEmpty) {
            return Center(child: Text(context.l10n.dive3d_spatial_noPath));
          }
          return Column(
            children: [
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Builder(
                        builder: (context) {
                          final axes = _buildAxes(result!.axisInputs);
                          final grid = result.grid;
                          return Dive3dInteractiveViewport(
                            scene: scene,
                            scrubPosition: _position,
                            visibleOverlays: visible,
                            drag: ref.watch(terrainDragProvider),
                            contourLabels: result.contourLabels,
                            axisFrame: axes?.frame,
                            axisLabels: axes?.labels,
                            chromeStyle: axes == null
                                ? null
                                : seascapeChromeStyle(context),
                            chromeMode: SceneChromeMode.axesOnly,
                            picker: grid == null
                                ? null
                                : GridHoverPicker(
                                    seascapePickGrid(
                                      grid,
                                      scene.layers.first.mesh,
                                    ),
                                  ),
                            hoverPick: grid == null ? null : _hoverPick,
                            terrainImagery: result.imagery?.image,
                            imageryWhiteTexel: result.imagery == null
                                ? null
                                : (
                                    u: result.imagery!.frame.whiteU,
                                    v: result.imagery!.frame.whiteV,
                                  ),
                          );
                        },
                      ),
                    ),
                    Positioned(
                      top: 8,
                      left: 8,
                      right: 8,
                      child: _captions(result!),
                    ),
                    // The legend describes the depth ramp; a photographed
                    // surface has no ramp to explain. It sits LEFT because the
                    // viewport's zoom column owns the right edge, and on a
                    // phone-sized pane a right-hand legend covers the +/-
                    // buttons outright (issue #1188).
                    if (result.grid != null &&
                        result.axisInputs != null &&
                        appearance.surfaceMode != SeascapeSurfaceMode.imagery)
                      Positioned(
                        top: 40,
                        left: 8,
                        child: SeascapeDepthLegend(
                          maxDepthMeters: result.axisInputs!.maxDepth,
                          hasLand: result.grid!.depthsMeters.any(
                            (d) => d == null || d <= 0,
                          ),
                          appearance: appearance,
                          displayUnitInMeters: depthUnit == DepthUnit.feet
                              ? 0.3048
                              : 1.0,
                          depthSymbol: depthUnit.symbol,
                        ),
                      ),
                    if (result.grid != null) _hoverTooltip(result.grid!),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (result.grid != null || hasLinkedRoute)
                      FoldingOverlayBar(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Wrap(
                            spacing: 8,
                            children: [
                              if (result.grid != null) ...[
                                FilterChip(
                                  label: Text(
                                    context
                                        .l10n
                                        .dive3d_seascape_overlay_contours,
                                  ),
                                  selected: visible.contains(
                                    SceneOverlay.contours,
                                  ),
                                  onSelected: (on) => setTerrainOverlay(
                                    ref,
                                    SceneOverlay.contours,
                                    on: on,
                                  ),
                                ),
                                FilterChip(
                                  label: Text(
                                    context.l10n.dive3d_seascape_overlay_walls,
                                  ),
                                  selected: visible.contains(
                                    SceneOverlay.steepWalls,
                                  ),
                                  onSelected: (on) => setTerrainOverlay(
                                    ref,
                                    SceneOverlay.steepWalls,
                                    on: on,
                                  ),
                                ),
                              ],
                              if (hasLinkedRoute)
                                FilterChip(
                                  key: const ValueKey(
                                    'spatial-site-show-route-toggle',
                                  ),
                                  label: Text(
                                    context
                                        .l10n
                                        .dive3d_seascape_showUnderwaterTrack,
                                  ),
                                  selected: showMeasuredRoute,
                                  onSelected: (on) =>
                                      ref
                                              .read(
                                                showMeasuredRouteProvider(
                                                  widget.diveId,
                                                ).notifier,
                                              )
                                              .state =
                                          on,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ScenePlayerBar(player: _player),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// The hover readout, clamped inside the viewport by the shared layout
  /// delegate and transparent to pointer events so it never steals hover.
  Widget _hoverTooltip(BathymetryGrid grid) {
    return Positioned.fill(
      child: IgnorePointer(
        child: ValueListenableBuilder<ScenePick?>(
          valueListenable: _hoverPick,
          builder: (context, pick, _) {
            final payload = pick?.payload;
            if (pick == null || payload is! TissuePick) {
              return const SizedBox.shrink();
            }
            return CustomSingleChildLayout(
              delegate: TissueTooltipLayoutDelegate(pick.screenPos),
              child: SeascapeHoverTooltip(pick: payload, grid: grid),
            );
          },
        ),
      ),
    );
  }

  SeascapeAxes? _buildAxes(SeascapeAxisInputs? inputs) {
    if (inputs == null) return null;
    final units = ref.watch(unitFormatterProvider);
    return buildSeascapeAxes(
      projection: seascapeProjection(inputs),
      minEast: inputs.minEast,
      maxEast: inputs.maxEast,
      minNorth: inputs.minNorth,
      maxNorth: inputs.maxNorth,
      maxDepthMeters: inputs.maxDepth,
      displayUnitInMeters: units.depthToMeters(1.0),
      distanceTitle: context.l10n.dive3d_seascape_axis_distance(
        units.depthSymbol,
      ),
      depthTitle: context.l10n.divePlanner_label_depthAxis(units.depthSymbol),
    );
  }

  Widget _captions(SpatialSceneResult result) {
    // A lake pack seafloor caption opens its source sheet (issue #6003).
    final radius = BorderRadius.circular(6);
    Widget body(String text) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.8),
        borderRadius: radius,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.info_outline, size: 14),
          const SizedBox(width: 4),
          Text(text, style: Theme.of(context).textTheme.labelSmall),
        ],
      ),
    );
    Widget padded(Widget child) => Padding(
      padding: const EdgeInsets.only(right: 6, bottom: 6),
      child: child,
    );
    Widget chip(String text) => padded(body(text));

    // The path caption states provenance: a linked measured route reads as
    // a recorded route, while dead reckoning and the straight-line
    // fallback keep the existing honest "estimated" label. The seafloor
    // chip states its own provenance: real bathymetry when a grid won,
    // otherwise the honest synthesized label.
    final sourceId = result.bathymetrySourceId;
    final resolution = result.bathymetryResolutionMeters;
    final pathLabel = pathProvenanceLabel(
      context,
      result.pathProvenance,
      result.pathSourceLabel,
    );
    return Wrap(
      children: [
        chip(pathLabel),
        if (sourceId != null && resolution != null)
          padded(
            LakeSourceCaptionTap(
              gridId: sourceId,
              borderRadius: radius,
              builder: (context, sourceName) => body(
                context.l10n.dive3d_seascape_seafloorSource(
                  sourceName,
                  resolution.round().toString(),
                ),
              ),
            ),
          )
        else
          chip(context.l10n.dive3d_spatial_synthesizedSeafloor),
        // Tile-provider credit for the draped imagery, required by the
        // imagery providers' terms of use.
        if (result.imagery != null)
          chip(
            MapTileConfig.attribution(
              ref.watch(settingsProvider.select((s) => s.mapStyle)),
            ),
          ),
      ],
    );
  }
}
