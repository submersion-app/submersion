import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart' show Radii;
import 'package:submersion/features/media/presentation/providers/media_bytes_providers.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/overlay_export/overlay_export_choices.dart';
import 'package:submersion/features/media/domain/overlay_export/overlay_layout.dart';
import 'package:submersion/features/media/presentation/export/overlay_timeline_builder.dart';
import 'package:submersion/features/media/presentation/export/diver_label_runs.dart';
import 'package:submersion/features/media/presentation/export/species_label_runs.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_color_track_provider.dart';
import 'package:submersion/features/media/presentation/widgets/color_corrected.dart';
import 'package:submersion/features/media/presentation/widgets/mini_dive_profile_overlay.dart';
import 'package:submersion/features/media/presentation/widgets/perdix_overlay/perdix_face.dart';
import 'package:submersion/features/species_id/domain/services/track_labels.dart';
import 'package:submersion/features/species_id/presentation/widgets/track_label_view.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The export sheet's preview (issue #5143): [item] as it is shared, with
/// the overlay [choices] asks for drawn over it the way the export draws it,
/// at the moment [positionMs] of a video. The face and the profile can be
/// dragged; species names follow their animals.
class OverlayExportPreview extends ConsumerStatefulWidget {
  const OverlayExportPreview({
    super.key,
    required this.item,
    required this.sources,
    required this.choices,
    required this.positionMs,
    required this.onFaceMoved,
    required this.onProfileMoved,
    this.onMoveEnded,
    this.faceKey,
    this.profileKey,
  });

  final MediaItem item;
  final OverlaySources? sources;
  final OverlayExportChoices choices;
  final int positionMs;
  final ValueChanged<Offset> onFaceMoved;
  final ValueChanged<Offset> onProfileMoved;

  /// A drag of either layer ended: the place to keep.
  final VoidCallback? onMoveEnded;
  final Key? faceKey;
  final Key? profileKey;

  @override
  ConsumerState<OverlayExportPreview> createState() =>
      _OverlayExportPreviewState();
}

class _OverlayExportPreviewState extends ConsumerState<OverlayExportPreview> {
  Uint8List? _frame;
  int? _frameAt;

  /// The picture as shown (upright), once decoded: the export lays out on
  /// that, not on the stored size, which a turned clip or an EXIF-rotated
  /// photo has the other way round.
  double? _shownAspect;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  void _measure(ImageProvider image) {
    _stopMeasuring();
    final stream = image.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener((info, _) {
      final w = info.image.width, h = info.image.height;
      info.dispose();
      if (!mounted || w == 0 || h == 0) return;
      setState(() => _shownAspect = w / h);
    });
    stream.addListener(listener);
    _stream = stream;
    _listener = listener;
  }

  void _stopMeasuring() {
    final stream = _stream, listener = _listener;
    if (stream != null && listener != null) stream.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _stopMeasuring();
    super.dispose();
  }

  @override
  void didUpdateWidget(OverlayExportPreview old) {
    super.didUpdateWidget(old);
    if (widget.item.id != old.item.id) {
      // Another item, perhaps at the same moment: nothing drawn or measured
      // for the last one is this one's.
      _stopMeasuring();
      _frame = null;
      _frameAt = null;
      _shownAspect = null;
      _photo = null;
      _photoBytes = null;
    }
    if (widget.item.isVideo && widget.positionMs != _frameAt) _loadFrame();
  }

  @override
  void initState() {
    super.initState();
    if (widget.item.isVideo) _loadFrame();
  }

  Future<void> _loadFrame() async {
    final at = widget.positionMs;
    _frameAt = at;
    final engine = ref.read(transcodeEngineProvider);
    if (engine == null) return;
    try {
      final path = await ref.read(resolvedFilePathProvider(widget.item).future);
      final frames = await extractFramesGated(
        engine,
        path: path,
        bookmarkRef: widget.item.bookmarkRef,
        access: ref.read(videoFileAccessProvider),
        times: [Duration(milliseconds: at)],
        maxDimension: 720,
        exact: true,
        timeout: ref.read(videoFrameTimeoutProvider),
        // A position the diver has scrubbed past is skipped: the gate is
        // the whole app's, one extraction at a time.
        stillWanted: () => mounted && _frameAt == at,
      );
      if (!mounted || _frameAt != at) return;
      final frame = frames.isEmpty ? null : frames.first;
      setState(() => _frame = frame);
      if (frame != null && _shownAspect == null) _measure(MemoryImage(frame));
    } on Object {
      // The preview keeps its last frame; the export reads the file itself.
    }
  }

  double get _aspect {
    final shown = _shownAspect;
    if (shown != null) return shown;
    final w = widget.item.width, h = widget.item.height;
    return w != null && h != null && w > 0 && h > 0 ? w / h : 16 / 9;
  }

  ImageProvider? _photo;
  Uint8List? _photoBytes;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(Radii.r8),
      child: AspectRatio(
        aspectRatio: _aspect,
        child: LayoutBuilder(
          builder: (context, box) {
            final frame = box.biggest;
            final layout = OverlayLayout(frame, widget.choices.size);
            return Stack(
              children: [
                Positioned.fill(
                  child: ColoredBox(
                    color: scheme.surfaceContainerHighest,
                    child: _base(),
                  ),
                ),
                ..._species(frame, layout),
                ..._divers(frame, layout),
                if (widget.choices.profile) ?_profile(frame, layout, scheme),
                if (widget.choices.face) ?_face(frame, layout, scheme),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _base() {
    if (widget.item.isVideo) {
      final frame = _frame;
      if (frame == null) return const SizedBox.expand();
      return ColorCorrected(
        item: widget.item,
        analysisSource: null,
        child: Image.memory(frame, fit: BoxFit.cover, gaplessPlayback: true),
      );
    }
    final resolved = ref.watch(exportPreviewBytesProvider(widget.item));
    final bytes = resolved.value?.bytes;
    if (bytes == null) return const SizedBox.expand();
    if (!identical(bytes, _photoBytes)) {
      _photoBytes = bytes;
      final photo = ResizeImage(MemoryImage(bytes), width: 1200);
      _photo = photo;
      // After this frame: a cached image reports at once, inside build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(_photo, photo)) _measure(photo);
      });
    }
    final image = _photo!;
    return ColorCorrected(
      item: widget.item,
      analysisSource: MemoryImage(bytes),
      child: Image(image: image, fit: BoxFit.cover),
    );
  }

  List<Widget> _species(Size frame, OverlayLayout layout) {
    final sources = widget.sources;
    if (!widget.choices.species || sources == null) return const [];
    final keys = widget.item.isVideo
        ? labelKeysAt(
            shown: sources.species,
            unconfirmedSpeciesIds: sources.unconfirmedSpeciesIds,
            ms: widget.positionMs,
            frame: frame,
            scale: layout.scale,
          )
        : [
            for (final run in photoLabelRuns(
              shown: sources.species,
              unconfirmedSpeciesIds: sources.unconfirmedSpeciesIds,
              frame: frame,
              scale: layout.scale,
            ))
              (run.label, run.keys.single),
          ];
    final l10n = context.l10n;
    return [
      for (final (label, key) in keys)
        ..._labelParts(
          key,
          frame,
          layout.scale,
          label.opacity,
          const TrackDot(),
          TrackPill(
            name: exportPillName(
              l10n,
              label,
              sources.speciesNames,
              sources.packNames,
            ),
            kind: label.kind,
          ),
        ),
    ];
  }

  /// The named divers (issue #5887), as the export draws them: a person
  /// marker, a line and the name in a pill, never faded.
  List<Widget> _divers(Size frame, OverlayLayout layout) {
    final sources = widget.sources;
    if (!widget.choices.divers || sources == null) return const [];
    final scale = layout.scale;
    final keys = widget.item.isVideo
        ? diverKeysAt(
            tracks: sources.diverTracks,
            ms: widget.positionMs,
            frame: frame,
            scale: scale,
          )
        : [
            for (final run in photoDiverRuns(
              marks: sources.diverMarks,
              frame: frame,
              scale: scale,
            ))
              (run.name, run.keys.single),
          ];
    return [
      for (final (name, key) in keys)
        ..._labelParts(
          key,
          frame,
          scale,
          1,
          const TrackDot(icon: Icons.person),
          TrackPill(name: name, kind: TrackLabelKind.accepted),
        ),
    ];
  }

  /// One label at [key]: the line from its [marker] to its [pill], each
  /// drawn at [scale] and [opacity]. The pill is kept inside the [frame],
  /// as the export keeps it, so a name at the frame's edge previews where it
  /// is written.
  List<Widget> _labelParts(
    LabelKey key,
    Size frame,
    double scale,
    double opacity,
    Widget marker,
    Widget pill,
  ) => [
    Positioned(
      left: key.dot.dx - 0.75 * scale,
      top: key.pillBelow
          ? key.dot.dy
          : key.pillCentre.dy + TrackLabelGeometry.pillHeight * scale / 2,
      // None when the pill sits over its dot (held at the frame's edge).
      height: math.max(
        0,
        (key.dot.dy - key.pillCentre.dy).abs() -
            TrackLabelGeometry.pillHeight * scale / 2,
      ),
      width: 1.5 * scale,
      child: _faded(opacity, const TrackLine()),
    ),
    Positioned(
      left: key.dot.dx,
      top: key.dot.dy,
      child: FractionalTranslation(
        translation: const Offset(-0.5, -0.5),
        child: _faded(opacity, Transform.scale(scale: scale, child: marker)),
      ),
    ),
    Positioned.fill(
      child: CustomSingleChildLayout(
        delegate: _KeptInsideLayout(
          centre: key.pillCentre,
          frame: frame,
          scale: scale,
        ),
        child: _faded(opacity, Transform.scale(scale: scale, child: pill)),
      ),
    ),
  ];

  /// [child] at [opacity], as the viewer draws a label fading in or out
  /// (issue #5375).
  Widget _faded(double opacity, Widget child) =>
      Opacity(opacity: opacity, child: child);

  Widget? _profile(Size frame, OverlayLayout layout, ColorScheme scheme) {
    final profile = widget.sources?.profile;
    if (profile == null || profile.isEmpty) return null;
    final second =
        widget.sources!.baseElapsedSeconds + widget.positionMs ~/ 1000;
    return _Placed(
      handleKey: widget.profileKey,
      layout: layout,
      fraction: widget.choices.profileFraction,
      logicalWidth: MiniDiveProfileOverlay.width,
      outline: scheme.primary,
      onMoved: widget.onProfileMoved,
      onMoveEnded: widget.onMoveEnded,
      child: MiniDiveProfileOverlay(
        profile: profile,
        photoElapsedSeconds: second,
        photoDepthMeters: MiniDiveProfileOverlay.depthAt(profile, second),
        settings: widget.sources!.units,
      ),
    );
  }

  Widget? _face(Size frame, OverlayLayout layout, ColorScheme scheme) {
    final faceAt = widget.sources?.faceAt;
    if (faceAt == null) return null;
    final second =
        widget.sources!.baseElapsedSeconds + widget.positionMs ~/ 1000;
    return _Placed(
      handleKey: widget.faceKey,
      layout: layout,
      fraction: widget.choices.faceFraction,
      logicalWidth: PerdixFace.defaultWidth,
      outline: scheme.primary,
      onMoved: widget.onFaceMoved,
      onMoveEnded: widget.onMoveEnded,
      child: PerdixFace(data: faceAt(second), settings: widget.sources!.units),
    );
  }
}

/// A layer at [fraction] of its movable range on the preview, drawn at the
/// layout's scale and dragged to move it.
class _Placed extends StatelessWidget {
  const _Placed({
    this.handleKey,
    required this.layout,
    required this.fraction,
    required this.logicalWidth,
    required this.outline,
    required this.onMoved,
    this.onMoveEnded,
    required this.child,
  });

  /// On the layer itself, where a drag starts.
  final Key? handleKey;
  final OverlayLayout layout;
  final Offset fraction;
  final double logicalWidth;
  final Color outline;
  final ValueChanged<Offset> onMoved;
  final VoidCallback? onMoveEnded;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scaled = SizedBox(
      width: logicalWidth * layout.scale,
      child: FittedBox(
        fit: BoxFit.fitWidth,
        alignment: Alignment.topLeft,
        child: child,
      ),
    );
    return Positioned.fill(
      child: CustomSingleChildLayout(
        delegate: _FractionLayout(layout, fraction),
        child: Builder(
          builder: (context) => GestureDetector(
            key: handleKey,
            behavior: HitTestBehavior.opaque,
            onPanEnd: (_) => onMoveEnded?.call(),
            // A drag the system takes over keeps the place it reached.
            onPanCancel: () => onMoveEnded?.call(),
            onPanUpdate: (details) {
              final size = (context.findRenderObject()! as RenderBox).size;
              final pad = OverlayLayout.inset * layout.scale;
              final rangeX = layout.frame.width - 2 * pad - size.width;
              final rangeY = layout.frame.height - 2 * pad - size.height;
              onMoved(
                Offset(
                  rangeX <= 0
                      ? 0
                      : (fraction.dx + details.delta.dx / rangeX).clamp(0, 1),
                  rangeY <= 0
                      ? 0
                      : (fraction.dy + details.delta.dy / rangeY).clamp(0, 1),
                ),
              );
            },
            child: DecoratedBox(
              // Only in the preview: says the layer can be moved.
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(border: Border.all(color: outline)),
              child: scaled,
            ),
          ),
        ),
      ),
    );
  }
}

/// Puts its child at [fraction] of the room left around it, inside the
/// layout's inset, as the export places a layer.
class _FractionLayout extends SingleChildLayoutDelegate {
  const _FractionLayout(this.layout, this.fraction);

  final OverlayLayout layout;
  final Offset fraction;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final pad = OverlayLayout.inset * layout.scale;
    final rangeX = size.width - 2 * pad - childSize.width;
    final rangeY = size.height - 2 * pad - childSize.height;
    return Offset(
      pad + (rangeX > 0 ? fraction.dx.clamp(0.0, 1.0) * rangeX : 0),
      pad + (rangeY > 0 ? fraction.dy.clamp(0.0, 1.0) * rangeY : 0),
    );
  }

  @override
  bool shouldRelayout(_FractionLayout old) =>
      old.fraction != fraction || old.layout.scale != layout.scale;
}

/// Places a child drawn at [scale] (a [Transform.scale] about its centre)
/// so that it is centred on [centre] and, as drawn, stays inside [frame]:
/// the preview's twin of the export's keep-inside rule for name pills.
class _KeptInsideLayout extends SingleChildLayoutDelegate {
  const _KeptInsideLayout({
    required this.centre,
    required this.frame,
    required this.scale,
  });

  final Offset centre;
  final Size frame;
  final double scale;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(Size(frame.width / scale, frame.height / scale));

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final drawn = childSize * scale;
    double kept(double middle, double extent, double room) =>
        (middle - extent / 2).clamp(0.0, math.max(0.0, room - extent));
    final left = kept(centre.dx, drawn.width, frame.width);
    final top = kept(centre.dy, drawn.height, frame.height);
    // The transform scales about the child's centre: lay it out so that
    // centre lands in the middle of the kept rect.
    return Offset(
      left + drawn.width / 2 - childSize.width / 2,
      top + drawn.height / 2 - childSize.height / 2,
    );
  }

  @override
  bool shouldRelayout(_KeptInsideLayout old) =>
      centre != old.centre || frame != old.frame || scale != old.scale;
}
