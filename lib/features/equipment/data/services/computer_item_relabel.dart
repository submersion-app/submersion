import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';

/// Carries a dive computer's relabel to its gear item [itemId] (issue
/// #5877), returning whether the item was written.
///
/// A Shearwater Perdix AI advertises plain "Perdix", so it is saved, and its
/// item seeded, as an original Perdix. The download relabels the computer to
/// the model the device reports ([fromModel] to [toModel]) and, when its
/// name was still the default one, renames it ([fromName] to [toName]).
///
/// The item, which the Firmware card matches against the catalogue, follows
/// only while it still holds what the computer had: its model moves while it
/// is still [fromModel], so a model the diver typed is kept. Its name moves
/// while it is still [fromName], whatever became of its model, because a
/// device's item and its computer share one name (issue #3676).
Future<bool> carryComputerRelabelToItem(
  AppDatabase db, {
  required String itemId,
  required String? fromModel,
  required String? toModel,
  required String? fromName,
  required String? toName,
  required int now,
}) async {
  final oldModel = fromModel?.trim() ?? '';
  final newModel = toModel?.trim() ?? '';
  final oldName = fromName?.trim() ?? '';
  final newName = toName?.trim() ?? '';
  final modelMoved = oldModel.isNotEmpty && newModel.isNotEmpty;
  final nameMoved = oldName.isNotEmpty && newName.isNotEmpty;
  if (!(modelMoved && _key(oldModel) != _key(newModel)) &&
      !(nameMoved && oldName != newName)) {
    return false;
  }

  final item = await (db.select(
    db.equipment,
  )..where((t) => t.id.equals(itemId))).getSingleOrNull();
  if (item == null || item.type != EquipmentType.computer.name) return false;

  final takesModel =
      modelMoved &&
      _key(oldModel) != _key(newModel) &&
      _key(item.model) == _key(oldModel);
  final takesName =
      nameMoved && oldName != newName && item.name.trim() == oldName;
  if (!takesModel && !takesName) return false;

  await (db.update(db.equipment)..where((t) => t.id.equals(itemId))).write(
    EquipmentCompanion(
      model: takesModel ? Value(newModel) : const Value.absent(),
      name: takesName ? Value(newName) : const Value.absent(),
      updatedAt: Value(now),
    ),
  );
  return true;
}

String _key(String? value) => value?.trim().toLowerCase() ?? '';
