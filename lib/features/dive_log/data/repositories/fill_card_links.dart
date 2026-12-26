import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/data/visibility/visibility_filter.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/services/fill_card_rules.dart';

/// Decides which fill card links (issue #6093) a dive save may store.
/// Checked before the tank rows are written, so a link to a card that is
/// gone is dropped instead of failing the save on the foreign key.
class FillCardLinkCheck {
  const FillCardLinkCheck({required this.existing, required this.visible});

  /// Every fill card in the database.
  final Set<String> existing;

  /// The ones the dive's diver owns, or has shared with them.
  final Set<String> visible;

  /// What to store for a tank naming [cardId] and [fills]. [stored] is the
  /// card its row already holds, null for a new row.
  ///
  /// A new link needs a card the diver can see. One already stored only
  /// needs the card to exist: the fill happened, so a card unshared or
  /// transferred since must not gain it back.
  FillCardLink resolve({
    required String? cardId,
    required int? fills,
    String? stored,
  }) {
    final keeps =
        cardId != null &&
        (cardId == stored ? existing : visible).contains(cardId);
    if (!keeps) return (cardId: null, fills: null);
    return (cardId: cardId, fills: fills == null || fills < 1 ? 1 : fills);
  }
}

/// The [FillCardLinkCheck] for a dive of [diverId]. A dive with no diver may
/// link any card, as the visibility rule reads a null diver everywhere.
Future<FillCardLinkCheck> loadFillCardLinkCheck(
  AppDatabase db, {
  required String? diverId,
}) async {
  Future<Set<String>> cards({required bool visibleOnly}) async {
    final query = db.select(db.equipment)
      ..where((t) => t.type.equals(EquipmentType.fillCard.name));
    if (visibleOnly) VisibilityFilter.applyToEquipment(db, query, diverId);
    return {for (final row in await query.get()) row.id};
  }

  final existing = await cards(visibleOnly: false);
  return FillCardLinkCheck(
    existing: existing,
    visible: existing.isEmpty ? existing : await cards(visibleOnly: true),
  );
}

/// Writes back the cards [tanks] named, after createDive stored them anew.
///
/// createDive takes every tank for a new one, whose card the diver must be
/// able to see. A dive rebuilt from stored ones (combined, or brought back
/// by an undo) had its fills already, so a card unshared since only has to
/// exist, as for an edit ([FillCardLinkCheck.resolve]).
Future<void> restoreFillCardLinks(
  AppDatabase db,
  SyncRepository sync,
  Iterable<domain.DiveTank> tanks, {
  required int now,
}) async {
  final linked = [
    for (final tank in tanks)
      if (tank.fillCardId != null && tank.role.isCylinder) tank,
  ];
  if (linked.isEmpty) return;
  final check = await loadFillCardLinkCheck(db, diverId: null);
  for (final tank in linked) {
    final link = check.resolve(
      cardId: tank.fillCardId,
      fills: tank.fillCardFills,
      stored: tank.fillCardId,
    );
    if (link.cardId == null) continue;
    await (db.update(
      db.diveTanks,
    )..where((t) => t.id.equals(tank.id) & t.fillCardId.isNull())).write(
      DiveTanksCompanion(
        fillCardId: Value(link.cardId),
        fillCardFills: Value(link.fills),
        // Its own clock, beside the mark below (#2644).
        hlc: Value(await sync.issueRowClock()),
      ),
    );
    await sync.markRecordPending(
      entityType: 'diveTanks',
      recordId: tank.id,
      localUpdatedAt: now,
    );
  }
}

/// Saved tank [rows] as an undo can write them back: a link to a card that
/// has gone since, such as by a sync, is cleared, or the foreign key would
/// fail the whole undo.
Future<List<DiveTank>> withLiveFillCards(
  AppDatabase db,
  List<DiveTank> rows,
) async {
  if (rows.every((r) => r.fillCardId == null)) return rows;
  final check = await loadFillCardLinkCheck(db, diverId: null);
  return [
    for (final row in rows)
      if (check.existing.contains(row.fillCardId))
        row
      else
        row.copyWith(
          fillCardId: const Value(null),
          fillCardFills: const Value(null),
        ),
  ];
}

/// The [FillCardLink] a tank row stores.
FillCardLink fillCardLinkOf(DiveTank row) =>
    (cardId: row.fillCardId, fills: row.fillCardFills);

/// Folds the card [merged] names into the tank [targetTankId], which now
/// stands for both rows of one cylinder ([foldFillCardLinks]), and stages
/// that tank when its link changed.
Future<void> foldFillCardInto(
  AppDatabase db,
  SyncRepository sync, {
  required DiveTank merged,
  required String targetTankId,
  required int now,
}) async {
  if (merged.fillCardId == null) return;
  // Read now: an earlier secondary in this fold may have given it a card.
  final target = await (db.select(
    db.diveTanks,
  )..where((t) => t.id.equals(targetTankId))).getSingleOrNull();
  if (target == null) return;
  final before = fillCardLinkOf(target);
  final link = foldFillCardLinks(before, fillCardLinkOf(merged));
  if (link == before) return;
  await (db.update(
    db.diveTanks,
  )..where((t) => t.id.equals(targetTankId))).write(
    DiveTanksCompanion(
      fillCardId: Value(link.cardId),
      fillCardFills: Value(link.fills),
    ),
  );
  await sync.markRecordPending(
    entityType: 'diveTanks',
    recordId: targetTankId,
    localUpdatedAt: now,
  );
}
