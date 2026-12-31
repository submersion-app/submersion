import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:submersion/core/services/images/profile_photo_codec.dart';
import 'package:submersion/core/services/images/transparent_backing.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/app_bar_tab_metrics.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_photo_crop_geometry.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_photo_crop_mask.dart';

/// The backing drawn behind a photo with transparency, present only when one
/// is.
@visibleForTesting
const profilePhotoCropBackingKey = ValueKey('profile-photo-crop-backing');

/// The clip that draws the crop viewport in its [ProfilePhotoCropMask].
@visibleForTesting
const profilePhotoCropMaskKey = ValueKey('profile-photo-crop-mask');

/// Longest edge of the thumbnail the crop dialog chooses a backing from.
const _thumbnailEdge = 128;

/// The target size that fits a [width] x [height] source inside a 128 pixel
/// box on both axes, never upscaled.
///
/// Both dimensions are bounded. Setting only the width would let a tall,
/// narrow source (100 x 100,000) scale UP to about 128 x 128,000, and reading
/// that back would allocate the very megabytes the thumbnail exists to avoid.
@visibleForTesting
({int width, int height}) profilePhotoThumbnailSize(int width, int height) {
  final longest = width > height ? width : height;
  final scale = longest > _thumbnailEdge ? _thumbnailEdge / longest : 1.0;
  return (
    width: (width * scale).round().clamp(1, _thumbnailEdge),
    height: (height * scale).round().clamp(1, _thumbnailEdge),
  );
}

/// Shows the pan and zoom crop surface and returns the JPEG encoded to
/// [spec] (512x512 for an avatar), or null if the user cancelled.
///
/// [mask] is the outline the viewport is drawn in: the shape the image is
/// shown in afterwards, so the diver sees while cropping what will show.
///
/// The photo always covers the viewport when [spec] stores a square. For any
/// other [spec] the diver can also zoom out until the whole photo shows, and
/// what is stored is the part of the photo in view, in its own shape.
///
/// [startFrame] is the part of the photo to open on, normalised 0 to 1
/// against the photo as it is seen (a tagged person); its middle without one.
///
/// A full-screen dialog rather than a bottom sheet: a crop wants maximum area,
/// and `showModalBottomSheet(isScrollControlled: true)` removes the height
/// ceiling entirely, which puts a drag handle inside Android's notification
/// shade zone (issue #1188). Popping happens from inside this builder's own
/// context, which addresses the root navigator that `showDialog` already
/// defaults to, so this is not the pattern that blanked master-detail in
/// PR #1312.
Future<Uint8List?> showProfilePhotoCropDialog({
  required BuildContext context,
  required Uint8List sourceBytes,
  String? declaredName,
  ProfilePhotoCropMask mask = ProfilePhotoCropMask.circle,
  ImageEncodeSpec spec = ImageEncodeSpec.avatar,
  Rect? startFrame,
}) {
  return showDialog<Uint8List?>(
    context: context,
    builder: (dialogContext) => _ProfilePhotoCropDialog(
      sourceBytes: sourceBytes,
      declaredName: declaredName,
      mask: mask,
      spec: spec,
      startFrame: startFrame,
    ),
  );
}

class _ProfilePhotoCropDialog extends StatefulWidget {
  const _ProfilePhotoCropDialog({
    required this.sourceBytes,
    required this.mask,
    required this.spec,
    this.declaredName,
    this.startFrame,
  });

  final Uint8List sourceBytes;
  final String? declaredName;
  final ProfilePhotoCropMask mask;
  final ImageEncodeSpec spec;
  final Rect? startFrame;

  @override
  State<_ProfilePhotoCropDialog> createState() =>
      _ProfilePhotoCropDialogState();
}

class _ProfilePhotoCropDialogState extends State<_ProfilePhotoCropDialog> {
  final TransformationController _controller = TransformationController();
  ui.Image? _decoded;

  /// What a source with transparency is previewed and stored on, or null for
  /// an opaque one. Chosen once per source, so panning never changes it.
  Color? _backing;

  /// Whether the thumbnail analysis succeeded. When it did, its answer decides
  /// the stored backing, including "opaque, no backing"; only when it failed
  /// does the codec choose on its own.
  bool _backingAnalysed = false;
  bool _busy = false;
  bool _centered = false;
  bool _decodeFailed = false;

  /// The square viewport and the photo laid out under it, as last measured.
  /// Save maps the view back to source pixels with the same numbers the
  /// screen was drawn with.
  ({Size viewport, Size childSize})? _layout;

