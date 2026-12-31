import 'package:flutter/material.dart';

/// The outline the profile photo crop dialog clips its viewport to.
///
/// The dialog always stores the whole square, so the mask only decides what
/// the diver sees while cropping. It should match the shape the image is
/// drawn in afterwards: a circle for a buddy or the diver profile, a rounded
/// square for a dive centre logo (#5813). A circle over a logo that is later
/// drawn with nearly square corners hides exactly the parts (a web address
/// along the bottom, a name across the full width) the diver needs to place.
@immutable
class ProfilePhotoCropMask {
  const ProfilePhotoCropMask._(this.cornerFraction);

  /// A square whose corners round over [cornerFraction] of its side.
  ///
  /// A fraction rather than a radius, so the dialog keeps the proportions of
  /// the place the image is shown whatever size the dialog itself is drawn
  /// at: a logo field 100 px wide with 16 px corners is 0.16.
  const ProfilePhotoCropMask.roundedSquare({required double cornerFraction})
    : assert(
        cornerFraction >= 0 && cornerFraction <= 0.5,
        'Corners past half the side meet and stop being a rounded square',
      ),
      cornerFraction = cornerFraction;

  /// The circle inscribed in the stored square.
  static const circle = ProfilePhotoCropMask._(null);

  /// Corner radius as a share of the side, or null for [circle].
  final double? cornerFraction;

  /// The outline for a viewport [side] pixels wide.
  ShapeBorder shapeFor(double side) {
    final fraction = cornerFraction;
    if (fraction == null) return const CircleBorder();
    return RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(side * fraction)),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ProfilePhotoCropMask && other.cornerFraction == cornerFraction;

  @override
  int get hashCode => cornerFraction.hashCode;
}
