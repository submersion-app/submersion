import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';

import 'package:submersion/features/media/domain/entities/diver_dismissal.dart';
import 'package:submersion/features/media/domain/entities/media_person_tag.dart';
import 'package:submersion/features/media/domain/entities/species_tag_chip.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';

/// The species a photo's sitting tagged and untagged (issue #4527).
///
/// Held as edits rather than as the whole list, so they apply to the tags
/// as stored at Save: a tag added on another device during the sitting,
/// which the edits never name, is kept.
@immutable
class SpeciesTagEdits extends Equatable {
  const SpeciesTagEdits({
    this.added = const {},
    this.removed = const {},
    this.confirmed = const {},
    this.changed = const {},
  });

  static const none = SpeciesTagEdits();

  /// Species tagged in the sitting, by species id.
  final Map<String, SpeciesTagChip> added;

  /// Stored species untagged in the sitting.
  final Set<String> removed;

  /// Stored tags the app applied that the diver confirmed in the sitting
  /// (issue #4727), by species id.
  final Set<String> confirmed;

  /// Stored tags the sitting changed to another species (issue #5884), by
  /// the stored species id. Each chip names the new species and carries the
  /// old one in [SpeciesTagChip.changedFrom], so Save rewrites the tag.
  final Map<String, SpeciesTagChip> changed;

  bool get isEmpty =>
      added.isEmpty && removed.isEmpty && confirmed.isEmpty && changed.isEmpty;

  /// The stored species ids the chip shown for [speciesId] was changed
  /// from: one, or several when two stored tags were changed to the same
  /// species.
  List<String> _changedOriginsOf(String speciesId) => [
    for (final entry in changed.entries)
      if (entry.value.speciesId == speciesId) entry.key,
  ];

  /// These edits with the app's tag of [speciesId] confirmed.
  SpeciesTagEdits confirming(String speciesId) {
    final origins = _changedOriginsOf(speciesId);
    if (origins.isNotEmpty) {
      return SpeciesTagEdits(
        added: added,
        removed: removed,
        confirmed: confirmed,
        changed: {
          for (final entry in changed.entries)
            entry.key: origins.contains(entry.key)
                ? entry.value.copyWith(unconfirmed: false)
                : entry.value,
        },
      );
    }
    return SpeciesTagEdits(
      added: added,
      removed: {...removed}..remove(speciesId),
      confirmed: {...confirmed, speciesId},
      changed: changed,
    );
  }

  /// These edits with the tag shown as [shown] changed to the species of
  /// [to] (issue #5884). A tag the sitting added is replaced; a stored tag
  /// is held as changed, keeping its confirmed state; changing a changed tag
  /// again, or back to its stored species, leaves one edit or none, and a
  /// confirm the sitting gave the tag, before or after the change, still
  /// holds ([stored] says whether the stored tag needs one). A stored tag
  /// changed to the species another tag is already changed to is held too,
  /// so Save merges the two tags and keeps their notes; the photo shows the
  /// species once.
  ///
  /// A chip that stands for a changed tag and a tag of its species the
  /// photo keeps ([stored], as stored now) or the sitting added moves them
  /// all: every tag it stands for ends as [to].
  SpeciesTagEdits changing(
    SpeciesTagChip shown,
    SpeciesTagChip to, {
    List<SpeciesTagChip> stored = const [],
  }) {
    final fromId = shown.speciesId;
    if (to.speciesId == fromId) return this;
    final origins = _changedOriginsOf(fromId);
    final keptHere = origins.isNotEmpty ? _keptUnder(fromId, stored) : null;
    if (origins.isEmpty && added.containsKey(fromId)) {
      // Another tag is already changed to this species: the photo then has
      // it once, so the tag the sitting added just goes.
      final taken = changed.values.any((e) => e.speciesId == to.speciesId);
      final nextAdded = {...added}..remove(fromId);
      if (!taken) nextAdded[to.speciesId] = to;
      return SpeciesTagEdits(
        added: nextAdded,
        removed: removed,
        confirmed: confirmed,
        changed: changed,
      );
    }
    final nextChanged = {...changed};
    final nextConfirmed = {...confirmed};
    for (final origin in origins.isEmpty ? [fromId] : origins) {
      final held = changed[origin];
      final unconfirmed = held != null
          ? held.unconfirmed
          : shown.unconfirmed && !confirmed.contains(origin);
      nextChanged.remove(origin);
      // A confirm of the stored tag stays: changed back, it still holds.
      if (to.speciesId != origin) {
        nextChanged[origin] = to.copyWith(
          changedFrom: origin,
          unconfirmed: unconfirmed,
        );
      } else if (held != null && !held.unconfirmed) {
        // So does one given to the change: the tag is the same.
        nextConfirmed.addAll(_confirmingStored(origin, stored));
      }
    }
    // The stored tag the chip was merged onto moves with it.
    if (keptHere?.stored case final target?) {
      nextChanged[fromId] = to.copyWith(
        changedFrom: fromId,
        unconfirmed: target.unconfirmed && !confirmed.contains(fromId),
      );
    }
    return SpeciesTagEdits(
      // So does a tag of the species the sitting added: [to] stands for it.
      added: keptHere?.added ?? false ? ({...added}..remove(fromId)) : added,
      removed: removed,
      confirmed: nextConfirmed,
      changed: nextChanged,
    );
  }

