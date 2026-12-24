import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/spacing.dart';

/// The shapes the Insights map's record layers draw (issue #6086). Each
/// layer has its own, so two layers are never told apart by hue alone.
enum MapMarkShape { diamond, square, ring, triangleDown, triangleUp, glyph }

/// The outline around a mark, and around the selected one.
const double _outline = 2;
const double _selectedOutline = 4;

/// The height of a label's line of text at the default text size.
const double _labelLine = 16;

/// Where a mark's box sits relative to its position, as a flutter_map
/// marker alignment for a box of that size.
typedef MapMarkPlacement = Alignment Function(Size box);

/// Where each layer's marks sit around a position several layers share: a
/// site's coordinates, where its bubble, a records flag, a photo count, a
/// track that starts there, a planned ring, a sightings diamond and a
/// one-site trip's name can all belong. Stacked on the position, the top
/// one would hide the rest and take every tap, so each layer has a place:
///
/// ```
///            GPS track
///   photos   track   records flag
///           (site)
///   planned          sightings
///
///            trip name
/// ```
///
/// Every place starts [gap] clear of the position, which is the smallest
/// site bubble's radius, and grows outward, so a mark of any size keeps its
/// own tap target and the site keeps its centre.
abstract final class MapMarkSlot {
  /// Clear ground between the position and the marks around it.
  static const double gap = 6;

  /// How far from the position's axis the top row's outer marks start: half
  /// the box of the mark above the position, and a little.
  static const double _rowInset = 18;

  /// How far below the position a trip's name starts: clear of the marks
  /// below left and below right.
  static const double _nameDrop = 60;

  /// How far above the position the second row starts: clear of the mark
  /// directly above it (its box and the gap under it).
  static const double _secondRow = 44;

  /// The alignment that puts the centre of [box] at [centre] from the
  /// position. flutter_map places a marker's centre at half its size times
  /// its alignment, so an alignment past 1 moves it further out.
  static Alignment _at(Offset centre, Size box) =>
      Alignment(centre.dx / (box.width / 2), centre.dy / (box.height / 2));

  /// On the position itself: a GPS fix, a track's start.
  static Alignment own(Size box) => Alignment.center;

  /// Above the position: an underwater track anchored at a site.
  static Alignment routes(Size box) =>
      _at(Offset(0, -(gap + box.height / 2)), box);

  /// Above that: a GPS track that starts on a site. Most start elsewhere
  /// and sit on their own position; this is for the one that would share
  /// its point with the site's bubble at every zoom.
  static Alignment tracks(Size box) =>
      _at(Offset(0, -(_secondRow + box.height / 2)), box);

  /// Above left.
  static Alignment photos(Size box) =>
      _at(Offset(-(_rowInset + box.width / 2), -(gap + box.height / 2)), box);

  /// Above right.
  static Alignment records(Size box) =>
      _at(Offset(_rowInset + box.width / 2, -(gap + box.height / 2)), box);

  /// Below left.
  static Alignment planned(Size box) =>
      _at(Offset(-(gap + box.width / 2), gap + box.height / 2), box);

  /// Below right.
  static Alignment sightings(Size box) =>
      _at(Offset(gap + box.width / 2, gap + box.height / 2), box);

  /// Below, under the two lower marks.
  static Alignment trips(Size box) =>
      _at(Offset(0, _nameDrop + box.height / 2), box);
}

/// One point mark of a record layer: a shape in the layer's fixed hue with
/// the white outline every mark on this map carries, an optional count or
/// icon, and a ring when it is the selected one.
///
/// It fills the marker that holds it, so the whole marker is its tap
/// target; size the marker with [extentFor]. That target is the shape and
/// a little around it, not the app's usual minimum: marks crowd a site,
/// and a larger target each would cover the site's bubble and one another.
class MapMark extends StatelessWidget {
  const MapMark({
    super.key,
    required this.shape,
    required this.color,
    required this.semanticsLabel,
    this.size = 22,
    this.label,
    this.icon,
    this.selected = false,
    this.onTap,
  });

  final MapMarkShape shape;
  final Color color;
  final String semanticsLabel;

  /// The side of the square the shape is drawn in.
  final double size;

  /// A count: inside a square or a diamond, as a corner badge otherwise.
  final String? label;

  /// Drawn inside a [MapMarkShape.glyph].
  final IconData? icon;
  final bool selected;
  final VoidCallback? onTap;

  /// The side of the marker a mark of [size] needs: the shape, its outline
  /// when selected and a small margin, all of which takes the tap.
  static double extentFor(double size) => size + 2 * (_selectedOutline + 1);

  bool get _labelInside =>
      shape == MapMarkShape.square || shape == MapMarkShape.diamond;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final label = this.label;

