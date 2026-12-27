import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/async_value_extensions.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';
import 'package:submersion/features/lake_map/domain/terrain/lake_terrain_look.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_scene_subject.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_marker_layer.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_scene_tools.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_world.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_compass.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_attribution.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_legend.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_message.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_measure_panel.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_scale_bar.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_scene_markers.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_spot_readout.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_tile_activity.dart';
import 'package:submersion/features/lake_map/presentation/widgets/settled_exaggeration.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A dive site in a pack lake (issue #5327), or a bare position there (issue
/// #6203), drawn by the lake renderer: the lake's terrain around it, the
/// site's dive paths, the diver's sites in the lake and the site's features,
/// styled by the diver's seascape appearance and the overlays switched on in
/// [visible].
///
/// With a path in [subject], one dive's or route's is drawn on its own
/// and a diver marker follows [scrub] along it. [onStatus] reports when the
/// device cannot draw the scene, so the host can fall back to the seascape.
class SiteLakeScene extends ConsumerStatefulWidget {
  const SiteLakeScene({
    super.key,
    required this.subject,
    required this.water,
    required this.visible,
    required this.scrub,
    this.onStatus,
    this.homeRequests,
    this.insideScrollingPage = false,
    this.chart = false,
  });

  final LakeSceneSubject subject;
  final LakeWater water;
  final Set<SceneOverlay> visible;
  final ValueListenable<double> scrub;

  /// Told each new status, and the water the view reporting it was given:
  /// an older offline copy, or one a release has just replaced.
  final void Function(LakeViewStatus status, LakeWater drawn)? onStatus;

  /// See [LakeTerrainView.homeRequests].
  final Listenable? homeRequests;

  /// See [LakeTerrainView.insideScrollingPage].
  final bool insideScrollingPage;

  /// See [LakeTerrainView.chart].
  final bool chart;

  @override
  ConsumerState<SiteLakeScene> createState() => _SiteLakeSceneState();
}

