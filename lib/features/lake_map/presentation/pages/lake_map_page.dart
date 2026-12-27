import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/async_value_extensions.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';
import 'package:submersion/features/dive_3d/presentation/widgets/terrain_appearance_sheet.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_feature.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';
import 'package:submersion/features/lake_map/domain/terrain/lake_terrain_look.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_marker_layer.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_attribution.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_legend.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_message.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_pack_pending_message.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_scene_markers.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_site_list_sheet.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_tile_activity.dart';
import 'package:submersion/features/lake_map/presentation/widgets/settled_exaggeration.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_overlay_chips.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The 3D lake map of one lake pack water (issue #5327): free flight over
/// its bed and shore, the diver's own dive sites in it, the depth legend and
/// the data credit, in the diver's seascape appearance.
///
/// Opened from a dive site ([focusSiteId]), it starts at that site and adds
/// the site's dive paths.
class LakeMapPage extends ConsumerStatefulWidget {
  const LakeMapPage({super.key, required this.waterId, this.focusSiteId});

  final String waterId;
  final String? focusSiteId;

  @override
  ConsumerState<LakeMapPage> createState() => _LakeMapPageState();
}

class _LakeMapPageState extends ConsumerState<LakeMapPage>
    with SettledExaggeration {
  final _HomeRequests _home = _HomeRequests();
  final LakeFlyRequests _fly = LakeFlyRequests();
  LakeViewStatus _status = LakeViewStatus.starting;

  /// Bumped by the retry after the first tiles failed: a new view starts
  /// over with fresh readers and no backoff.
  int _attempt = 0;

  /// Whether the view is still bringing in tiles (issue #6036).
  final ValueNotifier<bool> _tilesLoading = ValueNotifier(false);

  /// The site last flown to from the list, highlighted like the focus site.
  String? _pickedSiteId;

  @override
  void dispose() {
    _home.dispose();
    _fly.dispose();
    _tilesLoading.dispose();
    super.dispose();
  }

  /// A new view starts for it.
  @override
  void onExaggerationSettled() => _status = LakeViewStatus.starting;

  /// Lists the lake's sites; the one picked is flown to and highlighted.
  Future<void> _pickSite(List<DiveSite> sites) async {
    final site = await showLakeSiteListSheet(context, sites);
    final location = site?.location;
    if (!mounted || site == null || location == null) return;
    setState(() => _pickedSiteId = site.id);
    _fly.flyTo(
      LakeOverlayPoint(
        longitude: location.longitude,
        latitude: location.latitude,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final water = ref.watch(lakeWaterProvider(widget.waterId));
    final repository = ref.watch(lakeTileRepositoryProvider);
    final manifest = ref.watch(lakeScreenManifestProvider).value;
    final title = water.value?.name ?? l10n.lakeMap_title;
    final sites =
        ref.watch(lakeSitesProvider(widget.waterId)).value ?? const [];
    final ready = _status == LakeViewStatus.ready;
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
            icon: const Icon(Icons.place_outlined),
            tooltip: l10n.lakeMap_action_sites,
            onPressed: ready && sites.any((s) => s.location != null)
                ? () => _pickSite(sites)
                : null,
          ),
          IconButton(
            icon: const Icon(Icons.home_outlined),
            tooltip: l10n.lakeMap_action_home,
            onPressed: ready ? _home.request : null,
          ),
          IconButton(
            icon: const Icon(Icons.tune),
            tooltip: l10n.dive3d_seascape_viewSettings,
            // The site it was opened from brings its own exaggeration, as
            // in that site's own 3D view.
            onPressed: () => showTerrainAppearanceSheet(
              context,
              siteId: widget.focusSiteId,
              isolatePaths: false,
              lakeRenderer: true,
              automaticExaggeration: 1.0,
            ),
          ),
        ],
      ),
      body: _content(context, water, repository, manifest),
    );
  }

  /// Keeps the view while a provider reloads (a reload is loading with the
  /// old value still there): switching to a spinner would tear the view down
  /// and lose the camera and every loaded tile.
  Widget _content(
    BuildContext context,
    AsyncValue<LakeWater?> water,
    AsyncValue<LakeTileRepository?> repository,
    LakePackManifest? manifest,
  ) {
    final l10n = context.l10n;
    if (water.hasValue && repository.hasValue) {
      final w = water.value;
      final r = repository.value;
      if (w == null || r == null) {
        return LakeMapMessage(text: l10n.lakeMap_error_noPack);
      }
      return _body(context, w, r, manifest);
    }
    // A retry keeps the old error while it runs: that is the spinner's turn.
    bool failed(AsyncValue<Object?> v) => v.hasError && !v.isLoading;
    if (failed(water) || failed(repository)) {
      return LakeMapMessage(
        text: l10n.lakeMap_error_load,
        onRetry: () {
          // Reload what failed, down to its source: the repository waits on
          // the cache and the offline store, and an error there would come
          // back unchanged otherwise.
          if (water.hasError) ref.invalidate(lakeScreenManifestProvider);
          if (repository.hasError) {
            ref
              ..invalidate(lakeTileCacheProvider)
              ..invalidate(lakeOfflineStoreProvider)
              ..invalidate(lakeTileRepositoryProvider);
          }
        },
      );
    }
    // The lake waits for the lake pack on a first start (issue #6036).
    return const LakePackPendingMessage(
      // A failed load shows as this page's own error, with its retry.
      offerRetry: false,
      child: Center(child: CircularProgressIndicator()),
    );
  }

  Widget _body(
    BuildContext context,
    LakeWater water,
    LakeTileRepository repository,
    LakePackManifest? manifest,
  ) {
    // A copy downloaded for offline use is read instead of the published
    // archive, whatever its revision (see [lakeToDraw]). Waited for: the view
    // would read over the network first, or start over and lose the camera
    // once the copy is known.
    final copy = ref.watch(offlineLakeCopyProvider(water.id));
    if (!copy.hasSettled) {
      return const Center(child: CircularProgressIndicator());
    }
    final read = lakeToDraw(water, copy.value);
    final controls = ref.watch(lakeMapControlsNotifierProvider);
    final focusSiteId = widget.focusSiteId;
    LakeSiteOverlay? focus;
    if (focusSiteId != null) {
      final focusAsync = ref.watch(
        lakeSiteOverlayProvider((siteId: focusSiteId, isolatePaths: false)),
      );
      // The camera starts at the site: wait for it. A site that turns out
      // not to be in this lake opens the whole lake.
      if (!focusAsync.hasValue && !focusAsync.hasError) {
        return const Center(child: CircularProgressIndicator());
      }
      final overlay = focusAsync.value;
      if (overlay?.water.id == water.id) focus = overlay;
    }
    final sites = ref.watch(lakeSitesProvider(water.id)).value ?? const [];
    final paths = focus?.paths ?? const <LakeOverlayPath>[];
    final features = focus?.features ?? const <SiteFeature>[];
    final appearance = ref.watch(
      settingsProvider.select((s) => s.seascapeAppearance),
    );
    final visible = appearance.visibleOverlays;
    final markers = lakeSceneMarkers(
      visible: visible,
      paths: paths,
      sites: sites,
      features: features,
      highlightedSiteId: _pickedSiteId ?? focusSiteId,
      pickedSiteId: _pickedSiteId,
    );
    final feet = ref.watch(
      settingsProvider.select((s) => s.depthUnit == DepthUnit.feet),
    );
    final override = focusSiteId == null
        ? null
        : ref.watch(
            settingsProvider.select(
              (s) => s.seascapeVerticalExaggerationOverrides[focusSiteId],
            ),
          );
    final exaggeration = settledExaggeration(lakeExaggerationOf(override));
    final look = LakeTerrainLook.from(
      appearance,
      contours: visible.contains(SceneOverlay.contours),
      walls: visible.contains(SceneOverlay.steepWalls),
      feet: feet,
    );
    final center = focus?.center;
    final imagery = ref.watch(lakeImageryClientProvider);
    final scene = Stack(
      fit: StackFit.expand,
      children: [
        LakeTerrainView(
          key: ValueKey(
            'lakeTerrain_${water.id}_${LakePackCoverage.revisionOf(read)}_'
            '${exaggeration}_$_attempt',
          ),
          water: read,
          readTile: (z, x, y) => repository.tile(read, z, x, y),
          rejectTile: (z, x, y) => repository.forget(read, z, x, y),
          pool: ref.read(lakeMeshPoolProvider.future),
          tilesLoading: _tilesLoading,
          controls: controls,
          markers: markers,
          paths: paths,
          showPaths: visible.contains(SceneOverlay.paths),
          look: look,
          exaggeration: exaggeration,
          imagery: imagery == null
              ? null
              : (read: imagery.tile, maxZoom: imagery.maxZoom),
          focus: center == null
              ? null
              : LakeOverlayPoint(
                  longitude: center.longitude,
                  latitude: center.latitude,
                ),
          homeRequests: _home,
          flyRequests: _fly,
          onStatus: (s) {
            setState(() => _status = s);
            // Remembered for the other lake views (issue #6005), but only
            // without Flutter GPU: any other failed start may work the next
            // time, and the flag hides the lakes for the whole session.
            if (s == LakeViewStatus.unsupported &&
                !ref.read(lakeRendererAvailableProvider)) {
              ref.read(lakeRendererUnsupportedProvider.notifier).state = true;
            }
          },
          markerBuilder: (context, marker) => LakeSceneMarker(
            marker,
            features: features,
            opensHighlighted: true,
          ),
          onFeatureTap: (marker) =>
              openLakeFeature(context, ref, marker, features),
        ),
        if (_status == LakeViewStatus.starting)
          const Center(child: CircularProgressIndicator()),
        if (_status == LakeViewStatus.unsupported)
          LakeMapMessage(text: context.l10n.lakeMap_error_unsupported),
        // Over the blank scene too. No retry: the tiles did answer.
        if (_status == LakeViewStatus.empty)
          LakeMapMessage(text: context.l10n.lakeMap_error_noPack, opaque: true),
        // Over the blank scene, which keeps retrying underneath and takes
        // the message away when a tile arrives.
        if (_status == LakeViewStatus.failed)
          LakeMapMessage(
            text: context.l10n.lakeMap_error_load,
            onRetry: () => setState(() {
              _attempt++;
              _status = LakeViewStatus.starting;
            }),
            opaque: true,
          ),
        // Both let drags and the wheel through to the terrain, which may well
        // start there; a tap on the credit opens its sources (issue #6003).
        if (_status == LakeViewStatus.ready) ...[
          Positioned(
            right: Spacing.s8,
            top: Spacing.s8,
            child: IgnorePointer(
              // Clear of a notch in landscape, as the credit below is.
              child: SafeArea(
                left: false,
                bottom: false,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LakeTileActivity(loading: _tilesLoading),
                    const SizedBox(width: Spacing.s8),
                    LakeMapLegend(
                      deepestMeters: look.legendDeepestMeters,
                      bands: look.rampBands,
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Bound on both sides, so a long credit wraps instead of running
          // off the screen.
          Positioned(
            left: Spacing.s8,
            right: Spacing.s8,
            bottom: Spacing.s8,
            child: SafeArea(
              child: Align(
                alignment: Alignment.bottomLeft,
                heightFactor: 1,
                child: LakeMapAttribution(
                  sources: lakeCreditOf(
                    water,
                    published: manifest,
                    copy: copy.value,
                  ),
                  imageryCredit: look.wantsImagery
                      ? imagery?.attribution
                      : null,
                ),
              ),
            ),
          ),
        ],
      ],
    );
    return Column(
      children: [
        Expanded(child: scene),
        // Nothing to switch without a scene. Paths and features are those of
        // the site the map was opened from (issue #6207).
        if (_status == LakeViewStatus.starting ||
            _status == LakeViewStatus.ready)
          SafeArea(
            top: false,
            child: SiteTerrainOverlayChips(
              hasPaths: focus != null,
              hasFeatures: focus != null,
            ),
          ),
      ],
    );
  }
}

/// Asks the view to put the camera back on its start pose.
class _HomeRequests extends ChangeNotifier {
  void request() => notifyListeners();
}
