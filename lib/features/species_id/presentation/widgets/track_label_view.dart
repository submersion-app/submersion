import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/media_overlay_colors.dart';
import 'package:submersion/features/species_id/domain/services/track_labels.dart';

/// Where one label's parts sit over the video: a dot on the animal, and,
/// for a named one, a pill above it joined by a thin line (issue #4675).
class TrackLabelGeometry {
  const TrackLabelGeometry({
    required this.dot,
    required this.pillCentre,
    required this.pillBelow,
  });

  /// The middle of the animal's box, on screen.
  final Offset dot;

  /// Where the pill is centred, on screen.
  final Offset pillCentre;

  /// The pill sits below the animal's dot: above the animal there was no
  /// room.
  final bool pillBelow;

  static const double pillHeight = 26;
  static const double gap = 10;

  /// [box] is the animal's box on screen; [video] the rect the video is
  /// drawn in. [floor], when given, is where the viewer's controls begin:
  /// no pill reaches below it (issue #4762).
  factory TrackLabelGeometry.of(Rect box, Rect video, {double? floor}) {
    final dot = box.center;
    final bottom = floor == null ? video.bottom : math.min(video.bottom, floor);
    final above = box.top - gap - pillHeight / 2;
    final roomAbove = above - pillHeight / 2 >= video.top;
    var centreY = roomAbove ? above : box.bottom + gap + pillHeight / 2;
    // A fish filling the frame's height has room neither above nor below,
    // and one near the controls has none below, or none at all: the pill
    // then sits just above whichever comes first, the video's bottom edge
    // or the controls.
    if (centreY + pillHeight / 2 > bottom) {
      centreY = bottom - pillHeight / 2;
    }
    return TrackLabelGeometry(
      dot: dot,
      pillCentre: Offset(dot.dx, centreY),
      pillBelow: centreY > dot.dy,
    );
  }
}

/// The plain dot on an animal; with [icon], the larger dot on a diver
/// (issue #5887), so the two cannot be taken for each other.
class TrackDot extends StatelessWidget {
  const TrackDot({super.key, this.icon});

  final IconData? icon;

  static const double size = 12;

  /// The diameter of a dot carrying an icon.
  static const double iconSize = 22;

  /// The icon inside such a dot: its diameter less the ring and a margin.
  static const double glyphSize = 14;

  @override
  Widget build(BuildContext context) {
    final side = icon == null ? size : iconSize;
    return Container(
      width: side,
      height: side,
      decoration: BoxDecoration(
        color: MediaOverlayColors.dotFill,
        shape: BoxShape.circle,
        border: Border.all(color: MediaOverlayColors.dotEdge, width: 2),
        boxShadow: const [
          BoxShadow(color: MediaOverlayColors.shadow, blurRadius: 3),
        ],
      ),
      child: icon == null
          ? null
          : Icon(icon, size: glyphSize, color: MediaOverlayColors.dotGlyph),
    );
  }
}

/// The thin line from a pill to its dot.
class TrackLine extends StatelessWidget {
  const TrackLine({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: 1.5,
    decoration: const BoxDecoration(
      color: MediaOverlayColors.dotFill,
      boxShadow: [BoxShadow(color: MediaOverlayColors.shadow, blurRadius: 2)],
    ),
  );
}

/// The rounded name pill: outlined for the app's name, filled for the
/// species the diver tagged.
class TrackPill extends StatelessWidget {
  const TrackPill({super.key, required this.name, required this.kind});

  final String name;
  final TrackLabelKind kind;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final filled = kind == TrackLabelKind.accepted;
    return Container(
      height: TrackLabelGeometry.pillHeight,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: filled ? scheme.primary : Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(TrackLabelGeometry.pillHeight / 2),
        border: Border.all(
          color: filled ? scheme.primary : Colors.white,
          width: 1.5,
        ),
      ),
      // As wide as the name, not the room the pill is given.
      child: Center(
        widthFactor: 1,
        child: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: filled ? scheme.onPrimary : Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// A [side]-square box around [centre], for a touch target.
Rect touchTarget(Offset centre, {double side = 44}) =>
    Rect.fromCenter(center: centre, width: side, height: side);

/// Puts a pill centred on [centre], moved in only as far as needed to stay
/// inside [picture], at most as wide as the picture.
class TrackPillLayout extends SingleChildLayoutDelegate {
  const TrackPillLayout({required this.centre, required this.picture});

  final Offset centre;
  final Rect picture;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(Size(picture.width, constraints.maxHeight));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = math.min(
      math.max(centre.dx - childSize.width / 2, picture.left),
      math.max(picture.left, picture.right - childSize.width),
    );
    return Offset(left, centre.dy - childSize.height / 2);
  }

  @override
  bool shouldRelayout(TrackPillLayout oldDelegate) =>
      centre != oldDelegate.centre || picture != oldDelegate.picture;
}

/// A named diver's label (issue #5887), drawn as a named animal's is: a
/// person marker on the diver at [onScreen], the [name] in a pill above it
/// (below, with no room above), joined by a thin line, all inside
/// [picture] and above [floor]. Takes no taps.
List<Widget> namedDiverLabelParts({
  required Rect onScreen,
  required Rect picture,
  double? floor,
  required String name,
  required Key markerKey,
}) {
  final at = TrackLabelGeometry.of(onScreen, picture, floor: floor);
  final pillEdge =
      at.pillCentre.dy +
      (at.pillBelow ? -1 : 1) * TrackLabelGeometry.pillHeight / 2;
  return [
    Positioned(
      left: at.dot.dx - 0.75,
      top: math.min(at.dot.dy, pillEdge),
      height: (at.dot.dy - pillEdge).abs(),
      child: const IgnorePointer(child: TrackLine()),
    ),
    Positioned.fromRect(
      key: markerKey,
      rect: Rect.fromCenter(
        center: at.dot,
        width: TrackDot.iconSize,
        height: TrackDot.iconSize,
      ),
      child: const IgnorePointer(child: TrackDot(icon: Icons.person)),
    ),
    Positioned.fill(
      child: CustomSingleChildLayout(
        delegate: TrackPillLayout(centre: at.pillCentre, picture: picture),
        child: IgnorePointer(
          child: Semantics(
            label: name,
            child: TrackPill(name: name, kind: TrackLabelKind.accepted),
          ),
        ),
      ),
    ),
  ];
}