  /// The side the viewer's pan was last expressed at. Kept across a window
  /// too short for any square, so the pan still rescales when room returns.
  double? _panSide;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  Future<void> _decode() async {
    // instantiateImageCodec THROWS on bytes it cannot read, and a picked file
    // is not guaranteed to be a valid image: a corrupt file, or a contact
    // photo in a format the engine does not decode. Unhandled, the exception
    // escapes into the zone and leaves this dialog on its spinner forever
    // with no way out but Cancel.
    //
    // The backing analysis decodes its own thumbnail, so it starts now and
    // runs alongside the full decode rather than after it. It never throws,
    // so leaving it unawaited on the failure path below is safe.
    final pendingAnalysis = _chooseBacking();
    final ui.FrameInfo frame;
    try {
      // The codec holds native decode resources separate from the frame's
      // image, so it needs disposing even on the happy path or repeated opens
      // of this dialog leak. Same try/finally shape as
      // terrain_imagery_service.dart.
      final codec = await ui.instantiateImageCodec(widget.sourceBytes);
      try {
        frame = await codec.getNextFrame();
      } finally {
        codec.dispose();
      }
    } on Object {
      if (mounted) setState(() => _decodeFailed = true);
      return;
    }
    // Awaited before the first frame shows the photo, so a transparent logo
    // never flashes over the bare dialog background and then jumps onto its
    // backing.
    final analysis = await pendingAnalysis;
    if (!mounted) {
      frame.image.dispose();
      return;
    }
    setState(() {
      _decoded = frame.image;
      // Without a contrast backing, transparency is always light: a stamp's
      // paper, never the dark backing a white logo gets.
      _backing = widget.spec.contrastBacking || analysis.backing == null
          ? analysis.backing
          : lightAvatarBacking;
      _backingAnalysed = analysis.ok;
    });
  }