  /// [speciesId] when [stored] holds it as a tag the diver has not
  /// confirmed, so that a confirm the sitting gave it is held; else none.
  Set<String> _confirmingStored(
    String speciesId,
    List<SpeciesTagChip> stored,
  ) =>
      stored.where((s) => s.speciesId == speciesId).firstOrNull?.unconfirmed ??
          false
      ? {speciesId}
      : const {};

  /// The tags of [speciesId] that the chip of a tag changed to it also
  /// stands for: the stored one the photo keeps (not untagged, not changed
  /// away), and whether the sitting added one.
  ({SpeciesTagChip? stored, bool added}) _keptUnder(
    String speciesId,
    List<SpeciesTagChip> stored,
  ) => (
    stored: removed.contains(speciesId) || changed.containsKey(speciesId)
        ? null
        : stored.where((s) => s.speciesId == speciesId).firstOrNull,
    added: added.containsKey(speciesId),
  );

  /// These edits with [chip] tagged or untagged, against [stored] as it is
  /// now. Untagging one the sitting added, or tagging back one it removed,
  /// leaves no edit behind; one the store has meanwhile tagged or untagged
  /// itself is still left the way the diver asked.
  SpeciesTagEdits toggled(
    SpeciesTagChip chip, {
    required bool tagged,
    required List<SpeciesTagChip> stored,
  }) {
    final id = chip.speciesId;
    final origins = _changedOriginsOf(id);
    if (origins.isNotEmpty) {
      // A tag changed in the sitting: untagging it removes the stored tags
      // it came from, and a tag of its species the photo keeps or the
      // sitting added, which the chip stands for too; tagging it again
      // changes nothing.
      if (tagged) return this;
      final kept = _keptUnder(id, stored);
      final gone = {...origins, if (kept.stored != null) id};
      return SpeciesTagEdits(
        added: kept.added ? ({...added}..remove(id)) : added,
        removed: {...removed, ...gone},
        confirmed: confirmed.difference(gone),
        changed: {
          for (final entry in changed.entries)
            if (!origins.contains(entry.key)) entry.key: entry.value,
        },
      );
    }
    if (changed.containsKey(id)) {
      if (!tagged) {
        // A tag of it the sitting added (another one changed to it) goes;
        // the stored tag stays changed.
        if (!added.containsKey(id)) return this;
        return SpeciesTagEdits(
          added: {...added}..remove(id),
          removed: removed,
          confirmed: confirmed,
          changed: changed,
        );
      }
      // The stored species a tag was changed away from, tagged again (a
      // dive's sighting chip, a suggestion, the picker): a tag of its own
      // next to the changed one, which keeps its change. Changing that tag
      // back is what undoes it.
      if (added.containsKey(id)) return this;
      return SpeciesTagEdits(
        added: {...added, id: chip},
        removed: removed,
        confirmed: confirmed,
        changed: changed,
      );
    }
    final storedChip = stored.where((s) => s.speciesId == id).firstOrNull;
    final isStored = storedChip != null;
    final nextAdded = {...added}..remove(id);
    final nextRemoved = {...removed}..remove(id);
    if (tagged && !isStored) nextAdded[id] = chip;
    if (!tagged && isStored) nextRemoved.add(id);
    return SpeciesTagEdits(
      added: nextAdded,
      removed: nextRemoved,
      // Named by hand over the app's own tag of it (a fish named from a
      // video frame, the picker): the diver's now (issue #4727).
      confirmed: !tagged
          ? ({...confirmed}..remove(id))
          : storedChip?.unconfirmed ?? false
          ? {...confirmed, id}
          : confirmed,
      changed: changed,
    );
  }