    final drawn = CustomPaint(
      size: Size.square(size),
      painter: _MapMarkPainter(
        shape: shape,
        color: color,
        outline: selected ? scheme.primary : MapDataColors.outline,
        outlineWidth: selected ? _selectedOutline : _outline,
      ),
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: label != null && _labelInside
              ? FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Spacing.s2),
                    child: Text(
                      label,
                      maxLines: 1,
                      style: textTheme.labelSmall?.copyWith(
                        color: MapDataColors.outline,
                      ),
                    ),
                  ),
                )
              : icon != null
              ? Icon(icon, size: size * 0.6, color: MapDataColors.outline)
              : null,
        ),
      ),
    );

    final badge = label != null && !_labelInside
        ? Positioned(
            top: -Spacing.s8,
            // From the shape's corner outward, so a count of any length
            // covers that corner and no more: set from the right, "214"
            // reached back across a small shape and hid it.
            left: size - Spacing.s8,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: Spacing.s4,
                vertical: Spacing.s2,
              ),
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(Radii.pill),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Text(
                label,
                maxLines: 1,
                style: textTheme.labelSmall?.copyWith(color: scheme.onSurface),
              ),
            ),
          )
        : null;

    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: badge == null
              ? drawn
              : Stack(clipBehavior: Clip.none, children: [drawn, badge]),
        ),
      ),
    );
  }
}

class _MapMarkPainter extends CustomPainter {
  const _MapMarkPainter({
    required this.shape,
    required this.color,
    required this.outline,
    required this.outlineWidth,
  });

  final MapMarkShape shape;
  final Color color;
  final Color outline;
  final double outlineWidth;

  /// How many dashes a planned ring is cut into, and the share of each
  /// step that is drawn.
  static const int _dashes = 8;
  static const double _dashShare = 0.6;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final center = Offset(w / 2, h / 2);
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final edge = Paint()
      ..color = outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = outlineWidth
      ..strokeJoin = StrokeJoin.round;

    if (shape == MapMarkShape.ring) {
      // Hollow, because nothing has happened there yet: a light band the
      // dashes sit on, so the ring reads over light and dark tiles alike.
      final band = math.max(3.0, w * 0.16);
      final radius = (w - band) / 2 - outlineWidth / 2;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = outline
          ..style = PaintingStyle.stroke
          ..strokeWidth = band + outlineWidth,
      );
      final dash = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = band;
      const step = 2 * math.pi / _dashes;
      final rect = Rect.fromCircle(center: center, radius: radius);
      for (var i = 0; i < _dashes; i++) {
        canvas.drawArc(rect, i * step, step * _dashShare, false, dash);
      }
      return;
    }

    final inset = outlineWidth / 2;
    final Path path;
    switch (shape) {
      case MapMarkShape.diamond:
        path = Path()
          ..moveTo(w / 2, inset)
          ..lineTo(w - inset, h / 2)
          ..lineTo(w / 2, h - inset)
          ..lineTo(inset, h / 2)
          ..close();
      case MapMarkShape.square:
        path = Path()
          ..addRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(inset, inset, w - 2 * inset, h - 2 * inset),
              Radius.circular(w * 0.2),
            ),
          );
      case MapMarkShape.triangleDown:
        path = Path()
          ..moveTo(inset, inset)
          ..lineTo(w - inset, inset)
          ..lineTo(w / 2, h - inset)
          ..close();
      case MapMarkShape.triangleUp:
        path = Path()
          ..moveTo(w / 2, inset)
          ..lineTo(w - inset, h - inset)
          ..lineTo(inset, h - inset)
          ..close();
      case MapMarkShape.glyph:
        path = Path()
          ..addOval(Rect.fromLTWH(inset, inset, w - 2 * inset, h - 2 * inset));
      case MapMarkShape.ring:
        return;
    }
    canvas
      ..drawPath(path, fill)
      ..drawPath(path, edge);
  }

  @override
  bool shouldRepaint(_MapMarkPainter old) =>
      old.shape != shape ||
      old.color != color ||
      old.outline != outline ||
      old.outlineWidth != outlineWidth;
}

/// A text label on the map: a record's flag, a trip's name. One line, cut
/// with an ellipsis, in the layer's hue with the white outline.
///
/// The marker that holds it is [extent]; [alignment] is where the label
/// sits inside that box, so it can hug the position the marker is placed
/// beside (a flag above right of a site sits at the box's bottom left).
/// Only the label takes the tap, not the box it is laid out in.
class MapLabelMark extends StatelessWidget {
  const MapLabelMark({
    super.key,
    required this.text,
    required this.color,
    required this.semanticsLabel,
    this.alignment = Alignment.center,
    this.selected = false,
    this.onTap,
  });

  /// The marker box a label is laid out in at the default text size: as
  /// wide as a label may grow, and as tall as a selected one.
  static const Size extent = Size(176, 32);

  /// The marker box at the text size [scaler] gives: as tall as a selected
  /// label's line then needs, and wider by up to half. A fixed box would
  /// cut a diver's large text off half way down its line.
  static Size extentFor(TextScaler scaler) {
    final line = scaler.scale(_labelLine);
    return Size(
      extent.width * (line / _labelLine).clamp(1.0, 1.5),
      extent.height - _labelLine + line,
    );
  }

  final String text;
  final Color color;
  final String semanticsLabel;
  final Alignment alignment;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel,
      onTap: onTap,
      excludeSemantics: true,
      child: Align(
        alignment: alignment,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: Spacing.s8,
              vertical: Spacing.s4,
            ),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(Radii.r6),
              border: Border.all(
                color: selected ? scheme.primary : MapDataColors.outline,
                width: selected ? _selectedOutline : _outline,
              ),
            ),
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelMedium?.copyWith(
                color: MapDataColors.outline,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
