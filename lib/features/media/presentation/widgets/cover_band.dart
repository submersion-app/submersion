import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/foreground_on.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The band height as a share of the band's width: a wide, short strip.
const double _bandAspect = 0.3;

/// The band is never shorter than this, so a phone still shows the photo.
const double _minBandHeight = 120;

/// Nor taller than this, so on a desktop pane it stays a header, not a
/// poster pushing the stats below the fold.
const double _maxBandHeight = 220;

/// How far up the scrim reaches, as a share of the band's height.
const double _scrimReach = 0.6;

/// How dark the scrim is at the band's bottom edge.
const double _scrimAlpha = 0.6;

/// The decode width moves in steps of this, as a list card's photo does,
/// so a window or pane being resized does not resolve the cover again on
/// every pixel: for a video, a fresh poster request each frame (issue
/// #5767).
const double _decodeStep = 160;

/// The photo or video a diver chose to stand for a site, a dive or a trip
/// (issue #2023), drawn as a strip across the top of the record's header
/// card with the record's [title] over it.
///
/// Fixed height for a width, whatever the photo's shape: the photo is
/// cropped to cover it. A photo that cannot be drawn shows the placeholder
/// [MediaItemView] draws for unavailable media, at the same height, so the
/// card never shifts.
class CoverBand extends StatelessWidget {
  const CoverBand({
    super.key,
    required this.item,
    this.title,
    this.onTap,
    this.actions = const [],
    this.height,
    this.titleMaxLines = 1,
    this.onImageFailed,
  });

  final MediaItem item;

  /// The record's name, one line over the photo, or null for none.
  final String? title;

  /// Opens the photo; null for a band that does nothing on tap.
  final VoidCallback? onTap;

  /// Controls over the photo's top end.
  final List<Widget> actions;

  /// The band's height in place of [heightFor] its own width: for a band
  /// that shares a row with something else and matches its height, as Site
  /// Details' photo beside the map does (issue #5906).
  final double? height;

  /// How many lines [title] may take: two where the band is narrowed, as
  /// beside Site Details' map, so a long name still reads (issue #5906).
  final int titleMaxLines;

  /// Told that [item] cannot be drawn here, for a caller that would rather
  /// show another photo than the placeholder (issue #6062). That caller
  /// picked the photo itself, so finding it missing is not written down: the
  /// write would sync. And a slow download is waited out rather than shown as
  /// the placeholder.
  final VoidCallback? onImageFailed;

  /// The band's height at [width].
  static double heightFor(double width) =>
      (width * _bandAspect).clamp(_minBandHeight, _maxBandHeight);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scrim = theme.colorScheme.scrim;
    final onScrim = blackOrWhiteOn(scrim);
    final title = this.title;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = this.height ?? heightFor(width);
        final decodeWidth = (width / _decodeStep).ceil() * _decodeStep;
        // A height given from outside moves in the same steps as the width,
        // so a resize resolves the cover no more often than it does without.
        final decodeHeight = this.height == null
            ? heightFor(decodeWidth)
            : (height / _decodeStep).ceil() * _decodeStep;
        return Semantics(
          label: context.l10n.media_cover_semanticLabel,
          image: true,
          button: onTap != null,
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                MediaItemView(
                  key: ValueKey('cover-band-${item.id}'),
                  item: item,
                  // A video draws its poster frame, which only the thumbnail
                  // path resolves: its original is the raw video file, which
                  // draws as the video placeholder (issue #5767). The target
                  // keeps the poster at the band's size.
                  thumbnail: item.isVideo,
                  fit: BoxFit.cover,
                  targetSize: Size(decodeWidth, decodeHeight),
                  onImageFailed: onImageFailed,
                  recordsMissing: onImageFailed == null,
                  waitsForSlowFetch: onImageFailed != null,
                ),
                if (title != null)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        // A title allowed more lines starts higher up, so
                        // the scrim reaches up with it (issue #5906).
                        stops: [0, math.min(1, _scrimReach * titleMaxLines)],
                        colors: [
                          scrim.withValues(alpha: _scrimAlpha),
                          scrim.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: onTap),
                ),
                if (title != null)
                  Positioned(
                    left: Spacing.s16,
                    right: Spacing.s16,
                    bottom: Spacing.s12,
                    child: IgnorePointer(
                      child: Text(
                        title,
                        maxLines: titleMaxLines,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: onScrim,
                        ),
                      ),
                    ),
                  ),
                if (actions.isNotEmpty)
                  PositionedDirectional(
                    top: Spacing.s8,
                    end: Spacing.s8,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: actions,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The unlocked header's cover controls (issue #2023): choose a photo, and
/// remove the one chosen.
class CoverEditActions extends StatelessWidget {
  const CoverEditActions({
    super.key,
    required this.hasCover,
    required this.onChoose,
    required this.onRemove,
  });

  final bool hasCover;
  final VoidCallback onChoose;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Wrap(
      spacing: Spacing.s8,
      runSpacing: Spacing.s4,
      children: [
        OutlinedButton.icon(
          onPressed: onChoose,
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: Text(l10n.media_cover_choose),
        ),
        if (hasCover)
          TextButton.icon(
            onPressed: onRemove,
            icon: const Icon(Icons.hide_image_outlined),
            label: Text(l10n.media_cover_remove),
          ),
      ],
    );
  }
}
