import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/providers/async_value_extensions.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/application/terrain_drag_provider.dart';
import 'package:submersion/features/dive_3d/domain/spatial/seascape_playback_context.dart';
import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';
import 'package:submersion/features/dive_3d/presentation/scene_player.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/dive_3d_interactive_viewport.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/scene_player_bar.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/terrain_appearance_sheet.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/sea_terrain_providers.dart';
import 'package:submersion/features/nav_track/application/nav_track_scene_providers.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_preview_provider.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/site_scape/presentation/folding_overlay_bar.dart';
import 'package:submersion/features/site_scape/presentation/lake_position_pane.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_overlay_chips.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_pane.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The route's own 3D view, with no dive required (spec
/// 2026-09-10-underwater-nav-track-design.md, "Route seascape").
///
/// Routes to whichever the route actually has:
/// - a site (`NavTrack.siteId`) with renderable terrain -> `SiteTerrainPane` with a
///   [NavTrackPlaybackContext], the same shared base the dive seascape and
///   the site-only view use, which gives the route the site's markers,
///   features and LOD it otherwise has no way to show.
/// - no site, or one with no coordinates or bathymetry, but a start in a lake
///   of the lake pack -> the lake renderer around that start (issue #6204).
/// - otherwise no site, or one with no coordinates or bathymetry ->
///   [_NavTrackSeascapeStandalone], this page's original
///   implementation: just the viewport and a scrub bar over
///   `navTrackSceneProvider`'s anchor-point terrain, with no markers,
///   features or LOD -- there is no site record to hang those on. Not a
///   regression: this is the same limitation the route always had.
class NavTrackSeascapePage extends ConsumerStatefulWidget {
  const NavTrackSeascapePage({super.key, required this.trackId});

  final String trackId;

  @override
  ConsumerState<NavTrackSeascapePage> createState() =>
      _NavTrackSeascapePageState();
}

class _NavTrackSeascapePageState extends ConsumerState<NavTrackSeascapePage> {
  /// Whether this page showed a held correction. It keeps the standalone view
  /// then: the preview ends as the page is popped, and another view would
  /// start loading in a page on its way out.
  bool _previewed = false;

  @override
  Widget build(BuildContext context) {
    final trackId = widget.trackId;
    final trackAsync = ref.watch(navTrackByIdProvider(trackId));
    // Waits for the route to resolve rather than reading .valueOrNull before
    // routing: that would read as "no site" while still loading and start
    // the standalone implementation's own terrain fetch, only to discard it
    // a frame later once the route (with a site) resolves and this switches
    // to SiteTerrainPane instead (code review).
    if (!trackAsync.hasSettled) {
      return Scaffold(
        appBar: AppBar(title: Text(context.l10n.navTrack_seascape_trackTitle)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final siteId = trackAsync.valueOrNull?.siteId;
    // A correction held in a sitting is drawn on this route alone: the
    // site's view reads every route from storage (issue #4527).
    if (ref.watch(navTrackPreviewProvider(trackId)) != null) _previewed = true;
    final standalone = _NavTrackSeascapeStandalone(trackId: trackId);
    if (_previewed) return standalone;
    // No site that shows anything: the route's own start may still lie in a
    // lake of the lake pack (issue #6204).
    final atOwnStart = LakePositionPage(
      position: navTrackPositionProvider(trackId),
      playbackContext: NavTrackPlaybackContext(trackId),
      title: context.l10n.navTrack_seascape_trackTitle,
      fallback: standalone,
    );
    if (siteId == null) return atOwnStart;
    final pane = Scaffold(
      appBar: AppBar(title: Text(context.l10n.navTrack_seascape_trackTitle)),
      body: SiteTerrainPane(
        siteId: siteId,
        playbackContext: NavTrackPlaybackContext(trackId),
      ),
    );
    // A site in a lake of the lake pack (issue #5327) goes to the pane
    // directly, as in the dive's 3D view: the pane draws it with the lake
    // renderer, so the seascape below would be built only to be dropped.
    // A device that cannot draw the lake, or a lake whose terrain could not
    // be loaded, keeps the rule below.
    if (ref.watch(lakeMapOfferedProvider) &&
        !ref.watch(lakeRendererUnsupportedProvider)) {
      final lakeAsync = ref.watch(siteLakeProvider(siteId));
      if (!lakeAsync.hasSettled) {
        return Scaffold(
          appBar: AppBar(
            title: Text(context.l10n.navTrack_seascape_trackTitle),
          ),
          body: const Center(child: CircularProgressIndicator()),
        );
      }
      // The value kept through a reload (its site or the pack changed):
      // valueOrNull is null then, and the lake would give way to the
      // seascape until the reload ends.
      final lake = lakeAsync.value;
      if (lake != null && !ref.watch(lakeTerrainUnavailableProvider(lake.id))) {
        return pane;
      }
      // Where the build offers sea sites in the lake renderer, a place
      // with a sea terrain goes to the pane as well.
      if (ref.watch(seaTerrainOfferedProvider)) {
        final seaAsync = ref.watch(siteSeaGroundProvider(siteId));
        if (!seaAsync.hasSettled) {
          return Scaffold(
            appBar: AppBar(
              title: Text(context.l10n.navTrack_seascape_trackTitle),
            ),
            body: const Center(child: CircularProgressIndicator()),
          );
        }
        if (seaAsync.value != null) return pane;
      }
    }
    // A site that cannot render terrain (no coordinates, or no bathymetry
    // reachable) would leave SiteTerrainPane showing only a message, with
    // no path or timeline at all; the standalone view still shows the
    // route's path there, over terrain centered on its own fix or a
    // synthesized seafloor.
    // isolatePaths matches the key SiteTerrainPane itself uses below for
    // this NavTrackPlaybackContext, so this pre-check and the pane's own
    // watch share one cache entry instead of the pre-check forcing a
    // second, full-site reconstruction (issue #3571).
    final siteSceneAsync = ref.watch(
      siteSeascapeProvider((siteId: siteId, isolatePaths: true)),
    );
    if (!siteSceneAsync.hasSettled) {
      return Scaffold(
        appBar: AppBar(title: Text(context.l10n.navTrack_seascape_trackTitle)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (siteSceneAsync.valueOrNull is! SiteSeascapeReady) {
      return atOwnStart;
    }
    return pane;
  }
}

class _NavTrackSeascapeStandalone extends ConsumerStatefulWidget {
  const _NavTrackSeascapeStandalone({required this.trackId});

  final String trackId;

  @override
  ConsumerState<_NavTrackSeascapeStandalone> createState() =>
      _NavTrackSeascapeStandaloneState();
}

class _NavTrackSeascapeStandaloneState
    extends ConsumerState<_NavTrackSeascapeStandalone>
    with SingleTickerProviderStateMixin {
  final ValueNotifier<double> _position = ValueNotifier(0);
  late final ScenePlayer _player;

  @override
  void initState() {
    super.initState();
    _player = ScenePlayer(
      vsync: this,
      duration: const Duration(seconds: 30),
      position: _position,
    );
  }

  @override
  void dispose() {
    _player.dispose();
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sceneAsync = ref.watch(navTrackSceneProvider(widget.trackId));
    final chosen = ref.watch(
      settingsProvider.select((s) => s.seascapeAppearance.visibleOverlays),
    );
    final l10n = context.l10n;
    // The overlays with a switch here; nothing else follows the shared
    // choice, as in the dive's standalone view.
    final switches = {
      SceneOverlay.contours: l10n.dive3d_seascape_overlay_contours,
      SceneOverlay.steepWalls: l10n.dive3d_seascape_overlay_walls,
    };
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.navTrack_seascape_trackTitle),
        actions: [
          IconButton(
            key: const ValueKey('seascapeAppearanceButton'),
            icon: const Icon(Icons.tune),
            tooltip: l10n.dive3d_seascape_viewSettings,
            onPressed: () => showTerrainAppearanceSheet(
              context,
              isolatePaths: true,
              lakeRenderer: false,
            ),
          ),
        ],
      ),
      body: sceneAsync.when(
        // The settings rebuild the scene: the view stays, and with it where
        // the diver looks from.
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) =>
            Center(child: Text(l10n.navTrack_seascape_trackNoScene)),
        data: (result) {
          final scene = result?.scene;
          if (result == null || scene == null || scene.layers.isEmpty) {
            return Center(child: Text(l10n.navTrack_seascape_trackNoScene));
          }
          final imagery = result.imagery;
          return Column(
            children: [
              Expanded(
                child: Dive3dInteractiveViewport(
                  scene: scene,
                  scrubPosition: _position,
                  drag: ref.watch(terrainDragProvider),
                  visibleOverlays: {
                    SceneOverlay.markers,
                    SceneOverlay.water,
                    ...switches.keys.where(chosen.contains),
                  },
                  contourLabels: result.contourLabels,
                  terrainImagery: imagery?.image,
                  imageryWhiteTexel: imagery == null
                      ? null
                      : (u: imagery.frame.whiteU, v: imagery.frame.whiteV),
                ),
              ),
              SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Both need a measured seafloor.
                    if (result.grid != null)
                      FoldingOverlayBar(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: Spacing.s8,
                          ),
                          child: Wrap(
                            spacing: Spacing.s8,
                            children: [
                              for (final MapEntry(key: overlay, value: label)
                                  in switches.entries)
                                FilterChip(
                                  label: Text(label),
                                  selected: chosen.contains(overlay),
                                  onSelected: (on) =>
                                      setTerrainOverlay(ref, overlay, on: on),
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
}
