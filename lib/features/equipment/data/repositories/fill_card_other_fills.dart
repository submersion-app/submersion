import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';

/// Records [count] fills used from the card [cardId] on no logged dive
/// (issue #6093). Writes and stages that attribute alone: the card's other
/// attributes are neither read nor written, so one that a sync brings in
/// meanwhile is not put back as it was. Does nothing for a card that no
/// longer exists.
Future<void> setOtherFillsUsed(String cardId, int count) async {
  final AppDatabase db = DatabaseService.instance.database;
  final sync = SyncRepository();
  const key = EquipmentAttrKeys.otherFillsUsed;
  final id = EquipmentAttribute.curatedId(cardId, key);
  final changed = await db.transaction(() async {
    final card = await (db.select(
      db.equipment,
    )..where((t) => t.id.equals(cardId))).getSingleOrNull();
    if (card == null) return false;
    final row = await (db.select(
      db.equipmentAttributes,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if ((row?.valueNum ?? 0) == count) return false;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.equipmentAttributes)
        .insertOnConflictUpdate(
          EquipmentAttributesCompanion(
            id: Value(id),
            equipmentId: Value(cardId),
            attrKey: const Value(key),
            valueNum: Value(count.toDouble()),
            createdAt: Value(row?.createdAt ?? now),
            updatedAt: Value(now),
          ),
        );
    await sync.markRecordPending(
      entityType: 'equipmentAttributes',
      recordId: id,
      localUpdatedAt: now,
    );
    return true;
  });
  if (changed) SyncEventBus.notifyLocalChange();
}
