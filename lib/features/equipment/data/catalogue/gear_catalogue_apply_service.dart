import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_name_match.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/catalogue/gear_catalogue_apply.dart';
import 'package:submersion/features/equipment/domain/catalogue/gear_catalogue_pairing.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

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
  GearCatalogueApplyService({EquipmentRepository? repository})
    : _repository = repository ?? EquipmentRepository();

  final EquipmentRepository _repository;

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
          final next = gearItemWithCatalogueApplied(
            stored,
            pair.offer,
            ticked,
            settleUnticked: settleUnticked,
          );
          if (!catalogueNamesRecord(next, pair.record, catalogue)) continue;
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
    final now = offerFor(
      stored,
      pair.record,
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
