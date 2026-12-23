import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/catalogue/gear_value_estimate.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/first_stage_spec_move.dart';
import 'package:submersion/features/equipment/domain/services/first_stage_specs.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_first_stage_sitting.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// What the diver chose in an equipment catalogue review (issue #5118).
sealed class GearCatalogueReviewResult {
  const GearCatalogueReviewResult();
}

/// Apply: link the item and take the ticked fields, by their names.
class GearCatalogueApply extends GearCatalogueReviewResult {
  const GearCatalogueApply(this.ticked);

  final Set<String> ticked;
}

/// The record is not this item.
class GearCatalogueNotThisModel extends GearCatalogueReviewResult {
  const GearCatalogueNotThisModel();
}

/// An item already linked to the record keeps its values and turns down
/// the fields the record offered it (issue #5196).
class GearCatalogueNoThanks extends GearCatalogueReviewResult {
  const GearCatalogueNoThanks();
}

const String _revisionKey = 'gear.catalogue.revision';

/// How many reviews the sitting has applied. The attribute inputs take
/// their values once, so the editor rebuilds them when this moves.
int gearCatalogueRevision(EditSession<EquipmentItem> session) =>
    session.isDisposed ? 0 : session.recall<int>(_revisionKey) ?? 0;

/// Holds in the sitting what the diver chose in the review of [offer]:
/// written only by the editor's Save, gone with a Cancel.
///
/// Apply sets each ticked field, links the item, and records the empty or
/// estimated fields left unticked as declined for the record. A ticked
/// field is set only while it still holds the value the sheet showed beside
/// the record's: a value that changed after the sheet opened stays. A value
/// that now equals the record's is no longer marked an estimate (issue
/// #5145); an estimate left unticked stays one.
///
/// Not this model records that answer, and unlinks an item linked to the
/// record. No thanks declines the empty fields offered ticked, so they are
/// not offered again, and keeps the diver's values over every update.
///
/// What the diver saw of the record is remembered with each answer (issue
/// #5218, [gearAnswersSeeing]); Not this model forgets it.
///
/// [firstStage] is the one first stage of a regulator set (issue #5807):
/// the first-stage values are read from it and held for it, while the link
/// and the answers stay the set's.
void holdGearCatalogueReview(
  EditSession<EquipmentItem> session,
  CatalogueOffer offer,
  GearCatalogueReviewResult result, {
  EquipmentItem? firstStage,
}) {
  if (session.isDisposed || session.isFrozen) return;
  EquipmentAttribute? attributeNow(String key) =>
      firstStage != null && kFirstStageSpecKeys.contains(key)
      ? firstStageInSitting(session, firstStage).attr(key)
      : session.valueOf(gearAttributeField(key));
  final record = offer.record;
  final answers = session.valueOf(gearCatalogueAnswersField);
  switch (result) {
    case GearCatalogueNotThisModel():
      session.set(
        gearCatalogueAnswersField,
        answers.withNotSame(record.id).withoutSeen(record.id),
      );
      // An item linked to the record is not that model after all.
      if (session.valueOf(gearCatalogueIdField) == record.id) {
        session.set(gearCatalogueIdField, null);
      }
    case GearCatalogueNoThanks():
      session.set(
        gearCatalogueAnswersField,
        gearAnswersSeeing(
          answers.withDeclined(record.id, [
            for (final row in offer.rows)
              if (row.startTicked && !row.isUpdate) row.fieldName,
          ]),
          offer,
        ),
      );
    case GearCatalogueApply(:final ticked):
      final forFirstStage = <EquipmentAttribute>[];
      for (final row in offer.rows) {
        if (!ticked.contains(row.fieldName)) continue;
        switch (row.kind) {
          case CatalogueOfferFieldKind.brand:
            if (catalogueComparableText(session.valueOf(gearBrandField)) ==
                row.itemValue) {
              session.set(gearBrandField, record.manufacturer);
            }
          case CatalogueOfferFieldKind.model:
            if (catalogueComparableText(session.valueOf(gearModelField)) ==
                row.itemValue) {
              session.set(gearModelField, record.model);
            }
          case CatalogueOfferFieldKind.attribute:
            final current = attributeNow(row.fieldName);
            final value = record.attributeFor(row.fieldName);
            if (value == null ||
                catalogueComparableValue(current) != row.itemValue) {
              continue;
            }
            if (firstStage != null &&
                kFirstStageSpecKeys.contains(row.fieldName)) {
              forFirstStage.add(value);
              continue;
            }
            session.set(
              gearAttributeField(row.fieldName),
              value.copyWith(
                id: current?.id ?? '',
                equipmentId: session.stored.id,
              ),
            );
        }
      }
      if (firstStage != null) {
        final shown = firstStageInSitting(session, firstStage);
        holdFirstStageSpecs(
          session,
          shown: shown,
          next: withFirstStageValues(shown, forFirstStage),
        );
      }
      final declined = [
        for (final row in offer.rows)
          if (row.startTicked &&
              !row.isUpdate &&
              !ticked.contains(row.fieldName))
            row.fieldName,
      ];
      // A ticked update the sitting no longer holds the shown value for was
      // not taken, so it stays offered.
      Object? now(CatalogueOfferRow row) => switch (row.kind) {
        CatalogueOfferFieldKind.brand => catalogueComparableText(
          session.valueOf(gearBrandField),
        ),
        CatalogueOfferFieldKind.model => catalogueComparableText(
          session.valueOf(gearModelField),
        ),
        CatalogueOfferFieldKind.attribute => catalogueComparableValue(
          attributeNow(row.fieldName),
        ),
      };
      final unsettled = {
        for (final row in offer.updates)
          if (ticked.contains(row.fieldName) && now(row) != row.recordValue)
            row.fieldName,
      };
      // A value the linked model states is that model's own now, even when
      // it equals an estimate taken from a similar one (issue #5145). An
      // estimate the diver kept over the model's figure stays one.
      final settled = record.attributes.keys
          .where(
            (key) =>
                catalogueComparableValue(record.attributeFor(key)) ==
                catalogueComparableValue(attributeNow(key)),
          )
          .fold(answers, (kept, key) => kept.withoutEstimate(key));
      session
        ..set(gearCatalogueIdField, record.id)
        ..set(
          gearCatalogueAnswersField,
          gearAnswersSeeing(
            settled.withDeclined(record.id, declined),
            offer,
            unsettled: unsettled,
          ),
        );
  }
  session.remember(_revisionKey, gearCatalogueRevision(session) + 1);
}

