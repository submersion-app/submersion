import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/domain/entities/sighting_abundance.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/media/data/repositories/media_species_repository.dart';

/// What changing a sighting's species would touch (issue #5884), for the
/// confirmation shown before it is made.
class SightingSpeciesChangePreview {
  const SightingSpeciesChangePreview({
    required this.sighting,
    required this.photoTags,
    this.mergesInto,
  });

  /// The sighting as stored.
  final Sighting sighting;

  /// The sighting of the new species the dive already has, which this one
  /// would be merged into; null when the dive has none.
  final Sighting? mergesInto;

  /// How many photo and video tags are linked to the sighting and change
  /// species with it.
  final int photoTags;

  bool get isMerge => mergesInto != null;
}

/// Changes the species a sighting records, with the photo tags linked to it.
///
/// The sighting row keeps its id, amount, time and notes; only its species
/// changes, so sync sees one edit. When the dive already has a sighting of
/// the new species the two become one, as [mergeSightings] defines.
class SightingSpeciesChanger {
  SightingSpeciesChanger({
    SpeciesRepository? species,
    MediaSpeciesRepository? tags,
  }) : _species = species ?? SpeciesRepository(),
       _tags = tags ?? MediaSpeciesRepository();

  final SpeciesRepository _species;
  final MediaSpeciesRepository _tags;

  /// What changing [sightingId] to [speciesId] would do, or null when the
  /// sighting is not stored or already is of that species.
  Future<SightingSpeciesChangePreview?> preview(
    String sightingId,
    String speciesId,
  ) async {
    final sighting = await _species.getSightingById(sightingId);
    if (sighting == null || sighting.speciesId == speciesId) return null;
    return SightingSpeciesChangePreview(
      sighting: sighting,
      mergesInto: await _existing(sighting, speciesId),
      photoTags: (await _tags.tagsForSighting(sightingId)).length,
    );
  }

  /// Changes [sightingId] to [speciesId]. Returns the id of the sighting
  /// that holds the animals afterwards: [sightingId], or the dive's own
  /// sighting of the species when they were merged. Null when there is no
  /// such sighting.
  Future<String?> change(String sightingId, String speciesId) async {
    final sighting = await _species.getSightingById(sightingId);
    if (sighting == null) return null;
    if (sighting.speciesId == speciesId) return sightingId;
    final linked = await _tags.tagsForSighting(sightingId);
    final target = await _existing(sighting, speciesId);

    if (target == null) {
      await _species.setSightingSpecies(sightingId, speciesId);
      for (final tag in linked) {
        await _tags.changeTagSpecies(tagId: tag.id, speciesId: speciesId);
      }
      return sightingId;
    }

    // The dive's sighting of the species keeps its id and absorbs this one.
    // The tags that moved over no longer created a sighting: whether the
    // surviving one was created for a tag is decided by its own tags.
    await _species.updateSighting(mergeSightings(target, sighting));
    for (final tag in linked) {
      await _tags.changeTagSpecies(
        tagId: tag.id,
        speciesId: speciesId,
        relink: true,
        sightingId: target.id,
        createdSighting: false,
      );
    }
    await _species.deleteSighting(sightingId);
    return target.id;
  }

  Future<Sighting?> _existing(Sighting sighting, String speciesId) async {
    for (final other in await _species.getSightingsForDive(sighting.diveId)) {
      if (other.speciesId == speciesId && other.id != sighting.id) return other;
    }
    return null;
  }
}

/// [keep] with [absorbed] merged into it, both of one species on one dive.
///
/// - Amount: `SightingAbundance.combine`. Two exact counts add up; Seen
///   gives way to the other side; otherwise the larger REEF group wins, an
///   exact count first placed in its group.
/// - Notes: both when both are not blank, joined by a line break.
/// - Time: the earlier of the two seen-at seconds; the one that has a time
///   when only one does.
Sighting mergeSightings(Sighting keep, Sighting absorbed) {
  final amount = SightingAbundance.combine(keep.amount, absorbed.amount);
  final notes = [
    for (final n in [keep.notes, absorbed.notes])
      if (n.trim().isNotEmpty) n,
  ].join('\n');
  final times = [?keep.seenAtSeconds, ?absorbed.seenAtSeconds];
  final earliest = times.isEmpty ? null : times.reduce((a, b) => a < b ? a : b);
  return keep.copyWith(
    abundance: amount.abundance,
    count: amount.count,
    notes: notes,
    seenAtSeconds: earliest,
    clearSeenAt: earliest == null,
  );
}