class _SiteLakeSceneState extends ConsumerState<SiteLakeScene>
    with SettledExaggeration {
  LakeViewStatus _status = LakeViewStatus.starting;

  /// The archive and level [_status] is about.
  String? _revision;

  /// Whether the view is still bringing in tiles (issue #6036).
  final ValueNotifier<bool> _tilesLoading = ValueNotifier(false);

  final ValueNotifier<double?> _chartScale = ValueNotifier(null);
  final LakeSceneTools _tools = LakeSceneTools();

  @override
  void dispose() {
    _tilesLoading.dispose();
    _chartScale.dispose();
    _tools.dispose();
    super.dispose();
  }

  /// A new view starts for it; it reports only when it is ready.
  @override
  void onExaggerationSettled() => _status = LakeViewStatus.starting;

  void _setStatus(LakeViewStatus status, LakeWater drawn) {
    if (_status == status) return;
    setState(() => _status = status);
    widget.onStatus?.call(status, drawn);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final subject = widget.subject;
    final overlayAsync = ref.watch(subject.overlay);
    final repositoryAsync = ref.watch(lakeTileRepositoryProvider);
    final overlay = overlayAsync.value;
    final repository = repositoryAsync.value;
    // Only with nothing to draw: a reload that fails keeps the last value,
    // and the message would tear the running view down, its camera and
    // every loaded tile with it.
    if ((overlay == null && overlayAsync.hasError) ||
        (repository == null && repositoryAsync.hasError)) {
      return LakeMapMessage(
        text: l10n.lakeMap_error_load,
        onRetry: () {
          if (overlayAsync.hasError) {
            subject.retry(ref, waterId: widget.water.id);
          }
          // Down to its source: the repository waits on the cache and the
          // offline store, and an error there would come back unchanged.
          if (repositoryAsync.hasError) {
            ref
              ..invalidate(lakeTileCacheProvider)
              ..invalidate(lakeOfflineStoreProvider)
              ..invalidate(lakeTileRepositoryProvider);
          }
        },
      );
    }
    // A copy downloaded for offline use is read instead of the published
    // archive, whatever its revision (see [lakeToDraw]). Waited for: the view
    // would read over the network first, or start over and lose the camera
    // once the copy is known.
    final copy = ref.watch(offlineLakeCopyProvider(widget.water.id));
    if (overlay == null || repository == null || !copy.hasSettled) {
      return const Center(child: CircularProgressIndicator());
    }

    final appearance = ref.watch(
      settingsProvider.select((s) => s.seascapeAppearance),
    );
    final feet = ref.watch(
      settingsProvider.select((s) => s.depthUnit == DepthUnit.feet),
    );
    final override = ref.watch(
      settingsProvider.select(
        (s) => s.seascapeVerticalExaggerationOverrides[subject.siteId],
      ),
    );
    final exaggeration = settledExaggeration(lakeExaggerationOf(override));
    final look = LakeTerrainLook.from(
      appearance,
      contours: widget.visible.contains(SceneOverlay.contours),
      walls: widget.visible.contains(SceneOverlay.steepWalls),
      feet: feet,
    );
    final activePath = subject.activePath;
    final active = activePath == null
        ? null
        : ref.watch(activePath).value?.path;
    final paths = [...overlay.paths, ?active];
    final manifest = ref.watch(lakePackManifestProvider).value;
    final water = widget.water;
    final read = lakeToDraw(water, copy.value);
    final revision = LakePackCoverage.revisionOf(read);
    if (_revision != revision) {
      // A new view starts for it: what the last one said is about another
      // archive, and the same answer from this one is news.
      _revision = revision;
      _status = LakeViewStatus.starting;
    }
    final staticMarkers = lakeSceneMarkers(
      visible: widget.visible,
      paths: paths,
      sites: overlay.sites,
      features: overlay.features,
      highlightedSiteId: subject.siteId,
    );
    final imagery = ref.watch(lakeImageryClientProvider);

    final scene = Stack(
      fit: StackFit.expand,
      children: [
        ValueListenableBuilder<double>(
          valueListenable: widget.scrub,
          builder: (context, scrub, _) {
            final diver = active?.pointAt(scrub);
            return LakeTerrainView(
              key: ValueKey('siteLake_${water.id}_${revision}_$exaggeration'),
              terrain: lakeTerrainOf(
                read,
                readTile: (z, x, y) => repository.tile(read, z, x, y),
                rejectTile: (z, x, y) => repository.forget(read, z, x, y),
              ),
              pool: ref.read(lakeMeshPoolProvider.future),
              tilesLoading: _tilesLoading,
              controls: ref.watch(lakeMapControlsNotifierProvider),
              focus: LakeOverlayPoint(
                longitude: overlay.center.longitude,
                latitude: overlay.center.latitude,
              ),
              exaggeration: exaggeration,
              look: look,
              imagery: imagery == null
                  ? null
                  : (read: imagery.tile, maxZoom: imagery.maxZoom),
              // The chart shows the bed's colours as the legend has them.
              showWater: !widget.chart,
              chart: widget.chart,
              chartScale: _chartScale,
              paths: paths,
              showPaths:
                  widget.visible.contains(SceneOverlay.paths) || active != null,
              markers: [
                ...staticMarkers,
                if (diver != null)
                  LakeMarker(
                    id: 'diver',
                    label: '',
                    longitude: diver.longitude,
                    latitude: diver.latitude,
                    depthMeters: diver.depthMeters,
                    kind: LakeMarkerKind.diver,
                  ),
              ],
              homeRequests: widget.homeRequests,
              tools: _tools,
              spotBuilder: (context, spot, onClose) => LakeSpotReadout(
                spot: spot,
                onClose: onClose,
                onMeasure: onClose == null
                    ? null
                    : () => _tools.startMeasuring(spot),
              ),
              onStatus: (status) => _setStatus(status, read),
              insideScrollingPage: widget.insideScrollingPage,
              markerBuilder: (context, marker) => LakeSceneMarker(
                marker,
                features: overlay.features,
                // The site itself is already open.
                opensHighlighted: false,
              ),
              onFeatureTap: (marker) =>
                  openLakeFeature(context, ref, marker, overlay.features),
            );
          },
        ),
        if (_status == LakeViewStatus.starting)
          const Center(child: CircularProgressIndicator()),
        // The legend above the credit, so a long credit on a narrow card
        // wraps under it instead of running beneath it.
        if (_status == LakeViewStatus.ready)
          Positioned(
            left: Spacing.s8,
            right: Spacing.s8,
            bottom: Spacing.s8,
            // Clear of a notch in landscape where the view fills the screen;
            // the card of a scrolling page is not at its edges.
            // Touches and the wheel go through to the terrain, as on the
            // full lake map; only a tap on the credit stays there and opens
            // its sources (issue #6003).
            child: SafeArea(
              left: !widget.insideScrollingPage,
              right: !widget.insideScrollingPage,
              top: false,
              bottom: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          LakeCompass(
                            heading: _tools.heading,
                            onTap: widget.chart ? null : _tools.north.turnNorth,
                          ),
                          if (widget.chart) ...[
                            const SizedBox(height: Spacing.s4),
                            IgnorePointer(
                              child: LakeScaleBar(metersPerPixel: _chartScale),
                            ),
                          ],
                        ],
                      ),
                      const Spacer(),
                      IgnorePointer(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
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
                    ],
                  ),
                  const SizedBox(height: Spacing.s4),
                  Align(
                    alignment: Alignment.centerLeft,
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
                ],
              ),
            ),
          ),
      ],
    );
    return LakeMeasureFrame(tools: _tools, scene: scene);
  }
}
