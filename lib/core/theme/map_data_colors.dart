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

  /// The hues of the places layers (issue #6306). Dive centres, chambers,
  /// the wish list and sites not dived take one each.
  static const Color diveCentres = Color(0xFF00838F);
  static const Color chambers = Color(0xFF283593);
  static const Color wishList = Color(0xFF8D6E00);
  static const Color undived = Color(0xFF5F6368);

  /// An incident mark's tone steps with the worst severity at its site,
  /// light to dark. The lightest still stands out from the outline, which
  /// limits how far apart the tones can be, so severity is always also in
  /// the legend and the card.
  static const Color incidentsMinor = Color(0xFFEF5350);
  static const Color incidentsModerate = Color(0xFFC62828);
  static const Color incidentsSerious = Color(0xFF7F0000);

  /// A safety finding count's tone, light to dark with its worst severity.
  /// A muted neutral on purpose: findings are observations, not alarms.
  /// The count is written on the tone in small white text, so even the
  /// lightest keeps 4.5:1 against white.
  static const Color findingsInfo = Color(0xFF7D6B83);
  static const Color findingsCaution = Color(0xFF6B5B73);
  static const Color findingsSignificant = Color(0xFF453750);

  /// The month ring's tones (issue #6412), few dives to a site's busiest
  /// month. The lightest still stands out from the outline, so a month with
  /// one dive never looks like a month with none, which is an outline alone.
  static const List<Color> seasonsTones = [
    Color(0xFF4A8F89),
    Color(0xFF2F7F78),
    Color(0xFF1C635D),
    seasons,
  ];

  /// The hues of the layers drawn around a site (issue #6412). Buddies in
  /// the split ring take [categorical] colors; [buddies] is the ring of one
  /// picked buddy who has none.
  static const Color seasons = Color(0xFF0B4640);
  static const Color buddies = Color(0xFF5E35B1);
  static const Color current = Color(0xFF0277BD);
  static const Color wind = Color(0xFF546E7A);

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
    'diveCentres': diveCentres,
    'chambers': chambers,
    'wishList': wishList,
    'undived': undived,
    'incidentsMinor': incidentsMinor,
    'incidentsModerate': incidentsModerate,
    'incidentsSerious': incidentsSerious,
    'findingsInfo': findingsInfo,
    'findingsCaution': findingsCaution,
    'findingsSignificant': findingsSignificant,
    'seasons': seasons,
    'buddies': buddies,
    'current': current,
    'wind': wind,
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
