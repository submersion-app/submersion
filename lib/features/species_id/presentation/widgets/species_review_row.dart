import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/domain/entities/species_review.dart';
import 'package:submersion/features/species_id/domain/value_objects/species_review_edits.dart';
import 'package:submersion/features/species_id/presentation/providers/recorded_nearby_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/recorded_nearby_line.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_another.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_strip.dart';
import 'package:submersion/features/species_id/presentation/widgets/suggested_species_section.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/species_id/domain/entities/pack_names.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

/// The name a review row shows: the species the app tagged, else the app's
/// name for the suggestion, in the app's language when the pack has one
/// ([names], issue #5448).
String reviewRowName(AppLocalizations l10n, ReviewRow row, PackNames names) {
  final species = row.species;
  if (species != null) {
    return localizedSpeciesName(l10n, species.id, species.commonName);
  }
  return candidateDisplayName(l10n, row.candidate!, names);
}

/// A group's id among the page's groups: its dive, else its kind.
String reviewGroupId(ReviewGroup group) => group.diveId ?? group.kind.name;

/// What a row comes to once every photo has an answer (issue #5340): Tagged,
/// Not tagged, or on how many it is tagged; null while any is open. A row
/// answered with another species (issue #5854) reads as the species named,
/// by [nameOf], when every photo is that one species, else on how many.
String? reviewRowResult(
  AppLocalizations l10n,
  ReviewRow row,
  SpeciesReviewEdits edits, {
  String Function(NamedSpecies named)? nameOf,
}) {
  if (!edits.isRowSettled(row)) return null;
  final another = [
    for (final i in row.items) ?edits.namedFor(row.key, i.media.id),
  ];
  if (another.isNotEmpty) {
    if (another.length == row.items.length && another.toSet().length == 1) {
      final named = another.first;
      return l10n.speciesReview_resultNamedAs(
        nameOf?.call(named) ??
            named.species?.commonName ??
            named.candidate!.commonName,
      );
    }
    return l10n.speciesReview_resultAnother(another.length, row.items.length);
  }
  final kept = row.items
      .where((i) => edits.decisionFor(row.key, i.media.id)!.keeps)
      .length;
  if (kept == row.items.length) return l10n.speciesReview_resultTagged;
  if (kept == 0) return l10n.speciesReview_resultNotTagged;
  return l10n.speciesReview_resultSplit(kept, row.items.length);
}

/// One species on one dive, as a card (issues #4727 and #5996): its photos
/// first, at a size that shows the animal, then whether the app tagged or
/// only suggests it, its name, and one question with Yes as the plain
/// answer. Yes means the same on every card, keep or add, which a heading
/// above a list of rows used to have to say. Answered, the card folds to a
/// line with what it comes to and Undo, so what is left stands out.
class SpeciesReviewRowTile extends ConsumerWidget {
  const SpeciesReviewRowTile({
    super.key,
    required this.row,
    required this.tagged,
    required this.edits,
    required this.onRow,
    required this.onAnother,
    required this.onOpen,
  });

  final ReviewRow row;

  /// The app tagged this species on the dive, rather than suggesting it.
  final bool tagged;
  final SpeciesReviewEdits edits;

  /// Yes or No for every photo not yet answered; null undoes the row.
  final void Function(bool? keep) onRow;

  /// Another species for every photo not yet answered (issue #5854).
  final VoidCallback onAnother;

  /// Opens the preview at a photo, by its place in [reviewOrder].
  final void Function(int index) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final names = packNamesNow(ref);
    final name = reviewRowName(l10n, row, names);
    String nameOf(NamedSpecies named) => namedSpeciesName(l10n, named, names);
    final result = reviewRowResult(l10n, row, edits, nameOf: nameOf);
    return Card.outlined(
      key: ValueKey('species_review_row_${row.key}_${row.best.media.id}'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: result != null
          ? _Answered(
              row: row,
              name: name,
              result: result,
              edits: edits,
              nameOf: nameOf,
              onOpen: onOpen,
              onUndo: () => onRow(null),
            )
          : Padding(
              padding: const EdgeInsets.all(Spacing.s12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  SpeciesReviewStrip(
                    row: row,
                    name: name,
                    edits: edits,
                    onOpen: onOpen,
                    nameOf: nameOf,
                    tile: kReviewCardCrop,
                  ),
                  const SizedBox(height: Spacing.s12),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _Origin(tagged: tagged),
                  ),
                  const SizedBox(height: Spacing.s6),
                  Text(name, style: Theme.of(context).textTheme.titleMedium),
                  // One style for the counts and the nearby marker: the
                  // marker adds no colour of its own (issue #4668).
                  DefaultTextStyle.merge(
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_counts(l10n, row)),
                        RecordedNearbyLine(
                          request: _nearbyRequest(row.best),
                          gbifKeys: row.gbifKeys,
                          catalogId:
                              row.species?.id ?? row.candidate?.catalogId,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Spacing.s12),
                  Text(
                    l10n.speciesReview_rightSpecies,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: Spacing.s8),
                  _Answers(
                    keepKey: ValueKey('species_review_keep_${row.key}'),
                    dropKey: ValueKey('species_review_drop_${row.key}'),
                    anotherKey: ValueKey('species_review_another_${row.key}'),
                    dropTooltip: l10n.speciesReview_notSpecies(name),
                    anotherTooltip: l10n.speciesReview_anotherTooltip(name),
                    onKeep: () => onRow(true),
                    onDrop: () => onRow(false),
                    onAnother: onAnother,
                  ),
                ],
              ),
            ),
    );
  }

  /// Whose nearby list a row reads: its dive's, so one list serves every
  /// row of a dive; photos in no dive read the shown photo's own position.
  static NearbyListRequest _nearbyRequest(ReviewItem best) =>
      best.media.diveId != null
      ? (diveId: best.media.diveId, photo: null, siteId: null)
      : nearbyRequestForMedia(best.media);

  static String _counts(AppLocalizations l10n, ReviewRow row) {
    final videos = row.items
        .where((i) => i.media.mediaType == MediaType.video)
        .length;
    final photos = row.items.length - videos;
    if (videos == 0) return l10n.speciesReview_onPhotos(photos);
    if (photos == 0) return l10n.speciesReview_onVideos(videos);
    return l10n.speciesReview_onPhotosAndVideos(row.items.length);
  }
}

