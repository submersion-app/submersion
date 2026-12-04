import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/features/species_id/domain/entities/species_review.dart';
import 'package:submersion/features/species_id/domain/value_objects/species_review_edits.dart';
import 'package:submersion/features/species_id/presentation/widgets/suggested_species_section.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// How large a crop in a review row's strip is (issue #5340).
const double kReviewCrop = 56;

/// The room between two crops of a strip.
const double kReviewCropGap = Spacing.s6;

/// A row's photos in the order its strip and its preview show them: the
/// best-scored first, standing for the species, then the rest as listed.
List<ReviewItem> reviewOrder(ReviewRow row) {
  final best = row.best;
  return [
    best,
    for (final item in row.items)
      if (!identical(item, best)) item,
  ];
}

/// How a strip [width] wide shows [count] photos on one line: as many
/// crops as fit, or, when they do not all fit, one fewer and a tile for
/// the [more] not shown. The tile alone shows when not even one crop and
/// the tile fit.
({int crops, int more}) stripSlots(
  double width,
  int count, {
  double tile = kReviewCrop,
  double gap = kReviewCropGap,
}) {
  final fit = math.max(1, ((width + gap) / (tile + gap)).floor());
  if (count <= fit) return (crops: count, more: 0);
  return (crops: fit - 1, more: count - (fit - 1));
}

/// Every photo of a review row as a crop on one line, each opening the
/// preview at itself; the last slot opens it at the first photo not shown.
class SpeciesReviewStrip extends StatelessWidget {
  const SpeciesReviewStrip({
    super.key,
    required this.row,
    required this.name,
    required this.edits,
    required this.onOpen,
  });

  final ReviewRow row;

  /// The species as the row names it, read out with each crop.
  final String name;
  final SpeciesReviewEdits edits;

  /// Opens the preview at a photo, by its place in [reviewOrder].
  final void Function(int index) onOpen;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final items = reviewOrder(row);
      final slots = stripSlots(constraints.maxWidth, items.length);
      return Row(
        children: [
          for (var i = 0; i < slots.crops; i++) ...[
            if (i > 0) const SizedBox(width: kReviewCropGap),
            _Crop(
              key: ValueKey(
                'species_review_crop_${row.key}_${items[i].media.id}',
              ),
              item: items[i],
              label: context.l10n.speciesReview_photoOf(
                name,
                i + 1,
                items.length,
              ),
              decision: edits.decisionFor(row.key, items[i].media.id),
              onTap: () => onOpen(i),
            ),
          ],
          if (slots.more > 0) ...[
            if (slots.crops > 0) const SizedBox(width: kReviewCropGap),
            _More(
              key: ValueKey('species_review_more_${row.key}'),
              count: slots.more,
              onTap: () => onOpen(slots.crops),
            ),
          ],
        ],
      );
    },
  );
}

class _Crop extends StatelessWidget {
  const _Crop({
    super.key,
    required this.item,
    required this.label,
    required this.decision,
    required this.onTap,
  });

  final ReviewItem item;
  final String label;
  final ReviewDecision? decision;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final crop = item.cropIdentificationId;
    final decided = decision;
    return Semantics(
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox.square(
          dimension: kReviewCrop,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(Radii.r6),
                child: crop != null
                    ? IdentificationCrop(
                        mediaId: item.media.id,
                        identificationId: crop,
                      )
                    : MediaItemView(
                        item: item.media,
                        thumbnail: true,
                        fit: BoxFit.cover,
                      ),
              ),
              if (decided != null)
                PositionedDirectional(
                  end: Spacing.s2,
                  bottom: Spacing.s2,
                  child: _Badge(
                    key: ValueKey('species_review_badge_${item.media.id}'),
                    keeps: decided.keeps,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A check for a photo the species is kept on, a cross for one it is not.
class _Badge extends StatelessWidget {
  const _Badge({super.key, required this.keeps});

  final bool keeps;

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        shape: BoxShape.circle,
      ),
      child: Icon(
        keeps ? Icons.check_circle : Icons.cancel,
        size: 20,
        color: keeps ? status.ok.accent : status.alert.accent,
      ),
    );
  }
}

class _More extends StatelessWidget {
  const _More({super.key, required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: context.l10n.speciesReview_moreLabel(count),
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(Radii.r6),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.r6),
          onTap: onTap,
          child: SizedBox.square(
            dimension: kReviewCrop,
            child: Center(
              child: Text(
                context.l10n.speciesReview_more(count),
                style: theme.textTheme.titleMedium,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
