import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_usage_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_usage_providers.dart';

/// One item the diver used without owning it, with how much they dived it.
typedef NotOwnedGear = ({EquipmentItem item, int dives, DateTime? lastDive});

/// The gear the active diver marked Not owned and does not keep with their
/// own (issue #3326), newest use first, since a rental is most often put on
/// the next dive of the same trip; what was never dived follows by name. What
/// they do keep is in [activeEquipmentProvider], with the rest of the kit.
final notOwnedGearProvider = FutureProvider<List<NotOwnedGear>>((ref) async {
  final usage = ref.watch(equipmentUsageRepositoryProvider);
  ref.invalidateSelfWhen(usage.watchChanges());
  final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  final items = [
    for (final item in await ref.watch(allEquipmentProvider.future))
      if (item.isRental && !item.isActive) item,
  ];
  if (items.isEmpty) return const [];

  Map<String, GearDiveUse> use;
  try {
    use = await usage.getDiveUse(
      diverId: diverId,
      status: EquipmentStatus.rental,
    );
  } catch (_) {
    // Logged by the repository. The gear can still be picked without its
    // counts, listed by name.
    use = const {};
  }
  return [
    for (final item in items)
      (
        item: item,
        dives: use[item.id]?.dives ?? 0,
        lastDive: use[item.id]?.lastDive,
      ),
  ]..sort(_byLastUse);
});

int _byLastUse(NotOwnedGear a, NotOwnedGear b) {
  final byDate = switch ((a.lastDive, b.lastDive)) {
    (final x?, final y?) => y.compareTo(x),
    (null, null) => 0,
    (null, _) => 1,
    (_, null) => -1,
  };
  if (byDate != 0) return byDate;
  final byName = compareTextForSort(a.item.name, b.item.name);
  return byName != 0 ? byName : a.item.id.compareTo(b.item.id);
}
