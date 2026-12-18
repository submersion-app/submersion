import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_computer/data/services/dive_computer_item_merge.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';

/// The data service behind every Dive Computer item merge (issue #5840).
final diveComputerItemMergeProvider = Provider<DiveComputerItemMerge>(
  (ref) => DiveComputerItemMerge(),
);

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
  }) => _service.countAffectedDives(itemIds: itemIds, keepItemId: keepItemId);

  /// Merges [itemIds] into [keepItemId], then refreshes the computer,
  /// equipment and dive providers.
  Future<DiveComputerItemMergeResult> merge({
    required List<String> itemIds,
    required String keepItemId,
  }) async {
    final result = await _service.merge(
      itemIds: itemIds,
      keepItemId: keepItemId,
    );
    await _ref.read(diveComputerNotifierProvider.notifier).refresh();
    _ref.invalidate(allDiveComputersProvider);
    _ref.invalidate(favoriteDiveComputerProvider);
    _ref.invalidate(possibleDuplicateComputersProvider);
    _ref.invalidate(computersForDiveProvider);
    _ref.invalidate(computersForEquipmentProvider);
    await _ref.read(equipmentListNotifierProvider.notifier).refresh();
    _ref.invalidate(divesProvider);
    _ref.invalidate(diveListNotifierProvider);
    return result;
  }
}
