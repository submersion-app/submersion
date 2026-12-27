import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/router/pushed_route.dart';
import 'package:submersion/features/dive_3d/presentation/scene_overlay.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_feature.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_marker_layer.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_site_marker.dart';
import 'package:submersion/features/site_scape/presentation/site_feature_glyph.dart';
import 'package:submersion/features/site_scape/presentation/site_feature_info_sheet.dart';

/// The markers a lake view draws with the overlays in [visible]: the points
/// set along [paths], the dive sites and a site's features. The site
/// [pickedSiteId] is there with the markers off too: the diver asked for it.
List<LakeMarker> lakeSceneMarkers({
  required Set<SceneOverlay> visible,
  required List<LakeOverlayPath> paths,
  required List<DiveSite> sites,
  required List<SiteFeature> features,
  required String? highlightedSiteId,
  String? pickedSiteId,
}) => [
  // First, so a name or a glyph is never hidden behind a dot.
  if (visible.contains(SceneOverlay.markers))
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
  for (final site in sites)
    if (visible.contains(SceneOverlay.markers) || site.id == pickedSiteId)
      if (site.location case final location?)
        LakeMarker(
          id: site.id,
          label: site.name,
          longitude: location.longitude,
          latitude: location.latitude,
          highlighted: site.id == highlightedSiteId,
        ),
  if (visible.contains(SceneOverlay.features))
    for (final feature in features)
      LakeMarker(
        id: feature.id,
        label: feature.name,
        longitude: feature.longitude,
        latitude: feature.latitude,
        depthMeters: feature.depthMeters,
        kind: LakeMarkerKind.feature,
      ),
];

/// Shows what is known about the feature [marker] stands for.
void openLakeFeature(
  BuildContext context,
  WidgetRef ref,
  LakeMarker marker,
  List<SiteFeature> features,
) {
  final feature = features.where((f) => f.id == marker.id).firstOrNull;
  if (feature == null) return;
  unawaited(showSiteFeatureInfoSheet(context, ref, feature));
}

/// One of [lakeSceneMarkers] on the screen.
class LakeSceneMarker extends ConsumerWidget {
  const LakeSceneMarker(
    this.marker, {
    super.key,
    required this.features,
    required this.opensHighlighted,
  });

  final LakeMarker marker;
  final List<SiteFeature> features;

  /// Whether a tap on the highlighted site opens it: not on its own page.
  final bool opensHighlighted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    switch (marker.kind) {
      case LakeMarkerKind.site:
        return LakeSiteMarker(
          label: marker.label,
          highlighted: marker.highlighted,
          onTap:
              marker.highlighted && !opensHighlighted || isAboveShell(context)
              ? null
              : () => context.push('/sites/${marker.id}'),
        );
      case LakeMarkerKind.feature:
        final feature = features.where((f) => f.id == marker.id).firstOrNull;
        return Semantics(
          button: true,
          label: marker.label,
          child: GestureDetector(
            onTap: () => openLakeFeature(context, ref, marker, features),
            child: SiteFeatureGlyph(
              typeName: feature?.typeName ?? '',
              size: LakeMarkerLayer.featureIconSize,
            ),
          ),
        );
      case LakeMarkerKind.pathMarker:
        // The colours a route's markers have on its 2D map.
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
