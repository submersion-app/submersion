import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/media/data/services/sighting_species_changer.dart';

/// The sitting's [current] sightings with [updated] saved over the row that
/// has its id (issue #5884).
///
/// When the edit gives the row the species another row of the list already
/// has, the two are combined right away by [mergeSightings], so the list
/// never holds two rows of one species, not even until Save. Which row
/// survives:
///
/// - the dive's stored row of the species ([storedTwinId] is the twin), or a
///   twin while the edited row is not stored: the twin, with the edit folded
///   in;
/// - otherwise (only the edited row is known to be stored): the edited row,
///   with the twin folded in.
///
/// The survivor lists the absorbed row in [Sighting.mergedSightingIds],
/// together with the rows that one had absorbed, so Save merges the stored
/// rows in the store and moves their photo tags to the survivor; a plain
/// delete would drop them. An absorbed row that was never stored is simply
/// gone.
///
/// A row that is gone from [current] (a refresh replaced the list while the
/// edit was open) is not written back: [current] is returned as it is.
List<Sighting> applyEditedSighting(
  List<Sighting> current,
  Sighting updated, {
  required bool editedStored,
  String? storedTwinId,
}) {
  final index = current.indexWhere((s) => s.id == updated.id);
  if (index < 0) return current;
  final twinIndex = current.indexWhere(
    (s) => s.id != updated.id && s.speciesId == updated.speciesId,
  );
  final replaced = [...current]..[index] = updated;
  if (twinIndex < 0 || current[index].speciesId == updated.speciesId) {
    return replaced;
  }
  final twin = current[twinIndex];
  final twinSurvives = !editedStored || storedTwinId == twin.id;
  final (keepIndex, keep, absorbed) = twinSurvives
      ? (twinIndex, twin, updated)
      : (index, updated, twin);
  replaced[keepIndex] = mergeSightings(keep, absorbed).copyWith(
    mergedSightingIds: {
      ...keep.mergedSightingIds,
      ...absorbed.mergedSightingIds,
      absorbed.id,
    },
  );
  final dropIndex = twinSurvives ? index : twinIndex;
  return [
    for (final (i, s) in replaced.indexed)
      if (i != dropIndex) s,
  ];
}
