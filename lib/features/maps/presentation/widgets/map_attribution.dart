import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/maps/domain/map_overlay_scope.dart';
import 'package:submersion/features/maps/presentation/providers/map_tile_providers.dart';

/// Visible attribution for the map's tile sources.
///
/// Rendered as a child of [FlutterMap] so that OpenStreetMap, OpenTopoMap,
/// Esri, OpenSeaMap and NOAA usage terms are met (each requires visible
/// attribution). Reacts to [mapAttributionsProvider] so the credits follow
/// the map style and the chart overlay switches. Pass the same [overlays]
/// the map's `SubmersionMapLayers` uses, so a thumbnail never credits a layer
/// it does not draw.
class MapAttribution extends ConsumerWidget {
  const MapAttribution({super.key, this.overlays = MapOverlayScope.all});

  final MapOverlayScope overlays;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final attributions = ref.watch(mapAttributionsProvider(overlays));
    return RichAttributionWidget(
      attributions: [for (final a in attributions) TextSourceAttribution(a)],
      showFlutterMapAttribution: false,
    );
  }
}
