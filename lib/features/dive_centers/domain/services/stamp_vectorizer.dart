import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'package:submersion/features/dive_centers/domain/services/stamp_threshold.dart';
import 'package:submersion/features/dive_centers/domain/services/stamp_tracer.dart';
import 'package:submersion/features/dive_centers/domain/value_objects/stamp_svg.dart';

/// The longest side a photo is traced at; a larger one is scaled down first.
const int stampMaxDimension = 1600;

/// How far, in pixels, an outline may stray from the traced border: tried
/// from finest to coarsest until the document fits [StampSvg.maxBytes]. The
/// finest keeps the ink's own ragged edge, which is what makes a stamp look
/// stamped; the corners are already cut, so it no longer keeps pixel steps.
const List<double> _tolerances = [0.6, 1.0, 1.5, 2.5, 4];

/// What turning a stamp photo into an SVG came to.
sealed class StampVectorOutcome {
  const StampVectorOutcome({this.paperLines = 0});

  /// How many lines printed on the paper the photo shows under the stamp,
  /// whether or not they were taken out. Counted for a failed trace too, so
  /// the diver can still choose what happens to them.
  final int paperLines;
}

/// A stamp, drawn in [StampSvg.inkColor], and the ink colour read from the
/// photo, which the diver may have overridden.
class StampVectorized extends StampVectorOutcome {
  const StampVectorized({
    required this.stamp,
    required this.detectedInk,
    super.paperLines,
  });

  final StampSvg stamp;
  final int detectedInk;
}

/// The photo shows no ink on paper.
class StampNoInk extends StampVectorOutcome {
  const StampNoInk({super.paperLines});
}

/// The stamp has too much detail to fit [StampSvg.maxBytes].
class StampTooComplex extends StampVectorOutcome {
  const StampTooComplex({super.paperLines});
}

/// The bytes are not an image this app can read.
class StampUnreadable extends StampVectorOutcome {
  const StampUnreadable();
}

/// [vectorizeStampSync] off the UI isolate.
Future<StampVectorOutcome> vectorizeStamp(
  Uint8List photo, {
  double inkAdjust = 0,
  int? inkOverride,
  bool removePaperLines = true,
}) => compute(_vectorizeRequest, (
  photo: photo,
  inkAdjust: inkAdjust,
  inkOverride: inkOverride,
  removePaperLines: removePaperLines,
));

StampVectorOutcome _vectorizeRequest(
  ({Uint8List photo, double inkAdjust, int? inkOverride, bool removePaperLines})
  r,
) => vectorizeStampSync(
  r.photo,
  inkAdjust: r.inkAdjust,
  inkOverride: r.inkOverride,
  removePaperLines: r.removePaperLines,
);

/// Turns a photo of a stamp into a one-colour SVG.
///
/// [inkAdjust] runs from -1 (lighter, less counts as ink) to 1 (bolder).
/// [inkOverride], an opaque ARGB value, replaces the ink colour read from
/// the photo. Lines printed on the paper under the stamp are left out
/// unless [removePaperLines] is off.
StampVectorOutcome vectorizeStampSync(
  Uint8List photo, {
  double inkAdjust = 0,
  int? inkOverride,
  bool removePaperLines = true,
}) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(photo);
  } catch (_) {
    decoded = null;
  }
  if (decoded == null) return const StampUnreadable();
  var image = img.bakeOrientation(decoded);
  final longest = math.max(image.width, image.height);
  if (longest > stampMaxDimension) {
    final scale = stampMaxDimension / longest;
    image = img.copyResize(
      image,
      // A photo only a pixel or so thin would round to none.
      width: math.max(1, (image.width * scale).round()),
      height: math.max(1, (image.height * scale).round()),
      interpolation: img.Interpolation.average,
    );
  }

  final found = readInk(
    image,
    inkAdjust: inkAdjust,
    removePaperLines: removePaperLines,
  );
  if (found == null) return const StampNoInk();
  final mask = found.mask;
  final detectedInk = found.colour;
  final ink = inkOverride ?? detectedInk;

  final rings = traceOutlines(mask);
  if (rings.isEmpty) return StampNoInk(paperLines: found.paperLines);

  var minX = mask.width, minY = mask.height, maxX = 0, maxY = 0;
  for (final ring in rings) {
    for (final (x, y) in ring) {
      minX = math.min(minX, x);
      minY = math.min(minY, y);
      maxX = math.max(maxX, x);
      maxY = math.max(maxY, y);
    }
  }
  final smooth = [for (final ring in rings) cutCorners(ring)];
  final margin = math.max(
    2,
    (0.02 * math.max(maxX - minX, maxY - minY)).round(),
  );
  final width = maxX - minX + 2 * margin, height = maxY - minY + 2 * margin;
  final fill = '#${(ink & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  for (final tolerance in _tolerances) {
    final d = ringsToPathData(
      [for (final ring in smooth) simplifySmoothRing(ring, tolerance)],
      offsetX: minX - margin,
      offsetY: minY - margin,
    );
    final source =
        '<svg xmlns="${StampSvg.svgNamespace}" viewBox="0 0 $width $height">'
        '<path d="$d" fill="$fill" fill-rule="evenodd"/></svg>';
    if (utf8.encode(source).length > StampSvg.maxBytes) continue;
    final stamp = StampSvg.parse(source);
    if (stamp != null) {
      return StampVectorized(
        stamp: stamp,
        detectedInk: detectedInk,
        paperLines: found.paperLines,
      );
    }
  }
  return StampTooComplex(paperLines: found.paperLines);
}