/// Unlinks the item in the sitting: written only by the editor's Save, gone
/// with a Cancel. The values taken from the record stay, as they do with
/// the manufacturer card's Unlink. What the diver saw of the record is
/// forgotten (issue #5218): a later relink starts afresh.
void holdGearCatalogueUnlink(EditSession<EquipmentItem> session) {
  if (session.isDisposed || session.isFrozen) return;
  session
    ..set(gearCatalogueIdField, null)
    ..set(
      gearCatalogueAnswersField,
      session.valueOf(gearCatalogueAnswersField).withSeenOnlyFor(null),
    );
}

/// Takes [estimate] in the sitting (issue #5145): sets the field to the
/// similar model's figure and marks it an estimate, so the item shows it as
/// one until the diver types their own. Written only by the editor's Save.
void holdGearValueEstimate(
  EditSession<EquipmentItem> session,
  GearValueEstimate estimate,
) {
  if (session.isDisposed || session.isFrozen) return;
  final field = gearAttributeField(estimate.key);
  final current = session.valueOf(field);
  session
    ..set(
      field,
      (current ??
              EquipmentAttribute.curated(
                equipmentId: session.stored.id,
                key: estimate.key,
              ))
          .copyWith(valueNum: estimate.value),
    )
    ..set(
      gearCatalogueAnswersField,
      session
          .valueOf(gearCatalogueAnswersField)
          .withEstimate(estimate.key, estimate.source.id, estimate.value),
    );
  session.remember(_revisionKey, gearCatalogueRevision(session) + 1);
}
