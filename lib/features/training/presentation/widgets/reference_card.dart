import 'package:flutter/material.dart';

import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/training/presentation/reference_picture.dart';

/// One entry of a Training Reference topic: its picture in a frame of
/// [frameAspectRatio], then its [title] and [lines]. The first line reads
/// in the body colour, later ones in the muted one. A screen reader hears
/// the words as one item; the picture adds nothing to them, so it is
/// skipped.
class ReferenceCard extends StatelessWidget {
  const ReferenceCard({
    super.key,
    required this.picture,
    required this.frameAspectRatio,
    required this.title,
    required this.lines,
  });

  final ReferencePicture picture;

  /// Width over height of the picture's frame. Shared by every card in a
  /// group, so text starts at the same height across a row.
  final double frameAspectRatio;

  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return MergeSemantics(
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Kept at its shape while the picture loads or if it fails, so
            // the text below never jumps.
            AspectRatio(
              aspectRatio: frameAspectRatio,
              child: ExcludeSemantics(child: _picture(scheme)),
            ),
            Padding(
              padding: const EdgeInsets.all(Spacing.s12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleSmall),
                  for (var i = 0; i < lines.length; i++) ...[
                    const SizedBox(height: Spacing.s4),
                    Text(
                      lines[i],
                      style: i == 0
                          ? theme.textTheme.bodySmall
                          : theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _picture(ColorScheme scheme) => switch (picture) {
    AssetPicture(:final path, :final fit, :final backing) => _onBacking(
      scheme,
      backing,
      Image.asset(
        path,
        fit: fit,
        errorBuilder: (_, _, _) =>
            ColoredBox(color: scheme.surfaceContainerHighest),
      ),
    ),
  };

  Widget _onBacking(ColorScheme scheme, PictureBacking backing, Widget image) {
    final plate = switch (backing) {
      PictureBacking.none => null,
      PictureBacking.light => AppColors.artworkPlate,
      PictureBacking.dark => AppColors.nightArtworkPlate,
    };
    if (plate == null) return image;
    return DecoratedBox(
      key: const ValueKey('reference_picture_backing'),
      decoration: BoxDecoration(
        color: plate,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(padding: const EdgeInsets.all(Spacing.s8), child: image),
    );
  }
}
