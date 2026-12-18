import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/media/data/services/sighting_species_changer.dart';

/// The sitting's [current] sightings with [updated] saved over the row that
/// has its id (issue #5884).
///
/// When the edit gives the row the species another row of the list already
/// has, the two are combined right away by [mergeSightings], so the list
/// never holds two rows of one species. Which row survives depends on what
/// is stored, since only a stored row carries photo tags to move:
///
/// - both stored ([editedStored] and [storedTwinId] is the twin): the list
///   keeps both, and Save merges them in the store together with their
///   photo tags;
/// - only the edited row stored: it survives, with the twin folded in;
/// - the edited row not stored: the twin survives, with the edit folded in.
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
  if (editedStored && storedTwinId == twin.id) return replaced;
  if (editedStored) {
    replaced[index] = mergeSightings(updated, twin);
    return [
      for (final (i, s) in replaced.indexed)
        if (i != twinIndex) s,
    ];
  }
  replaced[twinIndex] = mergeSightings(twin, updated);
  return [
    for (final (i, s) in replaced.indexed)
      if (i != index) s,
  ];
}
