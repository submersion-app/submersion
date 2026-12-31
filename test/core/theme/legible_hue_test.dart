import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/contrast_ratio.dart';
import 'package:submersion/core/theme/legible_hue.dart';

void main() {
  const darkFill = Color(0xFF1A2E3A);
  const lightFill = Color(0xFFF2F5F7);

  test('returns a seed that already clears the threshold unchanged', () {
    const seed = Color(0xFF004990);
    expect(legibleHueOn(seed, lightFill, minContrast: 4.5), seed);
  });

  test('lightens a dark seed on a dark fill until it clears', () {
    const seed = Color(0xFF004990);
    final shown = legibleHueOn(seed, darkFill, minContrast: 4.5);
    expect(contrastRatio(shown, darkFill), greaterThanOrEqualTo(4.5));
    expect(shown.computeLuminance(), greaterThan(seed.computeLuminance()));
  });

  test('darkens a pale seed on a light fill until it clears', () {
    const seed = Color(0xFFFDE047);
    final shown = legibleHueOn(seed, lightFill, minContrast: 4.5);
    expect(contrastRatio(shown, lightFill), greaterThanOrEqualTo(4.5));
    expect(shown.computeLuminance(), lessThan(seed.computeLuminance()));
  });

  test('gives up lightness only, never hue or saturation', () {
    const seed = Color(0xFF1A237E);
    final before = HSLColor.fromColor(seed);
    final after = HSLColor.fromColor(
      legibleHueOn(seed, darkFill, minContrast: 4.5),
    );
    expect(after.hue, closeTo(before.hue, 1));
    expect(after.saturation, closeTo(before.saturation, 0.01));
  });

  test('moves away from the fill even when the seed is darker than it', () {
    // Near black on a dark fill: walking towards black would sink into it.
    const seed = Color(0xFF050505);
    final shown = legibleHueOn(seed, darkFill, minContrast: 4.5);
    expect(contrastRatio(shown, darkFill), greaterThanOrEqualTo(4.5));
  });

  test('paints opaque, so a seed stored without alpha cannot vanish', () {
    // A custom agency written as RGB only (0x004990) arrives fully
    // transparent; contrast ignores alpha, so the check alone would pass it.
    const seed = Color(0x00004990);
    final onLight = legibleHueOn(seed, lightFill, minContrast: 4.5);
    final onDark = legibleHueOn(seed, darkFill, minContrast: 4.5);
    expect(onLight.a, 1);
    expect(onDark.a, 1);
    expect(contrastRatio(onDark, darkFill), greaterThanOrEqualTo(4.5));
  });

  test('falls back to the full endpoint when no step short of it clears', () {
    // A mid grey near where black and white contrast equally: even 95 per
    // cent of the way to black reads at about 4.46:1, so only black itself
    // (about 4.6:1) clears.
    const fill = Color(0xFF767676);
    final shown = legibleHueOn(const Color(0xFF777777), fill, minContrast: 4.5);
    expect(shown, const Color(0xFF000000));
    expect(contrastRatio(shown, fill), greaterThanOrEqualTo(4.5));
  });

  test('honours a lower threshold by moving less', () {
    const seed = Color(0xFF004990);
    final at3 = legibleHueOn(seed, darkFill, minContrast: 3);
    final at45 = legibleHueOn(seed, darkFill, minContrast: 4.5);
    expect(contrastRatio(at3, darkFill), greaterThanOrEqualTo(3));
    expect(at3.computeLuminance(), lessThan(at45.computeLuminance()));
  });
}
