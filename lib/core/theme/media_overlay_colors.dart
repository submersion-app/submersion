import 'package:flutter/painting.dart';

/// Colours for marks drawn over a photo or video: the dots on the animals
/// and divers the models found, and the line from a name pill to its dot.
///
/// These are fixed and do not follow the theme's brightness, because the
/// picture under them does not either: a dot taken from the theme's surface
/// would turn dark in dark mode and vanish into dark water. A white fill
/// with a dark edge and a soft shadow keeps an edge on every picture, light
/// sand or dark blue.
abstract final class MediaOverlayColors {
  /// A dot's fill, and the line from a pill to its dot.
  static const Color dotFill = Color(0xFFFFFFFF);

  /// The ring round a dot, for light pictures.
  static const Color dotEdge = Color(0x8A000000);

  /// The shadow under a dot or a line, for dark pictures.
  static const Color shadow = Color(0x61000000);

  /// The glyph inside a dot that carries one (a diver's person icon).
  static const Color dotGlyph = Color(0xDD000000);
}
