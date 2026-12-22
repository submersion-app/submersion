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

/// How large a crop on a species card of Species to review is (issue
/// #5996): the photos are what the diver judges by, so they lead the card
/// at a size that shows the animal, three across a phone.
const double kReviewCardCrop = 96;

/// How large the answer badge on a decided crop is.
const double kReviewBadge = 20;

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
  // An unbounded width has room for every crop (and would not floor).
  if (!width.isFinite) return (crops: count, more: 0);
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
    this.nameOf,
    this.tile = kReviewCrop,
  });

  final ReviewRow row;

  /// How large each crop is.
  final double tile;

  /// A species the diver named instead (issue #5854), as shown; its stored
  /// name when null.
  final String Function(NamedSpecies named)? nameOf;

  /// The species as the row names it, read out with each crop.
  final String name;
  final SpeciesReviewEdits edits;

  /// Opens the preview at a photo, by its place in [reviewOrder].
  final void Function(int index) onOpen;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final items = reviewOrder(row);
      final slots = stripSlots(constraints.maxWidth, items.length, tile: tile);
      return Row(
        children: [
          for (var i = 0; i < slots.crops; i++) ...[
            if (i > 0) const SizedBox(width: kReviewCropGap),
            SpeciesReviewCrop(
              size: tile,
              key: ValueKey(
                'species_review_crop_${row.key}_${items[i].media.id}',
              ),
              item: items[i],
              label: reviewCropLabel(
                context,
                row: row,
                name: name,
                edits: edits,
                index: i,
                nameOf: nameOf,
              ),
              decision: edits.decisionFor(row.key, items[i].media.id),
              onTap: () => onOpen(i),
            ),
          ],
          if (slots.more > 0) ...[
            if (slots.crops > 0) const SizedBox(width: kReviewCropGap),
            _More(
              size: tile,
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

/// What the crop of [row]'s photo at [index] of [reviewOrder] reads out:
/// the species as [name] says it and the photo's place, then its answer
/// once it has one, since the badge alone is only seen. [nameOf] names a
/// species the diver named instead (issue #5854).
String reviewCropLabel(
  BuildContext context, {
  required ReviewRow row,
  required String name,
  required SpeciesReviewEdits edits,
  required int index,
  String Function(NamedSpecies named)? nameOf,
}) {
  final l10n = context.l10n;
  final items = reviewOrder(row);
  final mediaId = items[index].media.id;
  final place = l10n.speciesReview_photoOf(name, index + 1, items.length);
  final decision = edits.decisionFor(row.key, mediaId);
  if (decision == null) return place;
  final named = edits.namedFor(row.key, mediaId);
  final answer = named != null
      ? l10n.speciesReview_resultNamedAs(
          nameOf?.call(named) ??
              named.species?.commonName ??
              named.candidate!.commonName,
        )
      : decision.keeps
      ? l10n.speciesReview_resultTagged
      : l10n.speciesReview_resultNotTagged;
  return l10n.speciesReview_photoAnswered(place, answer);
}

/// One photo of a review row as its crop, with its answer's badge, opening
/// the preview on a tap or from the keyboard.
class SpeciesReviewCrop extends StatelessWidget {
  const SpeciesReviewCrop({
    super.key,
    required this.item,
    required this.label,
    required this.decision,
    required this.onTap,
    this.size = kReviewCrop,
  });

  /// How large the crop is.
  final double size;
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
      child: SizedBox.square(
        dimension: size,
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
                  decision: decided,
                ),
              ),
            // An InkWell over the picture, not a bare tap under it: on a
            // desktop the crops are the way into the preview, so each takes
            // focus, shows it, and opens on Enter.
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(Radii.r6),
                onTap: onTap,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A check for a photo the species is kept on, a cross for one it is not,
/// a swap for one tagged as another species (issue #5854).
class _Badge extends StatelessWidget {
  const _Badge({super.key, required this.decision});

  final ReviewDecision decision;

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    final (icon, color) = switch (decision) {
      ReviewDecision.another => (Icons.change_circle, status.ok.accent),
      _ when decision.keeps => (Icons.check_circle, status.ok.accent),
      _ => (Icons.cancel, status.alert.accent),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: kReviewBadge, color: color),
    );
  }
}

class _More extends StatelessWidget {
  const _More({
    super.key,
    required this.count,
    required this.onTap,
    required this.size,
  });

  final double size;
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
            dimension: size,
            // Scaled down rather than broken over lines: a species on
            // hundreds of photos, or large text, still reads "+496".
            child: Padding(
              padding: const EdgeInsets.all(Spacing.s4),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    context.l10n.speciesReview_more(count),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
