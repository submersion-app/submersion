import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/fill_card_rules.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_tanks_fields.dart';
import 'package:submersion/features/equipment/presentation/providers/fill_card_providers.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The cylinders whose offered fill card (issue #6093) the diver turned
/// down in this sitting, by dismissing it or by taking a card off.
const _declinedKey = 'tankFillCardsDeclined';

Set<String> declinedFillCardTanks(EditSession<Dive> session) =>
    session.recall<Set<String>>(_declinedKey) ?? const {};

void declineFillCard(EditSession<Dive> session, String tankId) =>
    session.remember(_declinedKey, {...declinedFillCardTanks(session), tankId});

/// The fill cards the sitting's cylinders may name, with what is left of
/// each as the sitting stands; null while they load, and for a planned dive,
/// which takes no fill.
FillCardChoices? watchFillCardChoices(
  WidgetRef ref,
  EditSession<Dive> session,
) {
  if (session.working.isPlanned) return null;
  final cards = ref.watch(fillCardsProvider).value;
  final usages = ref.watch(fillCardUsagesProvider).value;
  if (cards == null || usages == null) return null;
  final tanks = session.valueOf(diveTanksField);
  // A card the diver can no longer see is still the one a cylinder was
  // filled from.
  final seen = {for (final card in cards) card.id};
  final others = [
    for (final id in {for (final t in tanks) ?t.fillCardId}.difference(seen))
      ?ref.watch(fillCardProvider(id)).value,
  ];
  final stored = session.stored;
  final storedCounts = !session.isNew && !stored.isPlanned && !stored.isDraft;
  return (
    cards: [...cards, for (final other in others) other.card],
    usages: fillCardUsagesInEdit(
      {...usages, for (final other in others) other.card.id: other.usage},
      stored: storedCounts ? stored.tanks : const [],
      working: tanks,
    ),
  );
}
