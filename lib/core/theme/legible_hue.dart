import 'package:flutter/material.dart';
import 'package:submersion/core/theme/contrast_ratio.dart';

/// How finely the lightness is searched. Enough steps that a colour moves no
/// further than it has to.
const int _steps = 20;

/// [seed] drawn on [fill] at no less than [minContrast], keeping the seed's
/// hue and saturation and giving up only lightness.
///
/// For a colour that is data rather than a theme role (a tag's colour, a
/// certification agency's brand colour) and has to stay recognisable while
/// reading on both themes. A seed that already clears [minContrast] comes
/// back unchanged, so a brand colour is altered only where it would not read.
///
/// Working in HSL rather than blending towards a neutral matters: an RGB
/// blend compresses the channel spread, which cost saturated mid tones such
/// as `#A855F7` nearly half their saturation on the way down.
///
/// The direction is read off the fill alone, so one rule serves both themes:
/// the seed darkens on a pale fill and lightens on a dark one. Comparing the
/// seed with the fill instead fails at the ends of the range. A near-black
/// seed on a dark theme sits on a translucent tint of itself that comes out
/// LIGHTER than the seed, and walking towards black then sinks into the fill
/// at 1.1:1; a white seed on a light theme was white on white.
///
/// The result is guaranteed to clear [minContrast] only up to 4.5:1. Above
/// that, a mid-grey fill can defeat both black and white, and the walk would
/// end at an endpoint that still fails.
///
/// The result is always opaque. Contrast ignores alpha, so a translucent
/// seed would pass the check and still paint faint; a colour stored as RGB
/// alone (a custom agency's `0x004990`) would paint nothing at all.
Color legibleHueOn(Color seed, Color fill, {required double minContrast}) {
  assert(
    minContrast <= 4.5,
    'legibleHueOn can only guarantee contrast up to 4.5:1',
  );
  final opaque = seed.withValues(alpha: 1);
  if (contrastRatio(opaque, fill) >= minContrast) return opaque;

  final hsl = HSLColor.fromColor(opaque);

  // Whichever end of the lightness range has room against this fill. Black
  // clears AA for any fill above about 0.175 luminance and white for any
  // below about 0.183, so the two ranges overlap: some end always works,
  // whatever the fill, and the walk below always terminates.
  final endpoint =
      contrastRatio(Colors.black, fill) >= contrastRatio(Colors.white, fill)
      ? 0.0
      : 1.0;

  for (var step = 1; step < _steps; step++) {
    final t = step / _steps;
    final candidate = hsl
        .withLightness(hsl.lightness + (endpoint - hsl.lightness) * t)
        .toColor();
    if (contrastRatio(candidate, fill) >= minContrast) return candidate;
  }
  return hsl.withLightness(endpoint).toColor();
}
