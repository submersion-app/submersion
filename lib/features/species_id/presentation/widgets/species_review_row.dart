import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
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

/// One species on one dive (issue #4727): its name, Yes or No for all its
/// photos, and every photo as a crop that opens the preview (issue #5340).
class SpeciesReviewRowTile extends ConsumerWidget {
  const SpeciesReviewRowTile({
    super.key,
    required this.row,
    required this.edits,
    required this.onRow,
    required this.onAnother,
    required this.onOpen,
  });

  final ReviewRow row;
  final SpeciesReviewEdits edits;

  /// Yes or No for every photo not yet answered; null undoes the row.
  final void Function(bool? keep) onRow;

  /// Another species for every photo not yet answered (issue #5854).
  final VoidCallback onAnother;

  /// Opens the preview at a photo, by its place in [reviewOrder].
  final void Function(int index) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final names = packNamesNow(ref);
    return LayoutBuilder(
      builder: (context, constraints) => _build(
        context,
        names,
        narrow: constraints.maxWidth < kReviewRowNarrow,
      ),
    );
  }

  Widget _build(BuildContext context, PackNames names, {required bool narrow}) {
    final l10n = context.l10n;
    final name = reviewRowName(l10n, row, names);
    final result = reviewRowResult(
      l10n,
      row,
      edits,
      nameOf: (named) => namedSpeciesName(l10n, named, names),
    );
    final actions = result != null
        ? _Settled(
            label: result,
            onUndo: () => onRow(null),
            undoKey: ValueKey('species_review_undo_${row.key}'),
          )
        : _Buttons(
            keepKey: ValueKey('species_review_keep_${row.key}'),
            dropKey: ValueKey('species_review_drop_${row.key}'),
            anotherKey: ValueKey('species_review_another_${row.key}'),
            dropTooltip: l10n.speciesReview_notSpecies(name),
            anotherTooltip: l10n.speciesReview_anotherTooltip(name),
            onKeep: () => onRow(true),
            onDrop: () => onRow(false),
            onAnother: onAnother,
          );
    final best = row.best;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          key: ValueKey('species_review_row_${row.key}_${best.media.id}'),
          title: Text(name),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_counts(l10n, row)),
              RecordedNearbyLine(
                request: _nearbyRequest(best),
                gbifKeys: row.gbifKeys,
                catalogId: row.species?.id ?? row.candidate?.catalogId,
              ),
              // On a phone the buttons go under the text, which keeps the
              // row's width for the species' name.
              if (narrow)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: actions,
                ),
            ],
          ),
          trailing: narrow ? null : actions,
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            Spacing.s16,
            0,
            Spacing.s16,
            Spacing.s8,
          ),
          child: SpeciesReviewStrip(
            row: row,
            name: name,
            edits: edits,
            onOpen: onOpen,
            nameOf: (named) => namedSpeciesName(l10n, named, names),
          ),
        ),
      ],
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

/// Narrower than this, a row's buttons go under its text (issue #5127): on
/// a phone they took the width a long species name needs.
const double kReviewRowNarrow = 520;

class _Buttons extends StatelessWidget {
  const _Buttons({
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
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      TextButton(
        key: keepKey,
        onPressed: onKeep,
        child: Text(context.l10n.speciesReview_yes),
      ),
      Tooltip(
        message: dropTooltip,
        child: TextButton(
          key: dropKey,
          onPressed: onDrop,
          child: Text(context.l10n.speciesReview_no),
        ),
      ),
      // Flexible: a long translation wraps rather than pushing the row's
      // buttons off a small phone.
      Flexible(
        child: Tooltip(
          message: anotherTooltip,
          child: TextButton(
            key: anotherKey,
            onPressed: onAnother,
            child: Text(
              context.l10n.speciesReview_another,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    ],
  );
}

class _Settled extends StatelessWidget {
  const _Settled({required this.label, required this.onUndo, this.undoKey});

  final String label;
  final VoidCallback onUndo;
  final Key? undoKey;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      // Flexible: "Tagged on 12 of 15" in a long language wraps rather than
      // pushing Undo off a small phone.
      Flexible(
        child: Text(label, style: Theme.of(context).textTheme.labelLarge),
      ),
      TextButton(
        key: undoKey,
        onPressed: onUndo,
        child: Text(context.l10n.speciesReview_undo),
      ),
    ],
  );
}