  /// Picks the backing from a small thumbnail of the source.
  ///
  /// Colour statistics need few pixels, and reading back the full-size frame
  /// would copy tens of megabytes for a phone photo. A failure reports
  /// `ok: false`, which leaves the codec to choose on its own at save time.
  Future<({bool ok, Color? backing})> _chooseBacking() async {
    try {
      // instantiateImageCodecWithSize hands the callback the source's own
      // size, so both target dimensions can be bounded, and it disposes the
      // buffer itself. Not ImageDescriptor directly: on the web its width and
      // height throw UnsupportedError for an encoded image, which failed
      // every analysis there and left the preview without its backing.
      final buffer = await ui.ImmutableBuffer.fromUint8List(widget.sourceBytes);
      final codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (intrinsicWidth, intrinsicHeight) {
          final size = profilePhotoThumbnailSize(
            intrinsicWidth,
            intrinsicHeight,
          );
          return ui.TargetImageSize(width: size.width, height: size.height);
        },
      );
      final ui.Image thumbnail;
      try {
        thumbnail = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
      try {
        final data = await thumbnail.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        if (data == null) return (ok: false, backing: null);
        return (
          ok: true,
          backing: backingForRgba(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            thumbnail.width,
            thumbnail.height,
          ),
        );
      } finally {
        thumbnail.dispose();
      }
    } on Object {
      return (ok: false, backing: null);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _decoded?.dispose();
    super.dispose();
  }

  /// Opens the view on the starting frame, or the middle of the photo.
  ///
  /// With `constrained: false` the child is anchored at the viewer's origin,
  /// so an identity transform shows the TOP-LEFT of an image that is larger
  /// than the square viewport. For a landscape photo that means the left edge,
  /// which forces the user to pan before every save and disagrees with the
  /// codec, whose no-rect default is the largest CENTRED square.
  void _centerOnce(Size viewport, Size childSize) {
    if (_centered) return;
    _centered = true;
    final initial = initialCropTransform(
      viewport: viewport,
      childSize: childSize,
      startFrame: widget.startFrame,
    );
    // Deferred: the controller is a ValueNotifier, so assigning during build
    // would notify the viewer mid-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.value = initial;
    });
  }

  /// Scales the pan to a new square [side], so resizing the window keeps
  /// the part of the photo the diver framed.
  ///
  /// The child is laid out at a size proportional to the side, but the
  /// viewer's translation is in logical pixels: left alone, a larger square
  /// would show a part nearer the photo's top-left corner. Zoom is a ratio of
  /// the two and needs no change.
  void _keepFramingAcrossResize(double side) {
    final previous = _panSide;
    _panSide = side;
    if (previous == null || previous == side) return;
    final ratio = side / previous;
    // Deferred like the first centring: the controller notifies the viewer.
    // Each pending resize scales by its own step, so several laid out before
    // the next frame compose to the whole change.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final value = _controller.value.clone();
      final translation = value.getTranslation();
      value.setTranslationRaw(
        translation.x * ratio,
        translation.y * ratio,
        translation.z,
      );
      _controller.value = value;
    });
  }

  Future<void> _save(ui.Image decoded) async {
    // Laid out before Save can be tapped, since both are in the same frame.
    final layout = _layout;
    if (layout == null) return;
    setState(() => _busy = true);
    final rect = cropRectInSourcePixels(
      transform: _controller.value,
      viewport: layout.viewport,
      childSize: layout.childSize,
      sourceSize: Size(decoded.width.toDouble(), decoded.height.toDouble()),
    );
    // compute() spawns a real isolate, which can fail to start, and the codec
    // reports expected problems as an outcome but can still throw on the
    // unexpected. Either would otherwise strand the dialog at _busy true with
    // the Save button permanently disabled. This mirrors the guard on the
    // open-time decode.
    final ImageEncodeResult result;
    try {
      result = await encodeStoredImage(
        ImageEncodeRequest.fromBytes(
          bytes: widget.sourceBytes,
          spec: widget.spec,
          cropRect: rect,
          declaredName: widget.declaredName,
          // An image the preview judged opaque is stored on the encoder's own
          // white, so translucency the thumbnail averaged away cannot pick a
          // backing the diver never saw.
          transparentBacking:
              _backing ?? (_backingAnalysed ? lightAvatarBacking : null),
        ),
      );
    } on Object {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.profilePhoto_error_undecodable)),
      );
      return;
    }
    if (!mounted) return;
    if (result.outcome != ImageEncodeOutcome.encoded) {
      setState(() => _busy = false);
      final l10n = context.l10n;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.outcome == ImageEncodeOutcome.tooLarge
                ? l10n.profilePhoto_error_tooLarge
                : l10n.profilePhoto_error_undecodable,
          ),
        ),
      );
      return;
    }
    Navigator.of(context).pop(result.bytes);
  }

  /// The pan and zoom square: the largest that fits [space], clipped to the
  /// caller's mask.
  Widget _viewport(ui.Image decoded, Size space) {
    final side = space.shortestSide;
    // A window too short for the hint and Save leaves no square at all. A
    // zero side would make the cover scale zero and Save divide by it, so
    // nothing is drawn or saved until there is room again.
    if (side <= 0) {
      _layout = null;
      return const SizedBox.shrink();
    }
    final viewport = Size.square(side);
    _keepFramingAcrossResize(side);
    // Lay the child out at cover scale so the square viewport is always fully
    // covered. minScale 1.0 then makes a gap unrepresentable rather than
    // something to validate against. An image that is not stored square may
    // leave one: see [_wholePhotoMargin].
    final coverScale = decoded.width < decoded.height
        ? side / decoded.width
        : side / decoded.height;
    final childSize = Size(
      decoded.width * coverScale,
      decoded.height * coverScale,
    );
    _layout = (viewport: viewport, childSize: childSize);
    _centerOnce(viewport, childSize);
    final margin = widget.spec.square
        ? EdgeInsets.zero
        : _wholePhotoMargin(childSize);

    return Center(
      child: SizedBox.fromSize(
        size: viewport,
        child: ClipPath(
          key: profilePhotoCropMaskKey,
          clipper: ShapeBorderClipper(shape: widget.mask.shapeFor(side)),
          child: _withBacking(
            InteractiveViewer(
              transformationController: _controller,
              boundaryMargin: margin,
              minScale: widget.spec.square ? 1 : side / childSize.longestSide,
              maxScale: profilePhotoMaxZoom,
              constrained: false,
              // Renders the ui.Image already decoded for its dimensions.
              // Image.memory would decode the same JPEG a second time,
              // doubling both the work and the resident bitmap for a large
              // source photo.
              child: SizedBox.fromSize(
                size: childSize,
                child: RawImage(image: decoded, fit: BoxFit.cover),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The room around a photo laid out at [childSize] that makes it a square,
  /// so the viewer can zoom out until the whole photo shows in the square
  /// viewport. The viewer never shows anything outside its boundary, and
  /// without the margin that stops the zoom at the photo's shorter side.
  static EdgeInsets _wholePhotoMargin(Size childSize) => EdgeInsets.symmetric(
    horizontal: (childSize.longestSide - childSize.width) / 2,
    vertical: (childSize.longestSide - childSize.height) / 2,
  );

  /// Puts [viewer] on the stored backing, so a transparent logo previews
  /// exactly as it will be saved rather than over the dialog's own
  /// background (#5153).
  Widget _withBacking(Widget viewer) {
    final backing = _backing;
    if (backing == null) return viewer;
    return ColoredBox(
      key: profilePhotoCropBackingKey,
      color: backing,
      child: viewer,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final decoded = _decoded;

    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.profilePhoto_crop_title),
          // A stock TextButton paints in primary, Tropical light's app bar
          // fill, which hid the only way out.
          leading: TextButton(
            style: AppBarTabColors.of(Theme.of(context)).textButtonStyle,
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: Text(l10n.common_action_cancel),
          ),
          leadingWidth: 96,
        ),
        body: _decodeFailed
            // Reported in place rather than through a snackbar: this Scaffold's
            // messenger dies with the dialog, and the user needs the reason to
            // stay on screen next to the only way out.
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(Spacing.s24),
                  child: Text(
                    l10n.profilePhoto_error_undecodable,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ),
              )
            : decoded == null
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  // The square is measured inside the Expanded, the space
                  // left once the hint and Save are laid out. Measured from
                  // the whole body, it took the body's height on a short,
                  // wide window, and the Expanded then squeezed it into a
                  // landscape rectangle: the mask drew an oval, and the strip
                  // cut off its bottom was saved without being shown.
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) =>
                          _viewport(decoded, constraints.biggest),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(Spacing.s16),
                    child: Text(
                      l10n.profilePhoto_crop_hint,
                      style: Theme.of(context).textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Spacing.s16,
                      0,
                      Spacing.s16,
                      Spacing.s24,
                    ),
                    child: FilledButton(
                      onPressed: _busy ? null : () => _save(decoded),
                      child: _busy
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(l10n.common_action_save),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
