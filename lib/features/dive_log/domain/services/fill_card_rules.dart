import 'dart:math' as math;

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/fill_gas_kind.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_usage.dart';

// Which fill card a tank may be filled from, which it is offered, and what
// its fills cost (issue #6093). Pure: the cards and their usage come in.

/// The kind of card that pays for [mix], or null when only an any-gas card
/// does (pure oxygen, a helium-free mix below air).
FillGasKind? gasKindOfMix(GasMix mix) {
  if (mix.isTrimix) return FillGasKind.trimix;
  if (mix.isAir) return FillGasKind.air;
  if (mix.isNitrox && !mix.isOxygen) return FillGasKind.nitrox;
  return null;
}

bool cardMatchesMix(FillGasKind kind, GasMix mix) =>
    kind == FillGasKind.any || kind == gasKindOfMix(mix);

/// Whether a tank on a dive on [diveDate] can be filled from [card]: one the
/// diver still holds, with a fill left, not expired by that day.
bool cardIsPickable(
  EquipmentItem card,
  FillCardUsage usage,
  DateTime diveDate,
) {
  if (!isFillCardInUse(card) || usage.usedUp) return false;
  final expires = card.fillCardExpiresOn;
  return expires == null || daysUntil(expires, diveDate) >= 0;
}

int _matchRank(EquipmentItem card, GasMix mix) => switch (card.fillGasKind) {
  final kind when kind == gasKindOfMix(mix) => 0,
  FillGasKind.any => 1,
  _ => 2,
};

/// [cards] as the picker lists them for [mix]: cards of that gas, then
/// any-gas cards, then the rest, each by name.
List<EquipmentItem> orderCardsForMix(List<EquipmentItem> cards, GasMix mix) =>
    [...cards]..sort((a, b) {
      final byMatch = _matchRank(a, mix).compareTo(_matchRank(b, mix));
      return byMatch != 0 ? byMatch : compareTextForSort(a.name, b.name);
    });

/// The cards a dive's cylinders may name, with what is used of each.
///
/// [keptBy] holds the cards among them that the dive's diver can no longer
/// use (unshared or transferred since), each with the cylinders stored as
/// filled from it. Those may keep it or take it back; a save drops it from
/// any other, so no other is offered it.
typedef FillCardChoices = ({
  List<EquipmentItem> cards,
  Map<String, FillCardUsage> usages,
  Map<String, Set<String>> keptBy,
});

/// The cards [tank]'s picker lists on a dive on [diveDate], in order: those
/// it can be filled from, and the one it already names. Empty for a hose,
/// and for a diver with no card to use, who is shown no picker.
List<EquipmentItem> fillCardsForTank(
  DiveTank tank,
  FillCardChoices choices,
  DateTime diveDate,
) {
  if (!tank.role.isCylinder) return const [];
  return orderCardsForMix([
    for (final card in choices.cards)
      if (choices.usages[card.id] case final usage?
          when card.id == tank.fillCardId ||
              (cardIsPickable(card, usage, diveDate) &&
                  (choices.keptBy[card.id]?.contains(tank.id) ?? true)))
        card,
  ], tank.gasMix);
}

/// [usages] as they will be once a dive's edit is saved: the fills its
/// [stored] tanks took are replaced by those its [working] tanks take. Two
/// cylinders of one edit then cannot both be offered a card's last fill.
///
/// A hose takes no fill (issue #5753): a cylinder made one in this edit
/// still names its card, so that changing it back restores it, until the
/// save clears it.
Map<String, FillCardUsage> fillCardUsagesInEdit(
  Map<String, FillCardUsage> usages, {
  required Iterable<DiveTank> stored,
  required Iterable<DiveTank> working,
}) {
  final change = <String, int>{};
  void count(Iterable<DiveTank> tanks, int sign) {
    for (final tank in tanks) {
      if (tank.fillCardId case final card? when tank.role.isCylinder) {
        change[card] = (change[card] ?? 0) + sign * (tank.fillCardFills ?? 1);
      }
    }
  }

  count(stored, -1);
  count(working, 1);
  return {
    for (final MapEntry(key: id, value: usage) in usages.entries)
      id: usage.withUsedOnDives(usage.usedOnDives + (change[id] ?? 0)),
  };
}

