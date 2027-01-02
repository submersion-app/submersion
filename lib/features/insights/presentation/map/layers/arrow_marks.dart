import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/features/insights/domain/map/map_arrow_records.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_arrow_painters.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_arrow_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The two layers that draw arrows around a site, and where they differ:
/// everything else about them is one rule (issue #6412).
enum ArrowLayerKind {
  current(
    layerId: kCurrentLayerId,
    style: SiteArrowStyle.current,
    color: MapDataColors.current,
  ),
  wind(
    layerId: kWindLayerId,
    style: SiteArrowStyle.wind,
    color: MapDataColors.wind,
  );

  const ArrowLayerKind({
    required this.layerId,
    required this.style,
    required this.color,
  });

  final String layerId;
  final SiteArrowStyle style;
  final Color color;

  String title(AppLocalizations l10n) => switch (this) {
    current => l10n.insights_map_layer_current,
    wind => l10n.insights_map_layer_wind,
  };

  /// The layer's data for the active diver only.
  Provider<AsyncValue<MapArrows>> get shown => switch (this) {
    current => mapCurrentsShownProvider,
    wind => mapWindsShownProvider,
  };

  /// The sites the layer draws a mark at.
  Provider<Set<String>> get drawn => switch (this) {
    current => mapCurrentsDrawnProvider,
    wind => mapWindsDrawnProvider,
  };

  FutureProvider<MapArrows> get source => switch (this) {
    current => mapCurrentsProvider,
    wind => mapWindsProvider,
  };

  /// The bearing an arrow for a stored [point] is drawn at. A current is
  /// logged as the way the water flows; a wind as where it comes from, so
  /// its arrow is turned to fly downwind.
  double bearingOf(CurrentDirection point) => switch (this) {
    current => compassBearing(point),
    wind => downwindBearing(compassBearing(point)),
  };

  /// The thickness of an arrow for [heading].
  int stepOf(MapHeadingTally heading) => switch (this) {
    current => strengthStep(typicalStrength(heading)),
    wind => windStep(meanSpeed(heading)),
  };
}

/// What the Current or the Wind layer draws around a site: up to two
/// arrows, or a round mark when nothing recorded there has a heading.
class ArrowSource extends SiteAnchoredSource {
  const ArrowSource(this.kind);

  final ArrowLayerKind kind;

  @override
  String get layerId => kind.layerId;

  @override
  String title(AppLocalizations l10n) => kind.title(l10n);

  @override
  Color get hue => kind.color;

  @override
  Provider<Set<String>> get drawn => kind.drawn;

  @override
  SiteMarkPart? watchPart(
    WidgetRef ref,
    List<String> siteIds,
    SiteBands bands,
  ) {
    final bySite = ref.watch(kind.shown).value?.bySite;
    if (bySite == null) return null;
    final tally = MapArrowTally.combine([
      for (final id in siteIds) ?bySite[id],
    ]);
    if (tally.hasRoundMark) {
      return RoundMarkPart(
        layerId: layerId,
        style: kind.style,
        color: kind.color,
        start: bands.arrowStart,
      );
    }
    final headings = arrowHeadings(tally);
    if (headings.isEmpty) return null;
    return ArrowsPart(
      layerId: layerId,
      style: kind.style,
      color: kind.color,
      arrows: [
        for (final point in headings)
          (
            bearing: kind.bearingOf(point),
            step: kind.stepOf(tally.headings[point]!),
          ),
      ],
      start: bands.arrowStart,
    );
  }
}