  /// [stored] without the untagged species, a changed tag in the place of
  /// the one it came from, then the tagged ones it does not have already.
  List<SpeciesTagChip> applyTo(List<SpeciesTagChip> stored) {
    final ids = {for (final chip in stored) chip.speciesId};
    final storedById = {for (final chip in stored) chip.speciesId: chip};
    final live = {
      for (final entry in changed.entries)
        if (ids.contains(entry.key) && !removed.contains(entry.key))
          entry.key: entry.value,
    };
    final absorbed = {for (final chip in live.values) chip.speciesId};
    final kept = <SpeciesTagChip>[];
    // Where a changed tag's new species is shown already, when two stored
    // tags were changed to it: shown once, naming both origins.
    final shownAt = <String, int>{};
    for (final chip in stored) {
      if (removed.contains(chip.speciesId)) continue;
      final renamed = live[chip.speciesId];
      if (renamed != null) {
        final at = shownAt[renamed.speciesId];
        if (at != null) {
          final first = kept[at];
          kept[at] = first.copyWith(
            alsoChangedFrom: [...first.alsoChangedFrom, chip.speciesId],
            unconfirmed: first.unconfirmed && renamed.unconfirmed,
          );
          continue;
        }
        shownAt[renamed.speciesId] = kept.length;
        // The new species is stored too, kept, and not itself changed away:
        // Save merges the two tags, which then counts as confirmed unless
        // both are unconfirmed.
        final target = storedById[renamed.speciesId];
        final mergesStored =
            target != null &&
            !removed.contains(renamed.speciesId) &&
            !live.containsKey(renamed.speciesId);
        final targetUnconfirmed =
            target != null &&
            target.unconfirmed &&
            !confirmed.contains(target.speciesId) &&
            !added.containsKey(target.speciesId);
        // A tag of the new species the sitting added by hand: the diver's.
        final handAdded = added.containsKey(renamed.speciesId);
        kept.add(
          renamed.copyWith(
            mergesStored: mergesStored,
            unconfirmed:
                renamed.unconfirmed &&
                !handAdded &&
                (!mergesStored || targetUnconfirmed),
          ),
        );
        continue;
      }
      // The tag changed to this species takes the place of the stored one;
      // Save merges the two.
      if (absorbed.contains(chip.speciesId)) continue;
      // Confirmed in the sitting, or tagged by hand while the app's own
      // tag of it landed underneath: the diver's either way.
      kept.add(
        confirmed.contains(chip.speciesId) || added.containsKey(chip.speciesId)
            ? chip.copyWith(unconfirmed: false)
            : chip,
      );
    }
    final have = {for (final chip in kept) chip.speciesId};
    return [
      ...kept,
      for (final chip in added.values)
        if (!have.contains(chip.speciesId)) chip,
    ];
  }

  /// These edits less the ones [stored] has made moot: a species tagged
  /// that is stored already (unless its stored tag is changed away or
  /// untagged in the sitting, so the add is a tag of its own), or untagged
  /// that is no longer stored.
  SpeciesTagEdits prunedTo(List<SpeciesTagChip> stored) {
    final ids = {for (final chip in stored) chip.speciesId};
    return SpeciesTagEdits(
      added: {
        for (final entry in added.entries)
          if (!ids.contains(entry.key) ||
              changed.containsKey(entry.key) ||
              removed.contains(entry.key))
            entry.key: entry.value,
      },
      removed: removed.intersection(ids),
      // A species tagged by hand that the app tagged underneath meanwhile
      // is now stored: the add becomes a confirm of the app's tag.
      confirmed: {
        for (final chip in stored)
          if (chip.unconfirmed &&
              (confirmed.contains(chip.speciesId) ||
                  added.containsKey(chip.speciesId)))
            chip.speciesId,
      },
      // A change whose stored tag is gone (removed on another device) is
      // dropped.
      changed: {
        for (final entry in changed.entries)
          if (ids.contains(entry.key)) entry.key: entry.value,
      },
    );
  }

  @override
  List<Object?> get props => [added, removed, confirmed, changed];
}

/// The people a photo's sitting tagged, moved, re-assigned and removed
/// (issue #4527). Held as edits for the reason [SpeciesTagEdits] is.
@immutable
class PersonTagEdits extends Equatable {
  const PersonTagEdits({
    this.added = const [],
    this.changed = const {},
    this.removed = const {},
  });

  static const none = PersonTagEdits();

  /// Tags made in the sitting, each with a local id until Save stores it.
  final List<MediaPersonChip> added;

