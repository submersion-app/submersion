import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:submersion/features/media/presentation/helpers/face_box_geometry.dart';

/// How far a photo is zoomed in (1 shows it whole) and moved, as PhotoView
/// has it: moved by [position], then zoomed about the middle.
typedef PhotoZoom = ({double scale, Offset position});

/// Lays out labels over a photo inside its zoom (issues #4825, #5887): as
/// if the photo were drawn [zoom] times as large, then shrunk back, so
/// positions land where the zoom puts them and every label keeps its own
/// size on screen. [builder] gets the rect the photo is drawn in and the
/// line no label should reach below, the top of the [bottomInset] the
/// viewer's controls cover (null when there is none).
class PhotoLabelZoom extends StatelessWidget {
  const PhotoLabelZoom({
    super.key,
    required this.zoom,
    required this.imageSize,
    this.bottomInset = 0,
    required this.builder,
  });

  final ValueListenable<PhotoZoom> zoom;
  final Size imageSize;
  final double bottomInset;
  final Widget Function(BuildContext context, Rect picture, double? floor)
  builder;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<PhotoZoom>(
    valueListenable: zoom,
    builder: (context, zoomed, _) => LayoutBuilder(
      builder: (context, box) {
        final z = zoomed.scale > 0 ? zoomed.scale : 1.0;
        // The controls' edge on screen, in the zoomed layout's terms: a
        // point q there lands on screen at middle + move + q - middle * z.
        final middle = box.maxHeight / 2;
        final floor = bottomInset > 0
            ? middle * z +
                  (box.maxHeight - bottomInset) -
                  middle -
                  zoomed.position.dy
            : null;
        final large = box.biggest * z;
        return OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: large.width,
          maxWidth: large.width,
          minHeight: large.height,
          maxHeight: large.height,
          child: Transform.scale(
            scale: 1 / z,
            alignment: Alignment.topLeft,
            child: builder(
              context,
              containedImageRect(imageSize, large),
              floor,
            ),
          ),
        );
      },
    ),
  );
}
