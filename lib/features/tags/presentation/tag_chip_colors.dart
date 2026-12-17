import 'package:flutter/material.dart';
import 'package:submersion/core/theme/legible_hue.dart';

/// The three colours a tag chip is painted with (issue #2269).
typedef TagChipColors = ({Color fill, Color border, Color label});

/// How much of the tag's colour the fill carries.
///
/// One value, not the 0.15 a dive row used and the 0.2 a detail card used:
/// two tints give a tag two display colours, and a swatch in Settings can
/// only tell the truth about one of them.
const double _fillTint = 0.15;

/// WCAG 2.1 AA for body text.
const double _minLabelContrast = 4.5;

/// The colours a tag chip paints for a tag whose stored colour is [seed].
///
/// A tag chip is a quiet tint of the diver's colour rather than a chip
/// flooded with it, which is how tags looked before #2255 and how they look
/// again. The difference is that the tint is resolved here, once, against the
/// theme's own surface and returned opaque.
///
/// That matters beyond tidiness. A translucent fill is not a colour but a
/// recipe whose result depends on whatever is painted behind it, so the same
/// tag used to come out four different colours across the app and a fifth on
/// a selected row, where the row's blue-grey bled through (issue #2254).
/// Resolving the tint here means a tag has exactly one display colour, which
/// is what lets the Settings swatches offer it.
///
/// [ColorScheme.surface] is a deliberate fixed reference, not an oversight:
/// a chip on a card sits on `surfaceContainerLow` or higher, and tinting
/// against whichever container the chip happens to be in would hand back a
/// different colour per surface, which is the bug this exists to prevent. The
/// chip is meant to read as a chip against its background rather than as a
/// wash of it, and the full-strength border carries the identity either way.
/// `course_status_colors.dart` names its own surface for the same reason, and
/// names the one its card actually uses because that card has only one home.
TagChipColors tagChipColors(BuildContext context, Color seed) =>
    tagChipColorsFor(
      seed: seed,
      surface: Theme.of(context).colorScheme.surface,
    );

/// [tagChipColors] without a [BuildContext], for callers that already hold
/// the scheme and for tests that need to name the surface they are checking.
TagChipColors tagChipColorsFor({required Color seed, required Color surface}) {
  final fill = Color.alphaBlend(seed.withValues(alpha: _fillTint), surface);
  return (fill: fill, border: seed, label: _labelOn(fill, seed));
}

/// The label colour for a chip filled with [fill] by a tag coloured [seed].
///
/// The pre-#2255 chips wrote the label in the raw [seed], which on its own
/// 15 per cent tint is about 1.7:1 for the pale end of the palette: legible
/// in theory, invisible in practice. #2255 answered that with black or white,
/// which reads but drops the tag's identity from the text. The seed instead
/// keeps its hue and saturation and gives up only lightness until it clears
/// AA; [legibleHueOn] holds the rule, which the buddy list's certification
/// chip shares (issue #5809).
Color _labelOn(Color fill, Color seed) =>
    legibleHueOn(seed, fill, minContrast: _minLabelContrast);

/// WCAG 2.1 contrast ratio between two opaque colours, from 1 (identical) to
/// 21 (black on white).
double tagContrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}
