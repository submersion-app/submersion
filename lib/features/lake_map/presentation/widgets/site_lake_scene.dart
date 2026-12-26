import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/async_value_extensions.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_3d/application/site_seascape_providers.dart';
import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_feature.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_coverage.dart';
import 'package:submersion/features/lake_map/domain/terrain/lake_terrain_look.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_retry.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_marker_layer.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_attribution.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_legend.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_message.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_tile_activity.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_site_marker.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/site_scape/presentation/site_feature_glyph.dart';
import 'package:submersion/features/site_scape/presentation/site_feature_info_sheet.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A dive site in a pack lake, drawn by the lake renderer (issue #5327):
/// the lake's terrain around the site, the site's dive paths, the diver's
/// sites in the lake and the site's features, styled by the diver's
/// seascape appearance and the overlays switched on in [visible].
///
/// With [activePath] set, one dive's or route's path is drawn on its own
/// and a diver marker follows [scrub] along it. [onStatus] reports when the
/// device cannot draw the scene, so the host can fall back to the seascape.
class SiteLakeScene extends ConsumerStatefulWidget {
  const SiteLakeScene({
    super.key,
    required this.siteId,
    required this.water,
    required this.visible,
    required this.scrub,
    this.activePath,
    this.onStatus,
    this.insideScrollingPage = false,
  });

  final String siteId;
  final LakeWater water;
  final Set<SceneOverlay> visible;
  final ValueListenable<double> scrub;
  final SiteActivePathOverlayRequest? activePath;

  /// Told each new status, and the water the view reporting it was given:
  /// an older offline copy, or one a release has just replaced.
  final void Function(LakeViewStatus status, LakeWater drawn)? onStatus;

  /// See [LakeTerrainView.insideScrollingPage].
  final bool insideScrollingPage;

  /// How long the exaggeration has to rest before the terrain is rebuilt
  /// with it: every slider tick writes the setting, and each new value
  /// meshes the whole view again.
  static const Duration exaggerationSettle = Duration(milliseconds: 400);

  @override
  ConsumerState<SiteLakeScene> createState() => _SiteLakeSceneState();
}

class _SiteLakeSceneState extends ConsumerState<SiteLakeScene> {
  LakeViewStatus _status = LakeViewStatus.starting;

  /// The archive and level [_status] is about.
  String? _revision;
  double? _exaggeration;
  Timer? _settle;

  /// Whether the view is still bringing in tiles (issue #6036).
  final ValueNotifier<bool> _tilesLoading = ValueNotifier(false);

  @override
  void dispose() {
    _settle?.cancel();
    _tilesLoading.dispose();
    super.dispose();
  }

  /// The exaggeration the view is built with, following the setting once
  /// it rests.
  double _settledExaggeration(double wanted) {
    final current = _exaggeration;
    if (current == null) return _exaggeration = wanted;
    // Any new value restarts the wait; one back at the current value drops
    // the pending change.
    _settle?.cancel();
    _settle = null;
    if (current != wanted) {
      _settle = Timer(SiteLakeScene.exaggerationSettle, () {
        if (!mounted) return;
        setState(() {
          _exaggeration = wanted;
          // A new view starts for it; it reports only when it is ready.
          _status = LakeViewStatus.starting;
        });
      });
    }
    return current;
  }

