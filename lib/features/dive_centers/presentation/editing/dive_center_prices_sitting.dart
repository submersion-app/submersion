import 'package:submersion/features/dive_centers/data/repositories/dive_center_price_repository.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_card_ids.dart';
import 'package:submersion/shared/widgets/record_editing/sitting_list.dart';

/// A dive centre's prices held in its page's sitting (issue #5286): added,
/// edited, reordered and removed there, written at Save. Only the
/// difference is written, as the rental notes are.
final diveCenterPriceList = SittingList<DiveCenter, DiveCenterPrice>(
  key: 'diveCenter.prices',
  cardId: DiveCenterCardId.prices.name,
  read: (c) => DiveCenterPriceRepository().getForCenter(c.id),
  write: (c, loaded, current) async {
    final repository = DiveCenterPriceRepository();
    final loadedById = {for (final p in loaded) p.id: p};
    final currentIds = {for (final p in current) p.id};
    var changed = false;
    for (final (index, price) in current.indexed) {
      final placed = price.copyWith(sortOrder: index);
      final before = loadedById[price.id];
      if (before == null) {
        await repository.create(placed);
        changed = true;
      } else if (placed != before) {
        await repository.update(placed);
        changed = true;
      }
    }
    for (final price in loaded) {
      if (currentIds.contains(price.id)) continue;
      await repository.delete(price.id);
      changed = true;
    }
    return changed;
  },
);

/// One change to the held list: [price] added or replaced where it stands,
/// or taken out when [removed].
typedef PriceEdit = ({DiveCenterPrice price, bool removed});

/// [current] with [edit] made: an edit replaces the price where it stands,
/// a new price goes at the end, a removal takes it out.
List<DiveCenterPrice> pricesAfter(
  List<DiveCenterPrice> current,
  PriceEdit edit,
) {
  final known = current.any((p) => p.id == edit.price.id);
  return [
    for (final p in current)
      if (p.id != edit.price.id) p else if (!edit.removed) edit.price,
    if (!known && !edit.removed) edit.price,
  ];
}

/// [current] with the price at [from] moved to end up at [to].
List<DiveCenterPrice> pricesReordered(
  List<DiveCenterPrice> current,
  int from,
  int to,
) {
  final list = [...current];
  final moved = list.removeAt(from);
  list.insert(to.clamp(0, list.length), moved);
  return list;
}

/// The currency a new price starts in: that of the last price on the list,
/// else [fallback] (the diver's default).
String newPriceCurrency(List<DiveCenterPrice> current, String fallback) {
  for (final p in current.reversed) {
    final code = p.currency?.trim();
    if (code != null && code.isNotEmpty) return code;
  }
  return fallback;
}
