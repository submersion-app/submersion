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
import 'package:submersion/features/lake_map/domain/terrain/lake_terrain_look.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_retry.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_marker_layer.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_terrain_view.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_attribution.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_legend.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_map_message.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_path_mark_dot.dart';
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
  final ValueChanged<LakeViewStatus>? onStatus;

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
  double? _exaggeration;
  Timer? _settle;

  /// Bumped by the retry after a terrain that failed to load: part of the
  /// view's key, so the view starts over.
  int _attempt = 0;

  void _retry() => setState(() {
    _attempt++;
    _status = LakeViewStatus.starting;
  });

  @override
  void dispose() {
    _settle?.cancel();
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

  void _setStatus(LakeViewStatus status) {
    if (_status == status) return;
    setState(() => _status = status);
    widget.onStatus?.call(status);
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
          // Reload only what failed, down to its source (as the lake map
          // page does): the repository waits on the cache and the offline
          // store, so reloading it alone brings their error back, and
          // reloading it for an overlay error would close the readers other
          // views still use.
          if (overlayAsync.hasError) {
            retryLakeSiteOverlay(ref, request, waterId: widget.water.id);
          }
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
    // release. Waited for: a view started on the release would read it over
    // the network first, and offline give the lake up before the copy is
    // known.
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
    final exaggeration = _settledExaggeration(override ?? 1.0);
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
    final manifest = ref.watch(lakeScreenManifestProvider).value;
    final water = widget.water;
    final read = copy.value ?? water;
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
              key: ValueKey(
                'siteLake_${water.id}_${read.asset.sha256}_${exaggeration}_'
                '$_attempt',
              ),
              water: read,
              readTile: (z, x, y) => repository.tile(read, z, x, y),
              rejectTile: (z, x, y) => repository.forget(read, z, x, y),
              pool: ref.read(lakeMeshPoolProvider.future),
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
              onStatus: _setStatus,
              insideScrollingPage: widget.insideScrollingPage,
              markerBuilder: (context, marker) =>
                  _marker(context, marker, overlay.features),
            );
          },
        ),
        if (_status == LakeViewStatus.starting)
          const Center(child: CircularProgressIndicator()),
        // Over the blank scene, which keeps retrying underneath and takes
        // the message away when a tile arrives.
        if (_status == LakeViewStatus.failed)
          LakeMapMessage(
            text: l10n.lakeMap_error_load,
            onRetry: _retry,
            opaque: true,
          ),
        if (_status == LakeViewStatus.ready) ...[
          // One row, so a long credit wraps beside the legend instead of
          // running under it or off a narrow pane.
          Positioned(
            left: Spacing.s8,
            right: Spacing.s8,
            bottom: Spacing.s8,
            child: Row(
              textDirection: TextDirection.ltr,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: LakeMapAttribution(
                      sources: manifest == null
                          ? const <LakeSource>[]
                          : lakeSourcesOf(manifest, water),
                      imageryCredit: look.wantsImagery
                          ? imagery?.attribution
                          : null,
                    ),
                  ),
                ),
                const SizedBox(width: Spacing.s8),
                LakeMapLegend(
                  deepestMeters: look.legendDeepestMeters,
                  bands: look.rampBands,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  List<LakeMarker> _markers(
    LakeSiteOverlay overlay,
    List<LakeOverlayPath> paths,
  ) => [
    if (widget.visible.contains(SceneOverlay.markers)) ...[
      for (final path in paths)
        for (final (i, mark) in path.marks.indexed)
          LakeMarker(
            id: 'mark_${path.id}_$i',
            label: mark.label,
            longitude: mark.point.longitude,
            latitude: mark.point.latitude,
            depthMeters: mark.point.depthMeters,
            kind: LakeMarkerKind.pathMark,
          ),
      for (final site in overlay.sites)
        if (site.location case final location?)
          LakeMarker(
            id: site.id,
            label: site.name,
            longitude: location.longitude,
            latitude: location.latitude,
            highlighted: site.id == widget.siteId,
          ),
    ],
    if (widget.visible.contains(SceneOverlay.features))
      for (final feature in overlay.features)
        LakeMarker(
          id: feature.id,
          label: feature.name,
          longitude: feature.longitude,
          latitude: feature.latitude,
          depthMeters: feature.depthMeters ?? 0,
          kind: LakeMarkerKind.feature,
        ),
  ];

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
            onTap: feature == null
                ? null
                : () => showSiteFeatureInfoSheet(context, ref, feature),
            child: SiteFeatureGlyph(
              typeName: feature?.typeName ?? '',
              size: 16,
            ),
          ),
        );
      case LakeMarkerKind.pathMark:
        return LakePathMarkDot(label: marker.label);
      case LakeMarkerKind.diver:
        return const _DiverDot();
    }
  }
}

/// The diver's position while a dive is played back.
class _DiverDot extends StatelessWidget {
  const _DiverDot();

  static const double _size = 14;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Transform.translate(
      // The view puts a marker's bottom on its spot: half a dot down
      // centres the dot there.
      offset: const Offset(0, _size / 2),
      child: Container(
        key: const ValueKey('lakeDiverMarker'),
        width: _size,
        height: _size,
        decoration: BoxDecoration(
          color: scheme.error,
          shape: BoxShape.circle,
          border: Border.all(color: scheme.surface, width: 2),
        ),
      ),
    );
  }
}