  void _setStatus(LakeViewStatus status, LakeWater drawn) {
    if (_status == status) return;
    setState(() => _status = status);
    widget.onStatus?.call(status, drawn);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final request = (
      siteId: widget.siteId,
      isolatePaths: widget.activePath != null,
    );
    final overlayAsync = ref.watch(lakeSiteOverlayProvider(request));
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
            retryLakeSiteOverlay(ref, request, waterId: widget.water.id);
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
        (s) => s.seascapeVerticalExaggerationOverrides[widget.siteId],
      ),
    );
    final exaggeration = _settledExaggeration(lakeExaggerationOf(override));
    final look = LakeTerrainLook.from(
      appearance,
      contours: widget.visible.contains(SceneOverlay.contours),
      walls: widget.visible.contains(SceneOverlay.steepWalls),
      feet: feet,
    );
    final activeRequest = widget.activePath;
    final active = activeRequest == null
        ? null
        : ref.watch(lakeActivePathProvider(activeRequest)).value?.path;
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
    final staticMarkers = _markers(overlay, paths);
    final imagery = ref.watch(lakeImageryClientProvider);

    return Stack(
      fit: StackFit.expand,
      children: [
        ValueListenableBuilder<double>(
          valueListenable: widget.scrub,
          builder: (context, scrub, _) {
            final diver = active?.pointAt(scrub);
            return LakeTerrainView(
              key: ValueKey('siteLake_${water.id}_${revision}_$exaggeration'),
              water: read,
              readTile: (z, x, y) => repository.tile(read, z, x, y),
              rejectTile: (z, x, y) => repository.forget(read, z, x, y),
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
              showWater: true,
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
              onStatus: (status) => _setStatus(status, read),
              insideScrollingPage: widget.insideScrollingPage,
              markerBuilder: (context, marker) =>
                  _marker(context, marker, overlay.features),
              onFeatureTap: (marker) => _openFeature(marker, overlay.features),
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
                  IgnorePointer(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        LakeTileActivity(loading: _tilesLoading),
                        const SizedBox(width: Spacing.s8),
                        Flexible(
                          child: LakeMapLegend(
                            deepestMeters: look.legendDeepestMeters,
                            bands: look.rampBands,
                          ),
                        ),
                      ],
                    ),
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
  }

  List<LakeMarker> _markers(
    LakeSiteOverlay overlay,
    List<LakeOverlayPath> paths,
  ) => [
    // First, so a name or a glyph is never hidden behind a dot.
    if (widget.visible.contains(SceneOverlay.markers))
      for (final path in paths)
        for (final (i, marker) in path.markers.indexed)
          LakeMarker(
            id: '${path.id}#$i',
            label: marker.label,
            longitude: marker.point.longitude,
            latitude: marker.point.latitude,
            depthMeters: marker.point.depthMeters,
            kind: LakeMarkerKind.pathMarker,
          ),
    if (widget.visible.contains(SceneOverlay.markers))
      for (final site in overlay.sites)
        if (site.location case final location?)
          LakeMarker(
            id: site.id,
            label: site.name,
            longitude: location.longitude,
            latitude: location.latitude,
            highlighted: site.id == widget.siteId,
          ),
    if (widget.visible.contains(SceneOverlay.features))
      for (final feature in overlay.features)
        LakeMarker(
          id: feature.id,
          label: feature.name,
          longitude: feature.longitude,
          latitude: feature.latitude,
          depthMeters: feature.depthMeters,
          kind: LakeMarkerKind.feature,
        ),
  ];

  void _openFeature(LakeMarker marker, List<SiteFeature> features) {
    final feature = features.where((f) => f.id == marker.id).firstOrNull;
    if (feature == null) return;
    unawaited(showSiteFeatureInfoSheet(context, ref, feature));
  }

  Widget _marker(
    BuildContext context,
    LakeMarker marker,
    List<SiteFeature> features,
  ) {
    switch (marker.kind) {
      case LakeMarkerKind.site:
        return LakeSiteMarker(
          label: marker.label,
          highlighted: marker.highlighted,
          // The site itself is already open.
          onTap: marker.highlighted
              ? null
              : () => context.push('/sites/${marker.id}'),
        );
      case LakeMarkerKind.feature:
        final feature = features.where((f) => f.id == marker.id).firstOrNull;
        return Semantics(
          button: true,
          label: marker.label,
          child: GestureDetector(
            onTap: () => _openFeature(marker, features),
            child: SiteFeatureGlyph(
              typeName: feature?.typeName ?? '',
              size: LakeMarkerLayer.featureIconSize,
            ),
          ),
        );
      case LakeMarkerKind.pathMarker:
        // The colours a route's markers have on its 2D map.
        final scheme = Theme.of(context).colorScheme;
        return Semantics(
          label: marker.label,
          child: _Dot(
            key: ValueKey('lakePathMarker_${marker.id}'),
            size: 10,
            color: scheme.tertiary,
            edge: scheme.onTertiary,
          ),
        );
      case LakeMarkerKind.diver:
        final scheme = Theme.of(context).colorScheme;
        return _Dot(
          key: const ValueKey('lakeDiverMarker'),
          size: 14,
          color: scheme.error,
          edge: scheme.surface,
        );
    }
  }
}

/// A spot on a path: the diver's position while a dive is played back, or a
/// marker set along a route. Nothing to tap, so a touch passes through to
/// what lies under it.
class _Dot extends StatelessWidget {
  const _Dot({
    super.key,
    required this.size,
    required this.color,
    required this.edge,
  });

  final double size;
  final Color color;
  final Color edge;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Transform.translate(
      // The view puts a marker's bottom on its spot: half a dot down
      // centres the dot there.
      offset: Offset(0, size / 2),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: edge, width: 2),
        ),
      ),
    ),
  );
}
