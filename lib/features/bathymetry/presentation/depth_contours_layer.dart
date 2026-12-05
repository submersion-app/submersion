import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/bathymetry/domain/depth_lattice.dart';
import 'package:submersion/features/bathymetry/presentation/bathymetry_overlay_image.dart';
import 'package:submersion/features/bathymetry/presentation/bathymetry_overlay_providers.dart';
import 'package:submersion/features/bathymetry/presentation/depth_contour_labels_layer.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

export 'package:submersion/features/bathymetry/domain/depth_lattice.dart'
    show kDepthMaxInFlight, kDepthMaxSquares, kDepthMinZoom;

/// How long the camera must rest before the layer asks for the squares of
/// the new view, so a pan or a fling does not fire a burst of requests at
/// the free bathymetry sources.
const Duration kDepthSettleDelay = Duration(milliseconds: 250);

/// The map's depth contours, following the view (issue #5356): the depth
/// ramp and contour lines of every bathymetry square under the camera from
/// zoom 12 in, each cut to its lattice tile so neighbours never double-tint,
/// with the depths written along the lines.
///
/// Squares load nearest the centre first and at most [kDepthMaxInFlight] at
/// a time; a square with no water or no data draws nothing. Placed inside
/// a `FlutterMap` by `SubmersionMapLayers`; draws nothing while the diver's
/// depth contours switch is off.
class DepthContoursLayer extends ConsumerStatefulWidget {
  const DepthContoursLayer({super.key});

  @override
  ConsumerState<DepthContoursLayer> createState() => _DepthContoursLayerState();
}

class _DepthContoursLayerState extends ConsumerState<DepthContoursLayer> {
  List<MapDepthSquare>? _squares;
  MapCamera? _shownFor;
  Timer? _settle;

  @override
  void dispose() {
    _settle?.cancel();
    super.dispose();
  }

  static List<MapDepthSquare> _squaresFor(MapCamera camera) =>
      depthSquaresForView(
        visible: camera.visibleBounds,
        center: camera.center,
        zoom: camera.zoom,
      );

  /// Shows the first view's squares at once, and a later view's once the
  /// camera has rested for [kDepthSettleDelay].
  void _follow(MapCamera camera) {
    final shown = _shownFor;
    if (shown == null) {
      _shownFor = camera;
      _squares = _squaresFor(camera);
      return;
    }
    if (shown.center == camera.center &&
        shown.zoom == camera.zoom &&
        shown.rotation == camera.rotation &&
        shown.nonRotatedSize == camera.nonRotatedSize) {
      return;
    }
    _settle?.cancel();
    _settle = Timer(kDepthSettleDelay, () {
      if (!mounted) return;
      setState(() {
        _shownFor = camera;
        _squares = _squaresFor(camera);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final on = ref.watch(
      settingsProvider.select((s) => s.seascapeAppearance.mapDepthOverlay),
    );
    if (!on) return const SizedBox.shrink();
    _follow(MapCamera.of(context));

    // Watch squares nearest first and stop at the fourth one still loading:
    // the rest are asked for as those finish, since each finish rebuilds
    // this layer.
    final loaded = <BathymetryOverlayData>[];
    var loading = 0;
    for (final square in _squares ?? const <MapDepthSquare>[]) {
      if (loading >= kDepthMaxInFlight) break;
      final value = ref.watch(mapDepthSquareProvider(square));
      final data = value.valueOrNull;
      if (data != null) {
        loaded.add(data);
      } else if (value.isLoading) {
        loading++;
      }
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        OverlayImageLayer(
          overlayImages: [
            for (final data in loaded)
              OverlayImage(
                bounds: data.bounds,
                imageProvider: MemoryImage(data.pngBytes),
              ),
          ],
        ),
        DepthContourLabelsLayer(
          paths: [for (final data in loaded) ...data.labelPaths],
        ),
      ],
    );
  }
}
