import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/marine_life/domain/species_cover_folder_plan.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_picture_view.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/middle_ellipsis_text.dart';

/// One species a folder of pictures names (issue #5694): whether to set its
/// cover, the picture it has now beside the new one, and the other pictures
/// to choose from when the folder holds several.
class SpeciesCoverFolderRow extends StatelessWidget {
  const SpeciesCoverFolderRow({
    super.key,
    required this.row,
    required this.scan,
    required this.wide,
    required this.onToggle,
    required this.onChoose,
  });

  final FolderCoverRow row;

  /// The reading of the folder the pictures are from: another one draws
  /// them from their files again.
  final Object scan;

  /// Whether the file name has room beside the species, not under it.
  final bool wide;
  final VoidCallback onToggle;
  final ValueChanged<String> onChoose;

  static const _side = 48.0;

  /// Where a checkbox tile's title starts, so the pictures to choose from
  /// stand under the species' name.
  static const _titleStart = 72.0;

  /// Both pictures and the arrow between them. Kept for a species with one
  /// picture too on a wide window, so the file names line up in a column.
  static const _picturesWidth = _side * 2 + Spacing.s16;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final species = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(row.species.localizedCommonName(l10n)),
        Text(
          row.species.scientificName ?? '',
          style: theme.textTheme.bodySmall?.copyWith(
            fontStyle: FontStyle.italic,
          ),
        ),
      ],
    );
    final file = MiddleEllipsisText(
      p.basename(row.chosen),
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CheckboxListTile(
          value: row.ticked,
          onChanged: (_) => onToggle(),
          controlAffinity: ListTileControlAffinity.leading,
          title: wide
              ? Row(
                  children: [
                    Expanded(child: species),
                    const SizedBox(width: Spacing.s16),
                    Expanded(child: file),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [species, file],
                ),
          secondary: SizedBox(
            width: wide ? _picturesWidth : null,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (row.current case final current?) ...[
                  Semantics(
                    label: l10n.marineLife_coverFolder_current,
                    image: true,
                    child: SizedBox.square(
                      dimension: _side,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(Radii.r8),
                        child: SpeciesPictureView(
                          picture: current,
                          category: row.species.category,
                          targetSize: const Size.square(_side),
                        ),
                      ),
                    ),
                  ),
                  const Icon(Icons.arrow_forward, size: Spacing.s16),
                ],
                Semantics(
                  label: l10n.marineLife_coverFolder_replacement,
                  image: true,
                  child: _FilePicture(
                    path: row.chosen,
                    scan: scan,
                    side: _side,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (row.files.length > 1)
          SizedBox(
            height: _side + Spacing.s16,
            // A mouse drags it too: this page is only on computers.
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(
                context,
              ).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsetsDirectional.fromSTEB(
                  _titleStart,
                  0,
                  Spacing.s16,
                  Spacing.s16,
                ),
                itemCount: row.files.length,
                separatorBuilder: (_, _) => const SizedBox(width: Spacing.s8),
                itemBuilder: (context, index) => _choice(context, index),
              ),
            ),
          ),
      ],
    );
  }

  /// One of the species' pictures. The chosen one has a tick, not only an
  /// outline.
  Widget _choice(BuildContext context, int index) {
    final path = row.files[index];
    final chosen = path == row.chosen;
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: chosen,
      label: p.basename(path),
      child: Stack(
        children: [
          _FilePicture(path: path, scan: scan, side: _side),
          if (chosen) ...[
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: colors.primary, width: 2),
                  borderRadius: BorderRadius.circular(Radii.r8),
                ),
              ),
            ),
            Positioned(
              right: Spacing.s2,
              bottom: Spacing.s2,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.primary,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.check,
                  size: Spacing.s16,
                  color: colors.onPrimary,
                ),
              ),
            ),
          ],
          // Over the picture, which would hide the focus and hover colours.
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: ValueKey('cover_choice_$path'),
                onTap: () => onChoose(path),
                borderRadius: BorderRadius.circular(Radii.r8),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A file's picture in a square, or an icon where this platform cannot draw
/// its format (HEIC on Windows and Linux), which can still be set.
class _FilePicture extends StatelessWidget {
  const _FilePicture({
    required this.path,
    required this.scan,
    required this.side,
  });

  final String path;
  final Object scan;
  final double side;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(Radii.r8),
    child: Image(
      // Decoded at about the size drawn, never whole (issue #4699). Width
      // only, at twice the square, so a landscape photo still covers it.
      image: ResizeImage(
        _ScannedImage(File(path), scan),
        width: (side * MediaQuery.devicePixelRatioOf(context) * 2).round(),
      ),
      width: side,
      height: side,
      fit: BoxFit.cover,
      // coverage:ignore-start
      // Decoding fails off the test's fake clock, as in FileReviewCard.
      errorBuilder: (context, _, _) => SizedBox.square(
        dimension: side,
        child: ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Icon(
            Icons.image_outlined,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      // coverage:ignore-end
    ),
  );
}

/// A file as one reading of the folder found it. Images are cached by path
/// alone, so a file edited since would otherwise keep its old picture.
class _ScannedImage extends FileImage {
  const _ScannedImage(super.file, this.scan);

  final Object scan;

  @override
  bool operator ==(Object other) =>
      super == other && other is _ScannedImage && identical(other.scan, scan);

  @override
  int get hashCode => Object.hash(super.hashCode, identityHashCode(scan));
}
