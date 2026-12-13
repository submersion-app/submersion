import 'dart:typed_data';

import 'package:flutter/material.dart';

/// The colour a signature's ink is drawn in on screen: the theme's text
/// colour, so it reads on the signature panel in light and dark themes alike
/// (issue #5656).
///
/// The capture pads draw in it too, so a signature looks the same while it
/// is being signed as it does once saved. The PNG itself is always stored
/// with black ink, because the PDF logbook prints it on white paper.
Color signatureInkColor(BuildContext context) =>
    Theme.of(context).colorScheme.onSurface;

/// A colour matrix that redraws a stored signature PNG as [ink] on a
/// transparent background.
///
/// Every pixel takes [ink]'s colour, and its opacity becomes how dark it was:
/// black ink stays opaque, a white background drops out, and anti-aliased
/// edges keep their partial coverage. That covers both shapes a signature is
/// stored in: a buddy's black ink on transparent, and an instructor's black
/// ink on a white box. Tinting every opaque pixel instead would fill the
/// instructor's white box with ink and hide the signature.
///
/// The matrix works on unpremultiplied channels with offsets on the 0 to 255
/// scale, as [ColorFilter.matrix] documents.
List<double> signatureInkMatrix(Color ink) {
  // Rec. 709 luma weights, the ones the CSS greyscale filter uses.
  const lumaR = 0.2126;
  const lumaG = 0.7152;
  const lumaB = 0.0722;
  final a = ink.a;
  return <double>[
    0, 0, 0, 0, ink.r * 255, //
    0, 0, 0, 0, ink.g * 255, //
    0, 0, 0, 0, ink.b * 255, //
    -lumaR * a, -lumaG * a, -lumaB * a, a, 0, //
  ];
}

/// A stored signature image, drawn in [signatureInkColor] whatever colour its
/// ink and background were saved in.
class SignatureInkImage extends StatelessWidget {
  final Uint8List bytes;
  final BoxFit fit;
  final ImageErrorWidgetBuilder? errorBuilder;

  const SignatureInkImage({
    super.key,
    required this.bytes,
    this.fit = BoxFit.contain,
    this.errorBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final filter = ColorFilter.matrix(
      signatureInkMatrix(signatureInkColor(context)),
    );
    return Image.memory(
      bytes,
      fit: fit,
      // Filtered per frame, not around the whole Image: an image that fails
      // to decode shows [errorBuilder]'s placeholder instead of any frame,
      // and that placeholder keeps its own colours.
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) =>
          ColorFiltered(colorFilter: filter, child: child),
      errorBuilder: errorBuilder,
    );
  }
}
