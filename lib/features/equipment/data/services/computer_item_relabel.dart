import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart'
    as domain;

/// Carries the relabel a save of [saved] over the [stored] computer makes to
/// the gear item the computer is linked to, and a carried name on to the
/// item's other device records, passing each written row to [stage].
///
/// The save never writes the item link, so [stored] holds the real one; a
/// download's entity may predate a merge or relink.
Future<void> carryRelabelToItemAndDevices(
  AppDatabase db, {
  required DiveComputer stored,
  required DiveComputersCompanion saved,
  required int now,
  required Future<void> Function(String entityType, String id) stage,
}) async {
  final itemId = stored.equipmentId;
  if (itemId == null) return;
  final newName = saved.name.value;
  final carried = await carryComputerRelabelToItem(
    db,
    itemId: itemId,
    fromManufacturer: stored.manufacturer,
    toManufacturer: saved.manufacturer.value,
    fromModel: stored.model,
    toModel: saved.model.value,
    fromName: stored.name,
    toName: newName,
    now: now,
  );
  if (!carried.written) return;
  await stage('equipment', itemId);
  if (!carried.renamed) return;
  final mirrored = await mirrorItemNameToDevices(
    db,
    itemId: itemId,
    name: newName.trim(),
    now: now,
  );
  for (final id in mirrored.computers) {
    await stage('diveComputers', id);
  }
  for (final id in mirrored.transmitters) {
    await stage('transmitters', id);
  }
}

/// Carries a dive computer's relabel to its gear item [itemId] (issue
/// #5877), returning whether the item was written and whether its name was.
///
/// A Shearwater Perdix AI advertises plain "Perdix", so it is saved, and its
/// item seeded, as an original Perdix. The download relabels the computer to
/// the model the device reports ([fromModel] to [toModel]) and, when its
/// name was still the default one, renames it ([fromName] to [toName]).
///
/// The item, which the Firmware card matches against the catalogue, follows
/// only while it still holds what the computer had: its model moves while it
/// is still [fromModel], so a model the diver typed is kept. An empty brand
/// of such an item takes a make the computer had none of. Its name moves
/// while it is still [fromName], whatever became of its model, because a
/// device's item and its computer share one name (issue #3676).
///
/// Only a relabel's own rename is carried: the default name for the old make
/// and model ([fromManufacturer], [fromModel]) to the default for the new
/// ones. A download saves the computer it loaded when it began, so any other
/// name change it carries would be an older name than one the diver gave
/// while it ran.
Future<({bool written, bool renamed})> carryComputerRelabelToItem(
  AppDatabase db, {
  required String itemId,
  required String? fromManufacturer,
  required String? toManufacturer,
  required String? fromModel,
  required String? toModel,
  required String? fromName,
  required String? toName,
  required int now,
}) async {
  final oldModel = fromModel?.trim() ?? '';
  final newModel = toModel?.trim() ?? '';
  final newMake = toManufacturer?.trim() ?? '';
  if (oldModel.isEmpty || newModel.isEmpty) return _nothing;
  final remodeled = _key(oldModel) != _key(newModel);
  // A file import may leave the make in the model ("Shearwater Teric") or
  // out altogether; the first download names it (issue #6331).
  final gainsMake = _key(fromManufacturer).isEmpty && newMake.isNotEmpty;
  if (!remodeled && !gainsMake) return _nothing;

  final item = await (db.select(
    db.equipment,
  )..where((t) => t.id.equals(itemId))).getSingleOrNull();
  if (item == null || item.type != EquipmentType.computer.name) {
    return _nothing;
  }

  final oldName = fromName?.trim() ?? '';
  final newName = toName?.trim() ?? '';
  final sameModel = _key(item.model) == _key(oldModel);
  final takesModel = remodeled && sameModel;
  final takesBrand = gainsMake && sameModel && _key(item.brand).isEmpty;
  final takesName =
      remodeled &&
      oldName.isNotEmpty &&
      newName.isNotEmpty &&
      oldName != newName &&
      oldName ==
          domain.DiveComputer.fullNameOf(
            oldName,
            fromManufacturer,
            fromModel,
          ) &&
      newName ==
          domain.DiveComputer.fullNameOf(newName, toManufacturer, toModel) &&
      item.name.trim() == oldName;
  if (!takesModel && !takesBrand && !takesName) return _nothing;

  await (db.update(db.equipment)..where((t) => t.id.equals(itemId))).write(
    EquipmentCompanion(
      model: takesModel ? Value(newModel) : const Value.absent(),
      brand: takesBrand ? Value(newMake) : const Value.absent(),
      name: takesName ? Value(newName) : const Value.absent(),
      updatedAt: Value(now),
    ),
  );
  return (written: true, renamed: takesName);
}

const _nothing = (written: false, renamed: false);

/// Copies item [itemId]'s new [name] onto every other device record that
/// shares it: the dive computers linked to it and the transmitter rows it
/// labels, as the equipment repository's own mirror does (issue #3676).
/// Only rows that differ are written; returns their ids so the caller can
/// stage them for sync.
Future<({List<String> computers, List<String> transmitters})>
mirrorItemNameToDevices(
  AppDatabase db, {
  required String itemId,
  required String name,
  required int now,
}) async {
  final computers =
      await (db.select(db.diveComputers)..where(
            (t) => t.equipmentId.equals(itemId) & t.name.equals(name).not(),
          ))
          .get();
  for (final c in computers) {
    await (db.update(db.diveComputers)..where((t) => t.id.equals(c.id))).write(
      DiveComputersCompanion(name: Value(name), updatedAt: Value(now)),
    );
  }
  final keys =
      await (db.select(db.transmitters)..where(
            (t) =>
                t.transmitterEquipmentId.equals(itemId) &
                t.label.equals(name).not(),
          ))
          .get();
  for (final k in keys) {
    await (db.update(db.transmitters)..where((t) => t.id.equals(k.id))).write(
      TransmittersCompanion(label: Value(name), updatedAt: Value(now)),
    );
  }
  return (
    computers: [for (final c in computers) c.id],
    transmitters: [for (final k in keys) k.id],
  );
}

String _key(String? value) => value?.trim().toLowerCase() ?? '';
