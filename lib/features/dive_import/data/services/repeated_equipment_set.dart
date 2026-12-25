import 'package:submersion/features/equipment/domain/entities/equipment_set.dart';

/// The diver's set that an imported set repeats, or null when none does
/// and the import creates the set (#5944).
///
/// A name alone does not make two sets one: a backup's "Travel" set may
/// hold other gear than the diver's own "Travel" set, and reusing that one
/// would drop the backup's members and point its dives at gear the set does
/// not hold. So the existing set must also hold exactly [equipmentIds] and
/// include exactly [includedSetIds], both already mapped to stored ids, as
/// it does when the same logbook is imported again. Names match without
/// regard to case or outer spaces.
EquipmentSet? repeatedEquipmentSet(
  Iterable<EquipmentSet> existing, {
  required String name,
  required Iterable<String> equipmentIds,
  required Iterable<String> includedSetIds,
}) {
  final key = _nameKey(name);
  final items = equipmentIds.toSet();
  final includes = includedSetIds.toSet();
  for (final set in existing) {
    if (_nameKey(set.name) == key &&
        _sameIds(set.equipmentIds, items) &&
        _sameIds(set.includedSetIds, includes)) {
      return set;
    }
  }
  return null;
}

String _nameKey(String name) => name.trim().toLowerCase();

bool _sameIds(Iterable<String> stored, Set<String> imported) {
  final ids = stored.toSet();
  return ids.length == imported.length && ids.containsAll(imported);
}
