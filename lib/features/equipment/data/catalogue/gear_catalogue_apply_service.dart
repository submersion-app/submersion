import 'package:flutter/foundation.dart' show setEquals;

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_component_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_name_match.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/catalogue/gear_catalogue_apply.dart';
import 'package:submersion/features/equipment/domain/catalogue/gear_catalogue_pairing.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/first_stage_spec_move.dart';
import 'package:submersion/features/equipment/domain/services/first_stage_specs.dart';

/// One Apply request from the review list: a pairing and the fields the
/// diver left ticked.
typedef GearCatalogueApplyRequest = ({
  GearCataloguePair pair,
  Set<String> ticked,
});

/// Writes the catalogue review list's answers (issue #5196).
///
/// Each item is read again before it is written, so an item deleted since
/// the list was built is skipped, and a value changed since stays (the
/// listed offer is compared with the item as stored now).
class GearCatalogueApplyService {
  GearCatalogueApplyService({
    EquipmentRepository? repository,
    EquipmentComponentRepository? components,
  }) : _repository = repository ?? EquipmentRepository(),
       _components = components ?? EquipmentComponentRepository();

  final EquipmentRepository _repository;
  final EquipmentComponentRepository _components;

  /// Applies [requests] as one bulk change in one transaction, so a write
  /// that fails leaves none of them written; returns how many items it
  /// wrote.
  ///
  /// An item is skipped when it was deleted, linked, unlinked or answered
  /// elsewhere (a Not this model or a declined field), or stopped being
  /// [diverId]'s to see (unshared), since the list was built: the newer
  /// decision wins; when [catalogue] now holds a different version of the record
  /// (an update landed while the diver reviewed the old one); and when the
  /// link would be one
  /// its names do not show ([catalogueNamesRecord] against [catalogue]):
  /// such a link has no card and no Unlink, and keeps the item off the list
  /// for good.
  ///
  /// The first-stage values of a regulator set with one first stage are
  /// written to that stage, in the same transaction (issue #5807). A set
  /// whose first stages are no longer the listed ones is skipped.
  ///
  /// With [settleUnticked] false (the list's own Apply, where the diver
  /// never saw the fields one by one) an update left unticked is neither
  /// taken nor kept: it stays offered (issue #5218).
  Future<int> apply(
    List<GearCatalogueApplyRequest> requests, {
    required EquipmentCatalogue catalogue,
    String? diverId,
    bool settleUnticked = true,
  }) async {
    if (requests.isEmpty) return 0;
    final written = await ChangeLogScope.bulk(
      DatabaseService.instance.databaseOrNull,
      label: ChangeLogLabels.bulkEdit,
      body: () => _repository.transaction(() async {
        var count = 0;
        for (final (:pair, :ticked) in requests) {
          if (catalogue.byId(pair.record.id) != pair.record) continue;
          final stored = await _current(pair, diverId);
          if (stored == null || !_unchanged(stored, pair)) continue;
          final stages = await _firstStagesOf(stored);
          if (!_sameItems(stages, pair.firstStages)) continue;
          final stage = firstStageFor(pair.record, stages);
          final applied = gearItemWithCatalogueApplied(
            stage == null ? stored : withFirstStageSpecsOf(stored, stage),
            pair.offer,
            ticked,
            settleUnticked: settleUnticked,
          );
          final split = stage == null
              ? null
              : splitFirstStageSpecs(applied, set: stored, stage: stage);
          final next = split?.set ?? applied;
          if (!catalogueNamesRecord(next, pair.record, catalogue)) continue;
          // Untouched when nothing on it changes: a write alone would stamp
          // it for sync, over an edit made on another device.
          if (split != null &&
              changedFirstStageSpecs(stage!, split.stage).isNotEmpty) {
            await _repository.updateEquipment(split.stage, notify: false);
          }
          await _repository.updateEquipment(next, notify: false);
          await _write(next, notify: false);
          count++;
        }
        return count;
      }),
    );
    if (written > 0) SyncEventBus.notifyLocalChange();
    return written;
  }

  /// The record is not this item: remembered, and an item linked to it is
  /// unlinked. Not when the item was linked or unlinked since the list was
  /// built: the answer was about a pairing that is no longer the item's.
  Future<void> notSame(GearCataloguePair pair, {String? diverId}) async {
    final stored = await _current(pair, diverId);
    if (stored == null || stored.catalogueId != pair.item.catalogueId) return;
    final record = pair.record.id;
    await _write(
      stored.copyWith(
        catalogueId: stored.catalogueId == record ? null : stored.catalogueId,
        clearCatalogueId: stored.catalogueId == record,
        catalogueAnswers: stored.catalogueAnswers
            .withNotSame(record)
            .withoutSeen(record),
      ),
    );
  }

  /// No thanks for a linked item: the fields the record offered ticked are
  /// declined, so the pairing leaves the list until the record offers more.
  /// Only those still empty (or estimated) as stored now: one filled while
  /// the review was open is not declined, so it is offered again if it is
  /// ever cleared. Every update the record offered is kept: the diver's
  /// value stays, and the change is not offered again (issue #5218).
  Future<void> noThanks(GearCataloguePair pair, {String? diverId}) async {
    final stored = await _current(pair, diverId);
    // Only for an item still linked to the record: declines for a link
    // that has gone would hide the fields if it were ever made again.
    if (stored == null || stored.catalogueId != pair.record.id) return;
    final now = offerForGear(
      stored,
      pair.record,
      firstStages: await _firstStagesOf(stored),
      catalogueDate: pair.offer.catalogueDate,
    );
    final stillOffered = {
      for (final row in now.rows)
        if (row.startTicked && !row.isUpdate) row.fieldName,
    };
    await _write(
      stored.copyWith(
        catalogueAnswers: gearAnswersSeeing(
          stored.catalogueAnswers.withDeclined(pair.record.id, [
            for (final row in pair.offer.rows)
              if (row.startTicked &&
                  !row.isUpdate &&
                  stillOffered.contains(row.fieldName))
                row.fieldName,
          ]),
          now,
        ),
      ),
    );
  }

  /// Whether [stored] still has the link and answers [pair] was built from.
  static bool _unchanged(EquipmentItem stored, GearCataloguePair pair) =>
      stored.catalogueId == pair.item.catalogueId &&
      stored.catalogueAnswers == pair.item.catalogueAnswers;

  /// The first stages [item] is made of, as stored now.
  Future<List<EquipmentItem>> _firstStagesOf(EquipmentItem item) async =>
      item.type == EquipmentType.regulator
      ? firstStagesOf(item, await _components.getComponents(item.id))
      : const [];

  static bool _sameItems(List<EquipmentItem> a, List<EquipmentItem> b) =>
      setEquals(
        {for (final item in a) item.id},
        {for (final item in b) item.id},
      );

  /// [pair]'s item as stored now, or null when it is gone or, with
  /// [diverId], no longer that diver's to see (owned or shared), as the
  /// gear list reads it.
  Future<EquipmentItem?> _current(
    GearCataloguePair pair,
    String? diverId,
  ) async {
    final id = pair.item.id;
    if (diverId != null && !await _repository.isVisibleTo(id, diverId)) {
      return null;
    }
    return _repository.getEquipmentById(id);
  }

  Future<void> _write(EquipmentItem item, {bool notify = true}) =>
      _repository.setCatalogueLink(
        item.id,
        catalogueId: item.catalogueId,
        answers: item.catalogueAnswers,
        notify: notify,
      );
}