/// How many fills a cylinder in [role] takes until the diver says
/// otherwise: shops punch a card once per cylinder, and a twin set is two
/// logged as one tank.
int defaultFillsFor(TankRole role) => role == TankRole.twinSet ? 2 : 1;

/// The fill card a tank row names and how many fills it took: both set, or
/// both null.
typedef FillCardLink = ({String? cardId, int? fills});

/// What one row keeps when [later] folds into [earlier]: two recordings, or
/// two halves, of one cylinder that was not refilled between them. The first
/// row naming a card gives it. Both naming the same card is one fill
/// recorded twice, so the larger count stands and the two never add up.
FillCardLink foldFillCardLinks(FillCardLink earlier, FillCardLink later) {
  if (earlier.cardId == null) return later;
  if (earlier.cardId != later.cardId) return earlier;
  return (
    cardId: earlier.cardId,
    fills: math.max(earlier.fills ?? 1, later.fills ?? 1),
  );
}

/// The card to offer for [tank], or null: a pickable card for its gas,
/// bought by the day of the dive. A card of the exact gas goes before an
/// any-gas card, then the one expiring soonest, then the one bought first.
EquipmentItem? suggestedFillCard({
  required DiveTank tank,
  required DateTime diveDate,
  required List<EquipmentItem> cards,
  required Map<String, FillCardUsage> usages,
}) {
  if (tank.fillCardId != null ||
      tank.tripCylinderId != null ||
      !tank.role.isCylinder) {
    return null;
  }
  final candidates = [
    for (final card in cards)
      if (usages[card.id] case final usage?
          when cardMatchesMix(card.fillGasKind, tank.gasMix) &&
              cardIsPickable(card, usage, diveDate) &&
              _boughtBy(card, diveDate))
        card,
  ];
  if (candidates.isEmpty) return null;
  candidates.sort((a, b) {
    final byMatch = _matchRank(
      a,
      tank.gasMix,
    ).compareTo(_matchRank(b, tank.gasMix));
    if (byMatch != 0) return byMatch;
    final byExpiry = _nullsLast(a.fillCardExpiresOn, b.fillCardExpiresOn);
    if (byExpiry != 0) return byExpiry;
    final byPurchase = _nullsLast(a.purchaseDate, b.purchaseDate);
    if (byPurchase != 0) return byPurchase;
    return compareTextForSort(a.name, b.name);
  });
  return candidates.first;
}

bool _boughtBy(EquipmentItem card, DateTime diveDate) {
  final bought = card.purchaseDate;
  return bought == null || daysUntil(bought, diveDate) <= 0;
}

int _nullsLast(DateTime? a, DateTime? b) {
  if (a == null || b == null) {
    return a == b ? 0 : (a == null ? 1 : -1);
  }
  return a.compareTo(b);
}

/// The fills a dive took from cards and what they cost, one amount per
/// currency.
typedef DiveFillShare = ({int fills, Map<String, double> byCurrency});

/// The [DiveFillShare] of a dive's [tanks], from the [usages] of the cards
/// they name. A card with no price per fill adds its fills and no money; a
/// card not in [usages] is no card, and a hose takes no fill, whatever card
/// it still names ([fillCardUsagesInEdit]).
DiveFillShare diveFillShare(
  Iterable<DiveTank> tanks,
  Map<String, FillCardUsage> usages,
) {
  var fills = 0;
  final byCurrency = <String, double>{};
  for (final tank in tanks) {
    final usage = usages[tank.fillCardId];
    if (usage == null || !tank.role.isCylinder) continue;
    final taken = tank.fillCardFills ?? 1;
    fills += taken;
    if (usage.pricePerFill case final price?) {
      final code = usage.currency.toUpperCase();
      byCurrency[code] = (byCurrency[code] ?? 0) + taken * price;
    }
  }
  return (fills: fills, byCurrency: byCurrency);
}
