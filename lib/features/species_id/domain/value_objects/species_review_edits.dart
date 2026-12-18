import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';

import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/species_id/domain/entities/pack_candidate.dart';
import 'package:submersion/features/species_id/domain/entities/species_review.dart';

/// What the diver decided about one media item of a review row.
enum ReviewDecision {
  /// The app's tag is right: it becomes the diver's own.
  confirm,

  /// The app's tag is wrong: it goes, with what it created.
  remove,

  /// The suggested species is right: tagged, as the diver's own.
  add,

  /// The suggestion is wrong: it does not come back for that item.
  dismiss,

  /// The species is wrong, and the diver named the right one (issue
  /// #5854): the item is tagged as that species instead, and the app's
  /// animals of the row's species on it are claimed for it.
  another;

  /// Whether the diver kept the row's species on the item (Confirm or
  /// Add) rather than dropping it (Remove, Dismiss or Another).
  bool get keeps => this == confirm || this == add;
}

/// The species the diver named for an item the app got wrong (issue
/// #5854): one in the catalogue, picked from the search, or one of the
/// app's possible matches, which joins the catalogue only on Save.
@immutable
class NamedSpecies extends Equatable {
  const NamedSpecies.species(Species this.species) : candidate = null;

  const NamedSpecies.candidate(PackCandidate this.candidate) : species = null;

  final Species? species;
  final PackCandidate? candidate;

  /// Whether this is [row]'s own species. A species picked from the
  /// search is by its id alone (the species' own, its tags' or its
  /// candidate's catalogue id): Save tags a pick by its id, so a species of
  /// the diver's own that shares the row's scientific name is another one.
  /// A possible match is also by the GBIF keys the row's suggestions carry,
  /// or by scientific name, ignoring case and surrounding space, as Save
  /// finds a species for a match: a synonym's key is still the species.
  bool namesSpeciesOf(ReviewRow row) {
    final rowIds = {
      ?row.speciesId,
      ?row.candidate?.catalogId,
      for (final i in row.items) ?i.tag?.speciesId,
    };
    final picked = species;
    if (picked != null) return rowIds.contains(picked.id);
    final rowNames = {
      ?_sciKey(row.species?.scientificName),
      ?_sciKey(row.candidate?.scientificName),
    };
    final match = candidate!;
    return row.gbifKeys.contains(match.gbifKey) ||
        (match.catalogId != null && rowIds.contains(match.catalogId)) ||
        rowNames.contains(_sciKey(match.scientificName));
  }

  static String? _sciKey(String? name) {
    final key = name?.trim().toLowerCase();
    return key == null || key.isEmpty ? null : key;
  }

  @override
  List<Object?> get props => [species, candidate];
}

/// What Species to review holds until Save (issue #4727), by row and media
/// item. A media item belongs to one group, so the pair is unique across
/// the whole log.
@immutable
class SpeciesReviewEdits extends Equatable {
  const SpeciesReviewEdits._(this._decisions, [this._named = const {}]);

  /// [decisions], with the species named for those that are [another]
  /// among [named]: a species named is held only with its Another.
  factory SpeciesReviewEdits._with(
    Map<String, ReviewDecision> decisions,
    Map<String, NamedSpecies> named,
  ) => SpeciesReviewEdits._(decisions, {
    for (final e in named.entries)
      if (decisions[e.key] == ReviewDecision.another) e.key: e.value,
  });

  static const none = SpeciesReviewEdits._({});

  final Map<String, ReviewDecision> _decisions;

  /// The species named on each item answered [ReviewDecision.another].
  final Map<String, NamedSpecies> _named;

  bool get isEmpty => _decisions.isEmpty;

  static String _key(String rowKey, String mediaId) => '$rowKey|$mediaId';

  ReviewDecision? decisionFor(String rowKey, String mediaId) =>
      _decisions[_key(rowKey, mediaId)];

