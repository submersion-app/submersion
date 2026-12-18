import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart'
    as domain;

/// Carries a dive computer's change of model to its gear item [itemId]
/// (issue #5877), returning whether the item was written.
///
/// A Shearwater Perdix AI advertises plain "Perdix", so it is saved, and its
/// item seeded, as an original Perdix. The download relabels the computer to
/// the model the device reports ([fromModel] to [toModel]); the item, which
/// the Firmware card matches against the catalogue, follows only while it
/// still holds what the app gave it. Its model must still be [fromModel],
/// and its name moves only while it is still the default one, the maker then
/// [fromModel]. A model or name the diver typed is kept.
Future<bool> carryComputerRelabelToItem(
  AppDatabase db, {
  required String itemId,
  required String? manufacturer,
  required String? fromModel,
  required String? toModel,
  required int now,
}) async {
  final from = _key(fromModel);
  final to = toModel?.trim() ?? '';
  if (from.isEmpty || to.isEmpty || from == _key(to)) return false;

  final item = await (db.select(
    db.equipment,
  )..where((t) => t.id.equals(itemId))).getSingleOrNull();
  if (item == null ||
      item.type != EquipmentType.computer.name ||
      _key(item.model) != from) {
    return false;
  }

  final defaultName = domain.DiveComputer.fullNameOf(
    item.name,
    manufacturer,
    fromModel?.trim(),
  );
  final hadDefaultName = item.name.trim() == defaultName;
  await (db.update(db.equipment)..where((t) => t.id.equals(itemId))).write(
    EquipmentCompanion(
      model: Value(to),
      name: hadDefaultName
          ? Value(domain.DiveComputer.fullNameOf(item.name, manufacturer, to))
          : const Value.absent(),
      updatedAt: Value(now),
    ),
  );
  return true;
}

String _key(String? value) => value?.trim().toLowerCase() ?? '';
