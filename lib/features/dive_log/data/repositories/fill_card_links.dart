import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/visibility/visibility_filter.dart';
import 'package:submersion/core/database/database.dart';

/// The fill card a tank row stores and how many fills it took (issue #6093):
/// both set, or both null.
typedef FillCardLink = ({String? cardId, int? fills});

/// Decides which card links a dive save may store. Checked before the tank
/// rows are written, so a link to a card that is gone is dropped instead of
/// failing the save on the foreign key.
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
