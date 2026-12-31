import 'package:flutter/widgets.dart';

/// How far the crop screen zooms in.
const double profilePhotoMaxZoom = 5;

/// The square a starting frame is shown in, against the frame's longer side.
const double profilePhotoFrameMargin = 1.25;

/// Maps the square crop viewport back into source-image pixel coordinates.
///
/// The result is the part of the image inside the viewport, so it is square
/// only while the image covers the viewport.
///
/// The crop is computed as GEOMETRY rather than by rasterizing the widget
/// through a `RepaintBoundary`. Rasterizing would bake in the device pixel
/// ratio, cap the output at whatever the viewport happened to render, and be
/// almost untestable. A rectangle is a pure value: the same gesture yields the
/// same stored image on a 1x desktop window and a 3x phone, and this function
/// unit-tests with no widget tree at all.
///
/// [transform] is `TransformationController.value` from the InteractiveViewer.
/// [viewport] is the square crop window in logical pixels, [childSize] is the
/// image as laid out inside the viewer, and [sourceSize] is the decoded
/// image's pixel dimensions.
Rect cropRectInSourcePixels({
  required Matrix4 transform,
  required Size viewport,
  required Size childSize,
  required Size sourceSize,
}) {
  // Undo the viewer's transform to find which part of the child the viewport
  // is currently showing.
  final inverse = Matrix4.inverted(transform);
  final topLeft = MatrixUtils.transformPoint(inverse, Offset.zero);
  final bottomRight = MatrixUtils.transformPoint(
    inverse,
    Offset(viewport.width, viewport.height),
  );

  // Child (logical) pixels to source pixels. Each axis scales independently,
  // because a landscape image laid out at cover scale inside a square
  // viewport has different ratios horizontally and vertically.
  final scaleX = sourceSize.width / childSize.width;
  final scaleY = sourceSize.height / childSize.height;

  final rawLeft = topLeft.dx * scaleX;
  final rawTop = topLeft.dy * scaleY;
  final rawRight = bottomRight.dx * scaleX;
  final rawBottom = bottomRight.dy * scaleY;

  // Clamp into the image. For an image stored square, minScale is the cover
  // scale at the call site, so a gap is not normally representable. One that
  // is not may be zoomed out past that, and the blank around it is left out
  // here.
  final left = rawLeft.clamp(0.0, sourceSize.width);
  final top = rawTop.clamp(0.0, sourceSize.height);
  final right = rawRight.clamp(0.0, sourceSize.width);
  final bottom = rawBottom.clamp(0.0, sourceSize.height);

  // Never hand back a degenerate rect: the codec would crop to nothing.
  final width = (right - left).clamp(1.0, sourceSize.width);
  final height = (bottom - top).clamp(1.0, sourceSize.height);

  return Rect.fromLTWH(
    left.clamp(0.0, sourceSize.width - width),
    top.clamp(0.0, sourceSize.height - height),
    width,
    height,
  );
}

/// The view the crop screen opens on, as the InteractiveViewer transform.
///
/// [startFrame] is the part of the photo to open on, normalised 0 to 1
/// against the photo as it is seen: centred, with [profilePhotoFrameMargin]
/// around it, as near as the photo's edges and [profilePhotoMaxZoom] allow.
/// Without one the middle of the photo shows.
///
/// [childSize] is the photo laid out to cover [viewport], so the zoom never
/// goes under 1 and the square is always filled.
Matrix4 initialCropTransform({
  required Size viewport,
  required Size childSize,
  Rect? startFrame,
}) {
  final frame = startFrame == null
      ? Offset.zero & childSize
      : Rect.fromLTRB(
          startFrame.left * childSize.width,
          startFrame.top * childSize.height,
          startFrame.right * childSize.width,
          startFrame.bottom * childSize.height,
        );
  final scale = startFrame == null || frame.longestSide <= 0
      ? 1.0
      : (viewport.shortestSide / (frame.longestSide * profilePhotoFrameMargin))
            .clamp(1.0, profilePhotoMaxZoom);

  // The translation that centres the frame, kept where the photo's edges
  // stay outside the viewport.
  double shift(double centre, double view, double child) {
    final least = view - child * scale;
    return (view / 2 - centre * scale).clamp(least < 0 ? least : 0.0, 0.0);
  }

  return Matrix4.identity()
    ..translateByDouble(
      shift(frame.center.dx, viewport.width, childSize.width),
      shift(frame.center.dy, viewport.height, childSize.height),
      0,
      1,
    )
    ..scaleByDouble(scale, scale, 1, 1);
}
