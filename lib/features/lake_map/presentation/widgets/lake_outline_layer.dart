import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/theme/map_track_colors.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';

/// The lakes of the lake pack on a flutter_map map (issue #5327): from
/// [minZoom] on, each lake's surface is marked by its outline with a light
/// fill, and tapping it opens the lake's 3D lake map.
///
/// Draws nothing below [minZoom], where a lake is too small to tap and the
/// marks would only cover the map, and nothing without a lake pack.
class LakeOutlineLayer extends ConsumerStatefulWidget {
  const LakeOutlineLayer({super.key, this.onOpen});

  /// From this zoom on the lakes are marked: about where a large lake fills
  /// a good part of a phone screen.
  static const double minZoom = 10;

  /// Opens the lake map of a tapped lake; the default pushes its route.
  final void Function(BuildContext context, String waterId)? onOpen;

  @override
  ConsumerState<LakeOutlineLayer> createState() => _LakeOutlineLayerState();
}

class _LakeOutlineLayerState extends ConsumerState<LakeOutlineLayer> {
  final LayerHitNotifier<String> _hit = ValueNotifier(null);

  /// The polygons of the last locator, rebuilt only when it changes: the
  /// layer rebuilds on every camera move, and the outlines hold thousands of
  /// points. The first list draws the light halo, the second the lakes.
  ({
    LakeLocator locator,
    List<Polygon<String>> halo,
    List<Polygon<String>> lakes,
  })?
  _built;

  @override
  void dispose() {
    _hit.dispose();
    super.dispose();
  }

  ({List<Polygon<String>> halo, List<Polygon<String>> lakes}) _polygons(
    LakeLocator locator,
  ) {
    final built = _built;
    if (built != null && identical(built.locator, locator)) {
      return (halo: built.halo, lakes: built.lakes);
    }
    final halo = <Polygon<String>>[];
    final lakes = <Polygon<String>>[];
    for (final outline in locator.outlines) {
      for (final polygon in outline.polygons) {
        final points = [
          for (final p in polygon.outer) LatLng(p.latitude, p.longitude),
        ];
        final holes = [
          for (final hole in polygon.holes)
            [for (final p in hole) LatLng(p.latitude, p.longitude)],
        ];
        // Fixed colours: the map tiles under them do not follow the theme.
        halo.add(
          Polygon<String>(
            points: points,
            holePointsList: holes,
            borderColor: MapTrackColors.halo,
            borderStrokeWidth: 3.5,
          ),
        );
        lakes.add(
          Polygon<String>(
            points: points,
            holePointsList: holes,
            color: MapTrackColors.lakeOutline.withValues(alpha: 0.15),
            borderColor: MapTrackColors.lakeOutline,
            borderStrokeWidth: 1.5,
            hitValue: outline.waterId,
          ),
        );
      }
    }
    _built = (locator: locator, halo: halo, lakes: lakes);
    return (halo: halo, lakes: lakes);
  }

  @override
  Widget build(BuildContext context) {
    final locator = ref.watch(lakeLocatorProvider).value;
    final zoom = MapCamera.of(context).zoom;
    if (locator == null || zoom < LakeOutlineLayer.minZoom) {
      return const SizedBox.shrink();
    }
    final polygons = _polygons(locator);
    return Stack(
      children: [
        IgnorePointer(child: PolygonLayer<String>(polygons: polygons.halo)),
        _tappable(context, polygons.lakes),
      ],
    );
  }

  Widget _tappable(BuildContext context, List<Polygon<String>> polygons) {
    return MouseRegion(
      // Only over a lake: the rest of the map keeps its own cursor.
      hitTestBehavior: HitTestBehavior.deferToChild,
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        key: const ValueKey('lakeOutlineLayer'),
        onTap: () {
          final waterId = _hit.value?.hitValues.firstOrNull;
          if (waterId == null) return;
          final open = widget.onOpen;
          if (open != null) {
            open(context, waterId);
          } else {
            context.push('/sites/lakes/$waterId');
          }
        },
        child: PolygonLayer<String>(polygons: polygons, hitNotifier: _hit),
      ),
    );
  }
}
