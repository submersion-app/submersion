import 'dart:math' as math;

import 'package:flutter/painting.dart';

import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/features/insights/domain/map/map_ring_records.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';

/// The line around a segment, and around one whose card is open.
const double _edge = 1.5;
const double _selectedEdge = 2;

/// How far short of its neighbors a month stops, in radians on each side.
const double _monthGap = 2 * math.pi / 180;

/// The shortest arc of the Buddies ring, along its middle. The white line
/// around an arc covers one shorter than the line is wide, and a buddy with
/// a few of a site's dives would look like one with none.
const double _shortestArc = 4;

/// A dive with no linked buddy, and the rest of a one-buddy ring: the
/// outline's white, thinned so the map shows through, with a hue edge that
/// keeps it visible on a pale tile.
const double _paleOpacity = 0.7;

const double _top = -math.pi / 2;

bool _inBand(Offset fromCentre, SiteBand band) {
  final distance = fromCentre.distance;
  // Half the gap either side, so two rings leave no dead line between them.
  return distance >= band.inner - kSiteRingGap / 2 &&
      distance <= band.outer + kSiteRingGap / 2;
}

/// The slice of [band] from [start], clockwise by [sweep] (radians).
Path _segment(Offset centre, SiteBand band, double start, double sweep) {
  final outer = Rect.fromCircle(center: centre, radius: band.outer);
  final inner = Rect.fromCircle(center: centre, radius: band.inner);
  // An arc of a whole turn has no ends to join, and arcTo draws nothing.
  if (sweep >= 2 * math.pi - 1e-6) {
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(outer)
      ..addOval(inner);
  }
  return Path()
    ..arcTo(outer, start, sweep, true)
    ..arcTo(inner, start + sweep, -sweep, false)
    ..close();
}

void _fill(Canvas canvas, Path path, Color color) =>
    canvas.drawPath(path, Paint()..color = color);

void _stroke(Canvas canvas, Path path, Color color, double width) =>
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width,
    );

void _pale(Canvas canvas, Path path) {
  _fill(canvas, path, MapDataColors.outline.withValues(alpha: _paleOpacity));
  _stroke(canvas, path, MapDataColors.buddies, 1);
}

/// The selection's color just outside both edges of [band], so the ring
/// keeps its full width.
void _select(Canvas canvas, Offset centre, SiteBand band, Color? outline) {
  if (outline == null) return;
  _stroke(
    canvas,
    _segment(
      centre,
      (
        inner: band.inner - _selectedEdge / 2,
        outer: band.outer + _selectedEdge / 2,
      ),
      0,
      2 * math.pi,
    ),
    outline,
    _selectedEdge,
  );
}

/// The Seasons ring: twelve segments, January first from the top of the
/// screen, clockwise. A month with no dives is an outline alone.
class MonthRingPart extends SiteMarkPart {
  const MonthRingPart({required this.months, required this.band});

  final List<int> months;
  final SiteBand band;

  @override
  String get layerId => kSeasonsLayerId;

  @override
  void paint(Canvas canvas, Offset centre, double rotation, Color? outline) {
    final busiest = months.fold(0, math.max);
    const turn = 2 * math.pi / 12;
    for (var m = 0; m < 12; m++) {
      final path = _segment(
        centre,
        band,
        _top - rotation + m * turn + _monthGap,
        turn - 2 * _monthGap,
      );
      final step = monthStep(months[m], busiest);
      if (step > 0) _fill(canvas, path, MapDataColors.seasonsTones[step - 1]);
      _stroke(canvas, path, MapDataColors.outline, _edge);
    }
    _select(canvas, centre, band, outline);
  }

  @override
  bool hits(Offset fromCentre, double rotation) => _inBand(fromCentre, band);

  @override
  List<Object?> get props => [months, band];
}

/// The Buddies ring: split by buddy, or one buddy's share of the dives.
/// Both read clockwise from the top of the screen.
class BuddyRingPart extends SiteMarkPart {
  const BuddyRingPart.split({
    required List<MapBuddyArc> this.arcs,
    required this.band,
  }) : share = null,
       color = null;

  const BuddyRingPart.share({
    required double this.share,
    required Color this.color,
    required this.band,
  }) : arcs = null;

  final List<MapBuddyArc>? arcs;
  final double? share;
  final Color? color;
  final SiteBand band;

  @override
  String get layerId => kBuddiesLayerId;

  /// The color of [arc], or null for the pale "no linked buddy" arc.
  static Color? colorOf(MapBuddyArc arc) => switch (arc.kind) {
    MapBuddyArcKind.buddy => MapDataColors.categorical[arc.colourIndex!],
    MapBuddyArcKind.others => MapDataColors.other,
    MapBuddyArcKind.noBuddy => null,
  };

  @override
  void paint(Canvas canvas, Offset centre, double rotation, Color? outline) {
    Path slice(double start, double sweep) => _segment(
      centre,
      band,
      _top - rotation + start * 2 * math.pi,
      sweep * 2 * math.pi,
    );
    void colored(Path path, Color fill) {
      _fill(canvas, path, fill);
      _stroke(canvas, path, MapDataColors.outline, _edge);
    }

    final least = _shortestArc / (math.pi * (band.inner + band.outer));
    if (share case final share?) {
      _pale(canvas, slice(0, 1));
      colored(slice(0, math.max(share, least)), color!);
    } else {
      final arcs = this.arcs!;
      final slices = ringSlices([for (final a in arcs) a.sweep], least);
      // The pale arc first, so its edge never covers a colored one's.
      for (final (i, arc) in arcs.indexed.toList().reversed) {
        final path = slice(slices[i].start, slices[i].sweep);
        if (colorOf(arc) case final fill?) {
          colored(path, fill);
        } else {
          _pale(canvas, path);
        }
      }
    }
    _select(canvas, centre, band, outline);
  }

  @override
  bool hits(Offset fromCentre, double rotation) => _inBand(fromCentre, band);

  @override
  List<Object?> get props => [arcs, share, color, band];
}

/// What a ring is drawn round while the Sites layer is off, so it is never
/// an empty hole.
class CentreDotPart extends SiteMarkPart {
  const CentreDotPart({required this.layerId, required this.color});

  @override
  final String layerId;
  final Color color;

  @override
  void paint(Canvas canvas, Offset centre, double rotation, Color? outline) {
    canvas
      ..drawCircle(
        centre,
        kSiteCentreDotRadius + _edge,
        Paint()..color = outline ?? MapDataColors.outline,
      )
      ..drawCircle(centre, kSiteCentreDotRadius, Paint()..color = color);
  }

  @override
  bool hits(Offset fromCentre, double rotation) => fromCentre.distance <= 8;

  @override
  List<Object?> get props => [layerId, color];
}