  /// Stored tags as the sitting changed them, by tag id.
  final Map<String, MediaPersonChip> changed;

  /// Stored tags the sitting removed.
  final Set<String> removed;

  bool get isEmpty => added.isEmpty && changed.isEmpty && removed.isEmpty;

  /// These edits with [chip] tagged. A tag of the same person that
  /// [isDuplicatePersonTag] counts as the same tag is moved to the new spot
  /// instead, and a tag without a spot adds nothing to one already there, as
  /// `MediaPeopleRepository.addTag` does.
  PersonTagEdits add(
    MediaPersonChip chip, {
    required List<MediaPersonChip> stored,
    required bool isVideo,
  }) {
    final tag = chip.tag;
    for (final shown in applyTo(stored)) {
      final other = shown.tag;
      if (other.buddyId != tag.buddyId || other.diverId != tag.diverId) {
        continue;
      }
      final same = isDuplicatePersonTag(
        isVideo: isVideo,
        aPositionMs: other.videoPosition?.inMilliseconds,
        aHasBox: other.box != null,
        bPositionMs: tag.videoPosition?.inMilliseconds,
        bHasBox: tag.box != null,
      );
      if (!same) continue;
      if (tag.box == null) return this;
      return change(
        shown.copyWith(
          tag: other.copyWith(
            box: tag.box,
            videoPosition: isVideo ? tag.videoPosition : null,
          ),
        ),
        stored: stored,
      );
    }
    return PersonTagEdits(
      added: [...added, chip],
      changed: changed,
      removed: removed,
    );
  }

  /// These edits with the tag of [chip]'s id changed to [chip]. A stored tag
  /// changed back to how it is stored leaves no edit.
  PersonTagEdits change(
    MediaPersonChip chip, {
    required List<MediaPersonChip> stored,
  }) {
    final id = chip.tag.id;
    final at = added.indexWhere((a) => a.tag.id == id);
    if (at >= 0) {
      return PersonTagEdits(
        added: [...added]..[at] = chip,
        changed: changed,
        removed: removed,
      );
    }
    final original = stored.where((s) => s.tag.id == id).firstOrNull;
    final nextChanged = {...changed};
    if (original != null && samePersonTag(original.tag, chip.tag)) {
      nextChanged.remove(id);
    } else {
      nextChanged[id] = chip;
    }
    return PersonTagEdits(added: added, changed: nextChanged, removed: removed);
  }

  /// These edits with the tag [tagId] removed. Removing a tag the sitting
  /// added leaves no edit.
  PersonTagEdits remove(String tagId, {required List<MediaPersonChip> stored}) {
    if (added.any((a) => a.tag.id == tagId)) {
      return PersonTagEdits(
        added: [
          for (final a in added)
            if (a.tag.id != tagId) a,
        ],
        changed: changed,
        removed: removed,
      );
    }
    return PersonTagEdits(
      added: added,
      changed: {...changed}..remove(tagId),
      removed: {...removed, tagId},
    );
  }

  /// [stored] with these edits: removed tags gone, changed ones as changed
  /// (a change to a tag no longer stored is dropped), then the added ones.
  List<MediaPersonChip> applyTo(List<MediaPersonChip> stored) => [
    for (final chip in stored)
      if (!removed.contains(chip.tag.id)) changed[chip.tag.id] ?? chip,
    ...added,
  ];

  /// These edits less the ones [stored] has made moot: a removal or change
  /// of a tag no longer stored, or a change the stored tag now matches.
  PersonTagEdits prunedTo(List<MediaPersonChip> stored) {
    final byId = {for (final chip in stored) chip.tag.id: chip.tag};
    return PersonTagEdits(
      added: added,
      changed: {
        for (final entry in changed.entries)
          if (byId[entry.key] case final tag?
              when !samePersonTag(tag, entry.value.tag))
            entry.key: entry.value,
      },
      removed: removed.intersection(byId.keys.toSet()),
    );
  }

  @override
  List<Object?> get props => [added, changed, removed];
}

/// The photo's own tags (#1970) a sitting added and removed (issue #4527),
/// held as edits for the reason [SpeciesTagEdits] is.
@immutable
class MediaTagEdits extends Equatable {
  const MediaTagEdits({this.added = const {}, this.removed = const {}});

  static const none = MediaTagEdits();

  /// Tags added in the sitting, by tag id.
  final Map<String, Tag> added;

  /// Stored tags removed in the sitting.
  final Set<String> removed;

  bool get isEmpty => added.isEmpty && removed.isEmpty;

