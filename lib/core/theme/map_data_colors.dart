import 'package:flutter/painting.dart';

/// Colors for data drawn over map tiles on the Insights map: site bubbles
/// colored by a measure or a category.
///
/// Fixed, like `MapTrackColors`, because the tiles under them do not follow
/// the theme: street, topographic, satellite and nautical tiles look the
/// same in light and dark mode. Every fill is dark enough to stand out from
/// the white [outline] drawn around each bubble, and the outline in turn
/// separates the bubble from any tile, light or dark.
abstract final class MapDataColors {
  /// Five classes of a measure, low to high. Lightness falls steadily from
  /// the first step to the last, so the order reads for a diver who cannot
  /// tell the hues apart, and the ramp stays out of the blues of water.
  static const List<Color> sequential = [
    Color(0xFFE8590C),
    Color(0xFFC92A6B),
    Color(0xFF9C1C7F),
    Color(0xFF6A1B9A),
    Color(0xFF37126B),
  ];

  /// Up to seven category values, most common first.
  static const List<Color> categorical = [
    Color(0xFF1565C0),
    Color(0xFFC2410C),
    Color(0xFF2E7D32),
    Color(0xFFAD1457),
    Color(0xFF6A1B9A),
    Color(0xFF7C6A0A),
    Color(0xFF5D4037),
  ];

  /// A two-sided measure, many fewer to many more: purple for fewer,
  /// orange for more, khaki for no change. The ends are the darkest, so the
  /// strength reads without telling the hues apart, and the khaki middle
  /// stays apart from the [noData] grey.
  static const List<Color> diverging = [
    Color(0xFF3F2278),
    Color(0xFF7B63B5),
    Color(0xFF8F8550),
    Color(0xFFC25A12),
    Color(0xFF7A2E00),
  ];

  /// Category values past the seventh.
  static const Color other = Color(0xFF455A64);

  /// A site where no dive recorded the value being shown.
  static const Color noData = Color(0xFF8A8A8A);

  /// Every bubble when the map colors by nothing. The magenta of a plotted
  /// course, as `MapTrackColors.track` is.
  static const Color single = Color(0xFFD81B60);

  /// Drawn around every bubble.
  static const Color outline = Color(0xFFFFFFFF);

  /// The dive density heat map's colors, low to high, for its legend. These
  /// mirror the palette in `shaders/heatmap.frag`; change both together.
  static const List<Color> densityRamp = [
    Color(0xFF3B82F6),
    Color(0xFF06B6D4),
    Color(0xFF22C55E),
    Color(0xFFEAB308),
    Color(0xFFF97316),
    Color(0xFFEF4444),
  ];

  /// One hue per layer of the Insights map that draws its own marks (issue
  /// #6086). Each layer also has its own shape, so the hue is never the
  /// only way to tell two layers apart.
  static const Color entryExit = Color(0xFF00695C);
  static const Color records = Color(0xFFB45309);
  static const Color planned = Color(0xFF6D4C41);
  static const Color gpsTrack = Color(0xFF0D47A1);
  static const Color underwaterRoute = Color(0xFF6A1B9A);
  static const Color coverage = Color(0xFF8E24AA);
  static const Color trips = Color(0xFFC2410C);
  static const Color sightings = Color(0xFF2E7D32);
  static const Color photos = Color(0xFF37474F);

  /// The layer hues by name, for the checks that hold them apart.
  static const Map<String, Color> layerHues = {
    'entryExit': entryExit,
    'records': records,
    'planned': planned,
    'gpsTrack': gpsTrack,
    'underwaterRoute': underwaterRoute,
    'coverage': coverage,
    'trips': trips,
    'sightings': sightings,
    'photos': photos,
  };

  /// The color of class [index] of [classCount], spread across the ramp so
  /// that two classes take its two ends and one class its middle.
  static Color sequentialAt(int index, int classCount) {
    final last = sequential.length - 1;
    if (classCount <= 1) return sequential[last ~/ 2];
    final i = index.clamp(0, classCount - 1);
    return sequential[(i * last / (classCount - 1)).round()];
  }
}
