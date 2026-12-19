import 'package:submersion/features/dive_computer/data/services/dive_computer_item_merge.dart';
import 'package:submersion/features/dive_computer/presentation/providers/dive_computer_item_merge_providers.dart';

/// Records the Dive Computer item merge a widget starts (issue #5840) and
/// answers it without a database. Override [computerItemMergerProvider]
/// with it.
class FakeComputerItemMerger implements ComputerItemMerger {
  FakeComputerItemMerger({this.affectedDives = 2, this.failWith});

  final int affectedDives;
  final Object? failWith;

  List<String>? itemIds;
  List<String>? looseComputerIds;
  String? keptItemId;

  @override
  Future<int> countAffectedDives({
    required List<String> itemIds,
    required String keepItemId,
    List<String> looseComputerIds = const [],
  }) async => affectedDives;

  @override
  Future<int> countItemDives(List<String> computerIds) async => 0;

  @override
  Future<DiveComputerItemMergeResult> merge({
    required List<String> itemIds,
    required String keepItemId,
    List<String> looseComputerIds = const [],
  }) async {
    if (failWith != null) throw failWith!;
    this.itemIds = itemIds;
    this.looseComputerIds = looseComputerIds;
    keptItemId = keepItemId;
    return DiveComputerItemMergeResult(
      keptItemId: keepItemId,
      foldedItemIds: [
        for (final id in itemIds)
          if (id != keepItemId) id,
      ],
      mergedComputerIds: const [],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