/// Whether the app tagged the species or only suggests it: a tinted label,
/// with the words, so it reads without its colour.
class _Origin extends StatelessWidget {
  const _Origin({required this.tagged});

  final bool tagged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (fill, onFill) = tagged
        ? (scheme.secondaryContainer, scheme.onSecondaryContainer)
        : (scheme.tertiaryContainer, scheme.onTertiaryContainer);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(Radii.r4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Spacing.s6,
          vertical: Spacing.s2,
        ),
        child: Text(
          tagged
              ? context.l10n.speciesReview_previewTagged
              : context.l10n.speciesReview_previewSuggested,
          style: Theme.of(
            context,
          ).textTheme.labelSmall?.copyWith(color: onFill),
        ),
      ),
    );
  }
}

/// Yes, No and Another species. Yes is filled: the answer most cards get.
/// Each shares the width, so a long translation wraps inside its button
/// rather than pushing the others off a small phone.
class _Answers extends StatelessWidget {
  const _Answers({
    required this.dropTooltip,
    required this.anotherTooltip,
    required this.keepKey,
    required this.dropKey,
    required this.anotherKey,
    required this.onKeep,
    required this.onDrop,
    required this.onAnother,
  });

  final String dropTooltip;
  final String anotherTooltip;
  final Key keepKey;
  final Key dropKey;
  final Key anotherKey;
  final VoidCallback onKeep;
  final VoidCallback onDrop;
  final VoidCallback onAnother;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    Widget label(String text) => Text(text, textAlign: TextAlign.center);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: FilledButton(
            key: keepKey,
            onPressed: onKeep,
            child: label(l10n.speciesReview_yes),
          ),
        ),
        const SizedBox(width: Spacing.s8),
        Expanded(
          child: Tooltip(
            message: dropTooltip,
            child: OutlinedButton(
              key: dropKey,
              onPressed: onDrop,
              child: label(l10n.speciesReview_no),
            ),
          ),
        ),
        const SizedBox(width: Spacing.s8),
        Expanded(
          child: Tooltip(
            message: anotherTooltip,
            child: TextButton(
              key: anotherKey,
              onPressed: onAnother,
              child: label(l10n.speciesReview_another),
            ),
          ),
        ),
      ],
    );
  }
}

/// An answered card: one crop, the species, what the answers come to with
/// an icon that says it too, and Undo.
class _Answered extends StatelessWidget {
  const _Answered({
    required this.row,
    required this.name,
    required this.result,
    required this.edits,
    required this.nameOf,
    required this.onOpen,
    required this.onUndo,
  });

  final ReviewRow row;
  final String name;
  final String result;
  final SpeciesReviewEdits edits;
  final String Function(NamedSpecies named) nameOf;
  final void Function(int index) onOpen;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = StatusColors.of(context);
    final items = reviewOrder(row);
    final decisions = [
      for (final i in row.items) edits.decisionFor(row.key, i.media.id),
    ];
    final kept = decisions.where((d) => d?.keeps ?? false).length;
    final named = decisions.where((d) => d == ReviewDecision.another).length;
    // The marks a decided crop's badge uses: a check kept, a cross dropped,
    // a swap named as another species; answers that differ, a rule.
    final (icon, color) = kept == decisions.length
        ? (Icons.check_circle, status.ok.accent)
        : named == decisions.length
        ? (Icons.change_circle, status.ok.accent)
        : kept == 0 && named == 0
        ? (Icons.cancel, status.alert.accent)
        : (Icons.rule, theme.colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        Spacing.s8,
        Spacing.s8,
        Spacing.s4,
        Spacing.s8,
      ),
      child: Row(
        children: [
          SpeciesReviewCrop(
            key: ValueKey(
              'species_review_crop_${row.key}_${items.first.media.id}',
            ),
            item: items.first,
            label: reviewCropLabel(
              context,
              row: row,
              name: name,
              edits: edits,
              index: 0,
              nameOf: nameOf,
            ),
            decision: null,
            onTap: () => onOpen(0),
          ),
          const SizedBox(width: Spacing.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(name, style: theme.textTheme.titleSmall),
                const SizedBox(height: Spacing.s2),
                Row(
                  children: [
                    Icon(icon, size: kReviewBadge, color: color),
                    const SizedBox(width: Spacing.s4),
                    // Flexible: "Tagged on 12 of 15" in a long language
                    // wraps rather than pushing Undo off a small phone.
                    Flexible(
                      child: Text(result, style: theme.textTheme.labelLarge),
                    ),
                  ],
                ),
              ],
            ),
          ),
          TextButton(
            key: ValueKey('species_review_undo_${row.key}'),
            onPressed: onUndo,
            child: Text(context.l10n.speciesReview_undo),
          ),
        ],
      ),
    );
  }
}
