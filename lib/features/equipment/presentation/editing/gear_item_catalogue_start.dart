import 'package:flutter/widgets.dart';

import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_catalogue_sitting.dart';
import 'package:submersion/features/equipment/presentation/widgets/gear_catalogue_review_sheet.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// Opens the review of [record] on [session], the way a diver who picked
/// the model would see it (issue #5301): its brand and model start ticked,
/// and nothing reaches the item until the diver applies. Dismissing writes
/// nothing. Used once a new item started from a catalogue model has drawn,
/// and after a pick in the gear editor.
///
/// [beforeHold] runs once the diver applied, before the review is held: a
/// pick into a new item sets the record's type there first, so the
/// attributes it brings belong to that type.
///
/// [firstStages] are the item's, whose values a regulator's record is
/// compared with (issue #5807).
Future<void> reviewPickedCatalogueRecord(
  BuildContext context,
  EditSession<EquipmentItem> session,
  EquipmentCatalogueRecord record, {
  required EquipmentCatalogue catalogue,
  VoidCallback? beforeHold,
  List<EquipmentItem> firstStages = const [],
}) async {
  if (!context.mounted || session.isDisposed || session.isFrozen) return;
  final offer = offerForGear(
    session.working,
    record,
    firstStages: firstStages,
    catalogueDate: catalogue.generatedAt,
    namesTicked: true,
  );
  final result = await showGearCatalogueReview(context, offer);
  if (result == null || session.isDisposed || session.isFrozen) return;
  if (result is GearCatalogueApply) beforeHold?.call();
  holdGearCatalogueReview(
    session,
    offer,
    result,
    firstStage: firstStageFor(record, firstStages),
  );
}