  /// The edits that turn [stored] into [chosen], as the tag sheet hands back
  /// the whole set.
  factory MediaTagEdits.between(List<Tag> stored, List<Tag> chosen) {
    final had = {for (final tag in stored) tag.id};
    final has = {for (final tag in chosen) tag.id};
    return MediaTagEdits(
      added: {
        for (final tag in chosen)
          if (!had.contains(tag.id)) tag.id: tag,
      },
      removed: had.difference(has),
    );
  }

  /// [stored] without the removed tags, then the added ones it does not
  /// have already.
  List<Tag> applyTo(List<Tag> stored) {
    final kept = [
      for (final tag in stored)
        if (!removed.contains(tag.id)) tag,
    ];
    final have = {for (final tag in kept) tag.id};
    return [
      ...kept,
      for (final tag in added.values)
        if (!have.contains(tag.id)) tag,
    ];
  }

  /// These edits less the ones [stored] has made moot, as
  /// [SpeciesTagEdits.prunedTo] does.
  MediaTagEdits prunedTo(List<Tag> stored) {
    final ids = {for (final tag in stored) tag.id};
    return MediaTagEdits(
      added: {
        for (final entry in added.entries)
          if (!ids.contains(entry.key)) entry.key: entry.value,
      },
      removed: removed.intersection(ids),
    );
  }

  @override
  List<Object?> get props => [added, removed];
}

/// The gear a photo's sitting linked and unlinked (issue #5046), by
/// equipment id, held as edits for the reason [SpeciesTagEdits] is: a link
/// made on another device during the sitting, which the edits never name,
/// is kept at Save.
@immutable
class MediaGearEdits extends Equatable {
  const MediaGearEdits({this.added = const {}, this.removed = const {}});

  static const none = MediaGearEdits();

  /// Gear linked in the sitting.
  final Set<String> added;

  /// Stored links removed in the sitting.
  final Set<String> removed;

  bool get isEmpty => added.isEmpty && removed.isEmpty;

  /// The edits that turn [stored] into [chosen], as the gear sheet hands
  /// back the whole set.
  factory MediaGearEdits.between(List<String> stored, List<String> chosen) {
    final had = stored.toSet();
    final has = chosen.toSet();
    return MediaGearEdits(
      added: has.difference(had),
      removed: had.difference(has),
    );
  }

  /// [stored] without the removed links, then the added ones it does not
  /// have already.
  List<String> applyTo(List<String> stored) {
    final kept = [
      for (final id in stored)
        if (!removed.contains(id)) id,
    ];
    return [
      ...kept,
      for (final id in added)
        if (!kept.contains(id)) id,
    ];
  }

  /// These edits less the ones [stored] has made moot.
  MediaGearEdits prunedTo(List<String> stored) {
    final ids = stored.toSet();
    return MediaGearEdits(
      added: added.difference(ids),
      removed: removed.intersection(ids),
    );
  }

  @override
  List<Object?> get props => [added, removed];
}

/// Whether [a] and [b] name the same person at the same spot and moment;
/// their ids and timestamps aside.
bool samePersonTag(MediaPersonTag a, MediaPersonTag b) =>
    a.buddyId == b.buddyId &&
    a.diverId == b.diverId &&
    a.box == b.box &&
    a.videoPosition == b.videoPosition;

/// The found divers a photo's sitting asked not to be asked about (issue
/// #5887). A dismissal is only ever added; Save writes the new ones.
@immutable
class DiverDismissalEdits extends Equatable {
  const DiverDismissalEdits({this.added = const []});

  static const none = DiverDismissalEdits();

  final List<DiverDismissal> added;

  bool get isEmpty => added.isEmpty;

  /// These edits with [dismissal] held.
  DiverDismissalEdits add(DiverDismissal dismissal) =>
      DiverDismissalEdits(added: [...added, dismissal]);

  /// [stored] with the held dismissals after it.
  List<DiverDismissal> applyTo(List<DiverDismissal> stored) => [
    ...stored,
    for (final d in added)
      if (!stored.any((s) => s.id == d.id)) d,
  ];

  /// These edits less any the store now holds, as `PersonTagEdits.prunedTo`
  /// does.
  DiverDismissalEdits prunedTo(List<DiverDismissal> stored) {
    final kept = [
      for (final d in added)
        if (!stored.any((s) => s.id == d.id)) d,
    ];
    if (kept.length == added.length) return this;
    return kept.isEmpty ? none : DiverDismissalEdits(added: kept);
  }

  @override
  List<Object?> get props => [added];
}
