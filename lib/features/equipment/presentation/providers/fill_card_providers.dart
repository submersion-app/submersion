import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/data/repositories/fill_card_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_usage.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';

final fillCardRepositoryProvider = Provider<FillCardRepository>(
  (ref) => FillCardRepository(),
);

/// The fill cards (issue #6093) the current diver owns or has shared with
/// them, whatever their status.
final fillCardsProvider = FutureProvider<List<EquipmentItem>>((ref) async {
  final all = await ref.watch(allEquipmentProvider.future);
  return [
    for (final item in all)
      if (item.isFillCard) item,
  ];
});

/// The fills taken from each card on logged dives.
final fillsUsedByCardProvider = FutureProvider<Map<String, int>>((ref) async {
  final repository = ref.watch(fillCardRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchFillChanges());
  return repository.fillsUsedByCard();
});

/// The usage of each of [fillCardsProvider]'s cards, by id. A diver with no
/// card costs no read of the dives.
final fillCardUsagesProvider = FutureProvider<Map<String, FillCardUsage>>((
  ref,
) async {
  final cards = await ref.watch(fillCardsProvider.future);
  if (cards.isEmpty) return const {};
  final used = await ref.watch(fillsUsedByCardProvider.future);
  return {
    for (final card in cards)
      card.id: FillCardUsage.of(card, usedOnDives: used[card.id] ?? 0),
  };
});

/// The cards a dive of [diverId] may be filled from, with their usage: that
/// profile's own and those shared with it, as the dive's save checks. A dive
/// with no profile yet is the current diver's.
final diverFillCardsProvider = FutureProvider.autoDispose
    .family<
      ({List<EquipmentItem> cards, Map<String, FillCardUsage> usages}),
      String?
    >((ref, diverId) async {
      final current = await ref.watch(validatedCurrentDiverIdProvider.future);
      if (diverId == null || diverId == current) {
        return (
          cards: await ref.watch(fillCardsProvider.future),
          usages: await ref.watch(fillCardUsagesProvider.future),
        );
      }
      invalidateOnEquipmentListChanges(ref);
      final cards = [
        for (final item
            in await ref
                .watch(equipmentRepositoryProvider)
                .getAllEquipment(diverId: diverId))
          if (item.isFillCard) item,
      ];
      final used = cards.isEmpty
          ? const <String, int>{}
          : await ref.watch(fillsUsedByCardProvider.future);
      return (
        cards: cards,
        usages: {
          for (final card in cards)
            card.id: FillCardUsage.of(card, usedOnDives: used[card.id] ?? 0),
        },
      );
    });

/// One card and its usage by id, whoever owns it, or null when [id] is no
/// fill card. For a dive's own lines: the fill happened, so a card unshared
/// or transferred since is still named there.
final fillCardProvider =
    FutureProvider.family<({EquipmentItem card, FillCardUsage usage})?, String>(
      (ref, id) async {
        final card = await ref.watch(equipmentItemProvider(id).future);
        if (card == null || !card.isFillCard) return null;
        final used = await ref.watch(fillsUsedByCardProvider.future);
        return (
          card: card,
          usage: FillCardUsage.of(card, usedOnDives: used[id] ?? 0),
        );
      },
    );

/// The dives on a card, for its page.
final fillCardDivesProvider = FutureProvider.autoDispose
    .family<FillCardDives, String>((ref, cardId) async {
      final repository = ref.watch(fillCardRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchFillChanges());
      final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
      return repository.divesOnCard(cardId, viewerDiverId: diverId);
    });
