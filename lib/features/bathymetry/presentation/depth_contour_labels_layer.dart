import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import 'package:submersion/features/bathymetry/domain/contour_label_path.dart';
import 'package:submersion/features/bathymetry/domain/contour_label_placement.dart';

/// Width of the halo stroked behind each label so it reads on any basemap.
const double _haloWidth = 3;

/// Depths written along the map's contour lines (issue #5356).
///
/// Drawn in screen space above the depth pictures, so the text stays one
/// readable size at every zoom and stays upright however the map is turned.
/// Lines are projected afresh each frame and placed by [placeContourLabels],
/// which keeps labels apart and writes the major depths first.
class DepthContourLabelsLayer extends StatelessWidget {
  const DepthContourLabelsLayer({super.key, required this.paths});

  final List<ContourLabelPath> paths;

  @override
  Widget build(BuildContext context) {
    if (paths.isEmpty) return const SizedBox.shrink();
    final camera = MapCamera.of(context);
    final theme = Theme.of(context);
    final style = theme.textTheme.labelSmall!.copyWith(
      color: theme.colorScheme.onSurface,
    );
    final textScaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);

    final sizes = <String, Size>{};
    Size measure(String text) => sizes.putIfAbsent(text, () {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: textScaler,
      )..layout();
      final size = painter.size;
      painter.dispose();
      return size;
    });

    final labels = placeContourLabels(
      lines: [
        for (final path in paths)
          (
            points: [
              for (final point in path.points)
                camera.latLngToScreenOffset(point),
            ],
            text: path.label,
            isMajor: path.isMajor,
          ),
      ],
      measure: measure,
      viewport: camera.nonRotatedSize,
    );

    return IgnorePointer(
      child: ExcludeSemantics(
        child: Stack(
          children: [
            for (final label in labels)
              Positioned(
                left: label.center.dx - measure(label.text).width / 2,
                top: label.center.dy - measure(label.text).height / 2,
                child: Transform.rotate(
                  angle: label.angle,
                  child: _HaloText(
                    text: label.text,
                    style: style,
                    halo: theme.colorScheme.surface,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _HaloText extends StatelessWidget {
  const _HaloText({
    required this.text,
    required this.style,
    required this.halo,
  });

  final String text;
  final TextStyle style;
  final Color halo;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Text(
        text,
        // A foreground paint replaces the style's colour in copyWith.
        style: style.copyWith(
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = _haloWidth
            ..strokeJoin = StrokeJoin.round
            ..color = halo,
        ),
      ),
      Text(text, style: style),
    ],
  );
}
