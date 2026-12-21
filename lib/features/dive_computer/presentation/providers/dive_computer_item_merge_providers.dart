import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_computer/data/services/dive_computer_item_merge.dart';
import 'package:submersion/features/dive_computer/domain/services/computer_item_merge_rules.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/device_item_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';

/// The data service behind every Dive Computer item merge (issue #5840).
final diveComputerItemMergeProvider = Provider<DiveComputerItemMerge>(
  (ref) => DiveComputerItemMerge(),
);

/// Whether Dive Computer item [itemId] can take part in a merge, by
/// [computerItemQualifies]: the pages offer Merge only then, so it never
/// appears for an item the merge would refuse (a Wanted item added by
/// hand, a computer another diver shared).
final computerItemMergeableProvider = FutureProvider.family<bool, String>((
  ref,
  itemId,
) async {
  final items = await ref.watch(computerItemsProvider.future);
  final activeDiverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  final entry = items.where((e) => e.item.id == itemId).firstOrNull;
  return entry != null &&
      computerItemQualifies(
        item: entry.item,
        hasRegistration: entry.computers.isNotEmpty,
        activeDiverId: activeDiverId,
      );
});

/// Runs an item merge for the UI and refreshes what it changed: the
/// computers, the Equipment items and the dives whose attribution moved.
/// Its own provider so the merge sheet can be tested against a fake.
final computerItemMergerProvider = Provider<ComputerItemMerger>(
  ComputerItemMerger.new,
);

class ComputerItemMerger {
  ComputerItemMerger(this._ref);

  final Ref _ref;

  DiveComputerItemMerge get _service =>
      _ref.read(diveComputerItemMergeProvider);

  /// Distinct dives the merge would move.
  Future<int> countAffectedDives({
    required List<String> itemIds,
    required String keepItemId,
    List<String> looseComputerIds = const [],
  }) => _service.countAffectedDives(
    itemIds: itemIds,
    keepItemId: keepItemId,
    looseComputerIds: looseComputerIds,
  );

  /// Distinct dives recorded by [computerIds] together.
  Future<int> countItemDives(List<String> computerIds) =>
      _service.countItemDives(computerIds);

  /// Merges [itemIds] into [keepItemId], then refreshes the computer,
  /// equipment and dive providers. They refresh when the merge throws too:
  /// the service commits step by step, so a failure can follow writes the
  /// lists must show, such as a record with no item already folded away.
  Future<DiveComputerItemMergeResult> merge({
    required List<String> itemIds,
    required String keepItemId,
    List<String> looseComputerIds = const [],
  }) async {
    try {
      return await _service.merge(
        itemIds: itemIds,
        keepItemId: keepItemId,
        looseComputerIds: looseComputerIds,
      );
    } finally {
      await _refresh();
    }
  }

  Future<void> _refresh() async {
    await _ref.read(diveComputerNotifierProvider.notifier).refresh();
    _ref.invalidate(allDiveComputersProvider);
    _ref.invalidate(favoriteDiveComputerProvider);
    _ref.invalidate(possibleDuplicateComputersProvider);
    _ref.invalidate(computersForDiveProvider);
    _ref.invalidate(computersForEquipmentProvider);
    await _ref.read(equipmentListNotifierProvider.notifier).refresh();
    _ref.invalidate(divesProvider);
    _ref.invalidate(diveListNotifierProvider);
  }
}
