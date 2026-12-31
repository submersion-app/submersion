import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_photo_crop_mask.dart';

void main() {
  test('the circle mask draws a circle at any size', () {
    expect(ProfilePhotoCropMask.circle.shapeFor(300), isA<CircleBorder>());
  });

  test('the rounded square scales its corners with the viewport', () {
    const mask = ProfilePhotoCropMask.roundedSquare(cornerFraction: 0.16);

    // The same proportions as a 100 px logo with 16 px corners, whether the
    // viewport is a phone's 360 px or a desktop's 800 px.
    expect(
      mask.shapeFor(360),
      const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(57.6)),
      ),
    );
    expect(
      mask.shapeFor(800),
      const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(128)),
      ),
    );
  });

  test('a corner fraction outside a half side is refused', () {
    // Past half the side the corners meet and the outline stops being a
    // rounded square; negative corners make no outline at all.
    for (final fraction in [0.6, -0.1]) {
      expect(
        () => ProfilePhotoCropMask.roundedSquare(cornerFraction: fraction),
        throwsAssertionError,
        reason: 'corner fraction $fraction',
      );
    }
  });
}
