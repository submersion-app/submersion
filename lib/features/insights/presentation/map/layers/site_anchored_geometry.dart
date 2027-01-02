import 'dart:math' as math;

import 'package:equatable/equatable.dart';
import 'package:flutter/widgets.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The layers of the Insights map drawn around a site rather than beside
/// it (issue #6412), by their ids in the catalogue.
const String kSeasonsLayerId = 'seasons';
const String kBuddiesLayerId = 'buddies';
const String kCurrentLayerId = 'current';
const String kWindLayerId = 'wind';

/// Inside to outside, which is also lowest draw order first.
const List<String> kSiteAnchoredLayerIds = [
  kSeasonsLayerId,
  kBuddiesLayerId,
  kCurrentLayerId,
  kWindLayerId,
];

/// How thick a ring is, and the gap between one band and the next.
const double kSiteRingThickness = 7;
const double kSiteRingGap = 2;

/// An arrow from its tail to its tip, and how far beside its bearing's ray
/// it rides: Current to the left of the way it points and Wind to the
/// right, always, so the two never stack and neither jumps when the other
/// is switched.
const double kSiteArrowLength = 16;
const double kSiteArrowLane = 5;

/// The nearest to a site its arrows start while Current and Wind are both
/// on. Their lanes keep them apart when they point the same way, but those
/// of neighboring bearings meet close to the site: nearer than this, one
/// arrow would be drawn across the other.
const double _sharedArrowStart = 22;

/// Room around the outermost band for outlines and arrow heads.
const double kSiteMarkPadding = 4;

/// The dot a ring is drawn round while the Sites layer is off.
const double kSiteCentreDotRadius = 3;

/// How close two sites get, in pixels, before they merge. Small enough that
/// sized bubbles, and one layer's ring around them, stay apart at regional
/// zoom.
const int _clusterRadius = 36;

/// The least of the same while two or more layers are drawn around each
/// site: their bands reach further out, and at the usual distance neighbors
/// would be drawn over each other.
const int _stackedClusterRadius = 80;

bool _isStacked(Set<String> on) =>
    kSiteAnchoredLayerIds.where(on.contains).length > 1;

/// How close two sites get before they merge, with the layers in [on] on
/// and [largestBubble] the radius of the largest single bubble, null while
/// the Sites layer draws none. The Sites layer and the marks around its
/// bubbles both ask this, so they always merge the same sites and a ring
/// stays on its bubble.
///
/// Two rings that overlap can each still be tapped elsewhere. An arrow is
/// small enough to lie wholly under a neighbor's arrow or bubble, out of
/// sight and out of reach, so with arrows beside either, two sites merge
/// once the marks of two of the largest would meet. The cluster plugin
/// knows one distance for every pair, so it has to be the largest's.
int siteClusterRadius(Set<String> on, {required double? largestBubble}) {
  final least = _isStacked(on) ? _stackedClusterRadius : _clusterRadius;
  final hasArrows = on.contains(kCurrentLayerId) || on.contains(kWindLayerId);
  if (!hasArrows || (!_isStacked(on) && largestBubble == null)) return least;
  final mark = siteBands(
    bubbleRadius: largestBubble ?? kSiteBubbleMinRadius,
    on: on,
  ).extent;
  return math.max(least, mark.ceil());
}

/// The closest a tap on sites merged at [clusterRadius] zooms, and so where
/// a tap starts opening them together instead. With sites merging sooner, a
/// tap has to come closer to part the same two.
double siteClosestZoom(int clusterRadius) => clusterRadius > _clusterRadius
    ? kInsightsClusterMaxZoom + 2
    : kInsightsClusterMaxZoom;

typedef SiteBand = ({double inner, double outer});

/// Where each layer's ink sits around a bubble. A band exists only while
/// its layer is on: with Seasons off, the Buddies ring hugs the bubble.
class SiteBands extends Equatable {
  const SiteBands({
    required this.bubble,
    required this.seasons,
    required this.buddies,
    required this.arrowStart,
    required this.outer,
  });

  final double bubble;
  final SiteBand? seasons;
  final SiteBand? buddies;

  /// Where an arrow's tail sits.
  final double arrowStart;

  /// The outermost ink.
  final double outer;

  /// The square a marker needs to hold every band.
  double get extent => 2 * (outer + kSiteMarkPadding);

  @override
  List<Object?> get props => [bubble, seasons, buddies, arrowStart, outer];
}

/// The bands around a bubble of [bubbleRadius] with the layers in [on].
SiteBands siteBands({required double bubbleRadius, required Set<String> on}) {
  var edge = bubbleRadius;
  SiteBand? ring(String layerId) {
    if (!on.contains(layerId)) return null;
    final inner = edge + kSiteRingGap;
    edge = inner + kSiteRingThickness;
    return (inner: inner, outer: edge);
  }

  final seasons = ring(kSeasonsLayerId);
  final buddies = ring(kBuddiesLayerId);
  final hasCurrent = on.contains(kCurrentLayerId);
  final hasWind = on.contains(kWindLayerId);
  final hasArrows = hasCurrent || hasWind;
  final beside = edge + kSiteRingGap;
  final arrowStart = hasCurrent && hasWind
      ? math.max(beside, _sharedArrowStart)
      : beside;
  return SiteBands(
    bubble: bubbleRadius,
    seasons: seasons,
    buddies: buddies,
    arrowStart: arrowStart,
    outer: hasArrows ? arrowStart + kSiteArrowLength : edge,
  );
}

/// One layer's ink in a site's mark: it paints itself and knows where it
/// can be tapped, so the shared mark needs to know nothing about it.
/// Equatable, so a mark repaints only when its data changed.
abstract class SiteMarkPart extends Equatable {
  const SiteMarkPart();

  String get layerId;

  /// [rotation] is the map's, in radians clockwise. A marker turns with the
  /// map, so an arrow drawn at its bearing turns by itself, and what must
  /// stay upright is drawn at minus the rotation. [outline] is the color a
  /// selected mark is outlined in, or null for the usual white.
  void paint(Canvas canvas, Offset centre, double rotation, Color? outline);

  /// Whether a tap at [fromCentre] lands on this ink.
  bool hits(Offset fromCentre, double rotation);
}

/// What a layer gives the shared mark.
abstract class SiteAnchoredSource {
  const SiteAnchoredSource();

  String get layerId;

  /// The layer's name, for the mark's screen reader label.
  String title(AppLocalizations l10n);

  /// The color of the centre dot while this layer's ink is the innermost.
  Color get hue;

  /// The sites this layer draws something at, as [watchPart] decides it.
  /// Known without a mark, because a merged mark's size is fixed before
  /// the mark is built.
  Provider<Set<String>> get drawn;

  /// The layer's part for [siteIds] (one site, or those of a merged mark),
  /// or null while it loads or has nothing to draw there. Called only while
  /// the layer is on, so a layer that is off watches nothing.
  SiteMarkPart? watchPart(WidgetRef ref, List<String> siteIds, SiteBands bands);
}
