import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/theme/map_track_colors.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The lakes of the lake pack on a flutter_map map (issue #5327): from
/// [minZoom] on, each lake's surface is marked by its outline with a light
/// fill. Tapping a lake offers a button that opens its 3D lake map; the tap
/// itself still reaches the map, so tapping the water closes a selection as
/// before.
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

  /// The outlines of the last locator as map layers, rebuilt only when it
  /// changes: this layer rebuilds on every camera move, and the pack's
  /// outlines hold hundreds of thousands of points. The layers themselves are
  /// kept, not just their polygons: a [PolygonLayer] follows the camera on its
  /// own, but projects and simplifies every outline again for each new widget
  /// it is given.
  ({LakeLocator locator, Widget halo, Widget lakes})? _built;

  /// The button for a tapped lake sits below the row of controls the map
  /// pages lay over the top right corner, and clear of the buttons under it:
  /// both cover this layer.
  static const double _belowControls = 72;
  static const double _besideControls = 64;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The coverage fetches only when asked: on a fresh install that opened
    // no lake screen or terrain yet, nothing else would, and the lakes would
    // never be marked (review on #5739). Runs on every camera move, so a
    // failed fetch is tried again while the map stays open; it returns at
    // once when none is due. Not below the zoom that marks lakes, where the
    // map has no use for them.
    if (MapCamera.of(context).zoom >= LakeOutlineLayer.minZoom) {
      ref.read(lakeLocatorProvider.notifier).refreshIfDue();
    }
  }

  @override
  void dispose() {
    _hit.dispose();
    super.dispose();
  }

  ({LakeLocator locator, Widget halo, Widget lakes}) _layersOf(
    LakeLocator locator,
  ) {
    final built = _built;
    if (built != null && identical(built.locator, locator)) return built;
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
    return _built = (
      locator: locator,
      halo: IgnorePointer(child: PolygonLayer<String>(polygons: halo)),
      lakes: MouseRegion(
        // Only over a lake: the rest of the map keeps its own cursor.
        hitTestBehavior: HitTestBehavior.deferToChild,
        cursor: SystemMouseCursors.click,
        child: PolygonLayer<String>(polygons: lakes, hitNotifier: _hit),
      ),
    );
  }

  /// The lake the last tap landed on, offered as a button; null after a tap
  /// beside the lakes.
  ({String id, String name})? _picked;

  /// Where the current pointer went down, to tell a tap from a drag.
  Offset? _downAt;

  void _open(String waterId) {
    final open = widget.onOpen;
    if (open != null) {
      open(context, waterId);
    } else {
      context.push('/sites/lakes/$waterId');
    }
  }

  /// A tap anywhere on the map: on a lake it offers that lake, beside the
  /// lakes it takes the offer back. It only listens, so the map still gets
  /// the tap (closing a selection) and a drag still moves the map.
  void _onPointerUp(PointerUpEvent e, LakeLocator locator) {
    final down = _downAt;
    _downAt = null;
    if (down == null || (e.localPosition - down).distance > kTouchSlop) {
      return;
    }
    final waterId = _hit.value?.hitValues.firstOrNull;
    final outline = waterId == null ? null : locator.outlineOf(waterId);
    setState(() {
      _picked = outline == null
          ? null
          : (id: outline.waterId, name: outline.name);
    });
  }

  @override
  Widget build(BuildContext context) {
    final locator = ref.watch(lakeLocatorProvider).value;
    final zoom = MapCamera.of(context).zoom;
    if (locator == null || zoom < LakeOutlineLayer.minZoom) {
      _picked = null;
      return const SizedBox.shrink();
    }
    final layers = _layersOf(locator);
    final picked = _picked;
    return Listener(
      key: const ValueKey('lakeOutlineLayer'),
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => _downAt = e.localPosition,
      onPointerUp: (e) => _onPointerUp(e, locator),
      onPointerCancel: (_) => _downAt = null,
      child: Stack(
        children: [
          layers.halo,
          layers.lakes,
          if (picked != null)
            Align(
              alignment: Alignment.topCenter,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    _besideControls,
                    _belowControls,
                    _besideControls,
                    0,
                  ),
                  child: FilledButton.tonalIcon(
                    key: const ValueKey('lakeOutlineOpen'),
                    icon: const Icon(Icons.view_in_ar),
                    label: Text(
                      context.l10n.lakeMap_overlay_open(picked.name),
                      overflow: TextOverflow.ellipsis,
                    ),
                    onPressed: () => _open(picked.id),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