  /// The species named for the item, when its answer is Another.
  NamedSpecies? namedFor(String rowKey, String mediaId) =>
      _named[_key(rowKey, mediaId)];

  /// Every item of [row] has a decision.
  bool isRowSettled(ReviewRow row) =>
      row.items.every((i) => _decisions.containsKey(_key(row.key, i.media.id)));

  /// The decision keeping ([keep]) or dropping [item] means: confirm or
  /// remove an app tag, add or dismiss a suggestion.
  static ReviewDecision decisionOf(ReviewItem item, {required bool keep}) =>
      item.isTagged
      ? (keep ? ReviewDecision.confirm : ReviewDecision.remove)
      : (keep ? ReviewDecision.add : ReviewDecision.dismiss);

  /// The row's button: every item of [row] not yet decided is kept or
  /// dropped. A species tagged on some items and suggested on others is
  /// confirmed and added, or removed and dismissed, together.
  SpeciesReviewEdits decideRow(ReviewRow row, {required bool keep}) =>
      SpeciesReviewEdits._with({
        ..._decisions,
        for (final i in row.items)
          if (!_decisions.containsKey(_key(row.key, i.media.id)))
            _key(row.key, i.media.id): decisionOf(i, keep: keep),
      }, _named);

  /// One item's button, in the expanded row.
  SpeciesReviewEdits decideItem(
    ReviewRow row,
    ReviewItem item, {
    required bool keep,
  }) => SpeciesReviewEdits._with({
    ..._decisions,
    _key(row.key, item.media.id): decisionOf(item, keep: keep),
  }, _named);

  /// The row's Another species: every item of [row] not yet decided is
  /// [named]. Naming the row's own species is its Yes.
  SpeciesReviewEdits nameRow(ReviewRow row, NamedSpecies named) {
    if (named.namesSpeciesOf(row)) return decideRow(row, keep: true);
    final open = [
      for (final i in row.items)
        if (!_decisions.containsKey(_key(row.key, i.media.id)))
          _key(row.key, i.media.id),
    ];
    return SpeciesReviewEdits._with(
      {..._decisions, for (final k in open) k: ReviewDecision.another},
      {..._named, for (final k in open) k: named},
    );
  }

  /// One item's Another species, in the preview. Naming the row's own
  /// species is its Yes.
  SpeciesReviewEdits nameItem(
    ReviewRow row,
    ReviewItem item,
    NamedSpecies named,
  ) {
    if (named.namesSpeciesOf(row)) return decideItem(row, item, keep: true);
    final k = _key(row.key, item.media.id);
    return SpeciesReviewEdits._with(
      {..._decisions, k: ReviewDecision.another},
      {..._named, k: named},
    );
  }

  SpeciesReviewEdits undoRow(ReviewRow row) => SpeciesReviewEdits._with({
    for (final e in _decisions.entries)
      if (!row.items.any((i) => e.key == _key(row.key, i.media.id)))
        e.key: e.value,
  }, _named);

  /// These decisions less those on a row and media item [groups] no longer
  /// list: a reload may have settled a row elsewhere, or moved a photo to
  /// another species' row, where it is decided afresh.
  SpeciesReviewEdits prunedTo(List<ReviewGroup> groups) {
    final listed = {
      for (final group in groups)
        for (final row in [...group.tagged, ...group.suggested])
          for (final item in row.items) _key(row.key, item.media.id),
    };
    if (_decisions.keys.every(listed.contains)) return this;
    return SpeciesReviewEdits._with({
      for (final e in _decisions.entries)
        if (listed.contains(e.key)) e.key: e.value,
    }, _named);
  }

  SpeciesReviewEdits undoItem(ReviewRow row, ReviewItem item) =>
      SpeciesReviewEdits._with(
        {..._decisions}..remove(_key(row.key, item.media.id)),
        _named,
      );

  @override
  List<Object?> get props => [_decisions, _named];
}
