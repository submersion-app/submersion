import 'package:flutter/widgets.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_browser_routes.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_catalogue_start.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_first_stage_sitting.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The gear editor's Browse (issue #5301): opens the catalogue browser on
/// the item's type, narrowed by the brand (when it names a maker of that
/// type) and the model typed so far, and
/// reviews the model the diver picks. An existing item stays its own type
/// (its header retypes it); a new item takes the picked model's type when
/// the diver applies the review. Nothing changes until then.
Future<void> pickGearFromCatalogue(
  BuildContext context,
  WidgetRef ref,
  EditSession<EquipmentItem> session,
) async {
  final EquipmentCatalogue catalogue;
  try {
    catalogue = await ref.read(equipmentCatalogueProvider.future);
  } catch (_) {
    return;
  }
  if (!context.mounted || session.isDisposed) return;
  final working = session.working;
  final isNew = session.isNew;
  final brandKey = catalogueNameKey(working.brand ?? '');
  String? maker;
  for (final MapEntry(key: name, value: keys)
      in catalogue.manufacturerKeys(working.type).entries) {
    if (brandKey.isNotEmpty && keys.contains(brandKey)) maker = name;
  }
  final record = await pickFromCatalogue(
    context,
    type: working.type,
    typeLocked: !isNew,
    maker: maker,
    words: working.model,
  );
  if (record == null || !context.mounted || session.isDisposed) return;
  final List<EquipmentItem> firstStages;
  try {
    firstStages = await firstStagesInSitting(
      session,
      ref.read,
      as: record.type,
    );
  } catch (_) {
    return;
  }
  if (!context.mounted || session.isDisposed) return;
  await reviewPickedCatalogueRecord(
    context,
    session,
    record,
    catalogue: catalogue,
    firstStages: firstStages,
    // Retyped as the header's type picker does: a parent the new type
    // cannot be fitted to is dropped with it.
    beforeHold: isNew && record.type != session.working.type
        ? () => session
            ..set(gearTypeField, record.type)
            ..set(
              gearParentField,
              gearParentAfterType(
                record.type,
                session.valueOf(gearParentField),
                ref.read(activeEquipmentProvider).valueOrNull,
              ),
            )
        : null,
  );
}
