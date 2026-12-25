import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_component_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_component.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/domain/services/components_index.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_departed_status.dart';

// The index moved to the domain layer so repositories can build one; every
// presentation import keeps resolving it from here.
export 'package:submersion/features/equipment/domain/services/components_index.dart';

final equipmentComponentRepositoryProvider =
    Provider<EquipmentComponentRepository>((ref) {
      return EquipmentComponentRepository();
    });

/// The whole template, refreshed only when an edge changes: it holds ids,
/// so a rename of a part is nothing to it. Names come from the item
/// providers, which follow the equipment table on their own.
final equipmentComponentsIndexProvider = FutureProvider<ComponentsIndex>((
  ref,
) async {
  final repository = ref.watch(equipmentComponentRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchComponentEdgeChanges());
  return ComponentsIndex.fromRows(await repository.getAllComponents());
});

/// The components index as gear in service reads it (issue #5745): an
/// assembly that has left the kit holds none of its parts still in service
/// ([ComponentsIndex.withoutRetiredHolds]). Tanks taken out of a retired
/// twin set and dived as sidemount stand on their own in the Equipment
/// list and name no set in their chips, while the set's own Components card
/// still lists them.
///
/// Statuses come from the diver's whole gear, retired included, so only an
/// assembly known to have left the kit lets go of a part known to be in
/// service. Until that gear loads, and wherever none is known, it is the
/// stored index. Derived once per change, so a list of a thousand tiles
/// filters the edges once rather than per tile.
final equipmentInServiceComponentsIndexProvider =
    Provider<AsyncValue<ComponentsIndex>>((ref) {
      final index = ref.watch(equipmentComponentsIndexProvider);
      final gear = ref.watch(allEquipmentProvider).value;
      if (gear == null) return index;
      // Classified as the departed badge reads them: Lost gear is gone even
      // on a row still marked active, and gear outside the kit without having
      // left it (wanted, or a rental kept apart) is in neither set.
      final inService = <String>{};
      final leftKit = <String>{};
      for (final item in gear) {
        switch (departedStatusOf(item)) {
          case null:
            inService.add(item.id);
          case EquipmentStatus.wanted || EquipmentStatus.rental:
            break;
          case _:
            leftKit.add(item.id);
        }
      }
      return index.whenData(
        (i) => i.withoutRetiredHolds(inService: inService, leftKit: leftKit),
      );
    });

/// The hydrated parts of one assembly, in sort order (Components card).
final equipmentComponentsProvider =
    FutureProvider.family<List<EquipmentComponent>, String>((
      ref,
      parentId,
    ) async {
      final repository = ref.watch(equipmentComponentRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchComponentChanges());
      return repository.getComponents(parentId);
    });

/// One assembly an item is a part of: the edge with its parent hydrated,
/// and the names of the outermost rigs above that parent (empty when the
/// parent is itself top-level), sorted.
typedef PartOfEntry = ({EquipmentComponent edge, List<String> rootNames});

/// The upward view for the Components card's "Part of" section. Ids come
/// from the adjacency index; names are re-read on any equipment write so a
/// rename of a parent or a rig shows at once.
final equipmentPartOfProvider =
    FutureProvider.family<List<PartOfEntry>, String>((ref, itemId) async {
      final repository = ref.watch(equipmentComponentRepositoryProvider);
      final equipment = ref.watch(equipmentRepositoryProvider);
      final indexFuture = ref.watch(equipmentComponentsIndexProvider.future);
      ref.invalidateSelfWhen(repository.watchComponentChanges());

      final parents = await repository.getParents(itemId);
      if (parents.isEmpty) return const [];
      final index = await indexFuture;
      final rootsByParent = {
        for (final p in parents)
          p.parentEquipmentId: index.rootsOf(p.parentEquipmentId),
      };
      final rootIds = {for (final roots in rootsByParent.values) ...roots};
      final names = {
        for (final root in await equipment.getEquipmentByIds(rootIds.toList()))
          root.id: root.name,
      };
      return [
        for (final p in parents)
          (
            edge: p,
            rootNames: [
              for (final id in rootsByParent[p.parentEquipmentId]!)
                names[id] ?? id,
            ]..sort((a, b) => compareTextForSort(a, b)),
          ),
      ];
    });

/// The single most urgent clock in an item's subtree and who owns it, so a
/// badge can say "Necklace hose: Regulator service overdue".
typedef RollupClock = ({
  String ownerId,
  String ownerName,
  ServiceClockStatus status,
});

/// True when [a] should be surfaced ahead of [b]: higher severity first,
/// then the earlier due date, with a missing date sorting last.
bool isMoreUrgentClock(ServiceClockStatus a, ServiceClockStatus b) {
  if (a.severity != b.severity) return a.severity.index > b.severity.index;
  final ad = a.dueDate, bd = b.dueDate;
  if (ad == null) return false;
  if (bd == null) return true;
  return ad.isBefore(bd);
}

/// Worst clock across every active item and its active descendants, keyed
/// by item id. Absent means nothing in the subtree has a clock at all.
///
/// Derives from [activeEquipmentClocksProvider], which keeps ok clocks, and
/// not from the due-only map: a rollup that dropped ok clocks could not
/// answer "when is this rig next due". A retired descendant is absent from
/// the active evaluation and contributes no clock of its own, though its
/// own active parts still count through it, the same rule the dive expander
/// applies (issue #1487).
///
/// One memoised post-order pass: each node's rollup is the worst of its own
/// clocks and its children's rollups, computed once and reused by every
/// parent, so a thousand-item list costs one visit per node and edge rather
/// than a subtree walk per item.
final equipmentRollupClockProvider = FutureProvider<Map<String, RollupClock>>((
  ref,
) async {
  final evaluated = await ref.watch(activeEquipmentClocksProvider.future);
  final index = await ref.watch(equipmentComponentsIndexProvider.future);
  return rollUpClocks(
    evaluated,
    (id) => [
      for (final edge in index.byParent[id] ?? const <EquipmentComponent>[])
        edge.componentEquipmentId,
    ],
  );
});

/// The rollup of [equipmentRollupClockProvider] over both "part of" links
/// (issue #5071): components and the parts installed in a host, so a folded
/// assembly row in the Equipment list's assembly view still names a due cell
/// hidden under it. Only that row reads it; every other surface keeps the
/// components-only rollup.
final equipmentAssemblyRollupClockProvider =
    FutureProvider<Map<String, RollupClock>>((ref) async {
      final evaluated = await ref.watch(activeEquipmentClocksProvider.future);
      final index = await ref.watch(equipmentComponentsIndexProvider.future);
      final installed = <String, List<String>>{};
      for (final e in evaluated) {
        final host = e.item.parentEquipmentId;
        if (host == null || !e.item.isFitted) continue;
        installed.putIfAbsent(host, () => []).add(e.item.id);
      }
      return rollUpClocks(
        evaluated,
        (id) => [
          for (final edge in index.byParent[id] ?? const <EquipmentComponent>[])
            edge.componentEquipmentId,
          ...?installed[id],
        ],
      );
    });

/// Worst clock across each item in [evaluated] and everything [childrenOf]
/// reaches below it, keyed by item id; see [equipmentRollupClockProvider].
Map<String, RollupClock> rollUpClocks(
  List<EquipmentClocks> evaluated,
  Iterable<String> Function(String id) childrenOf,
) {
  final byId = {for (final e in evaluated) e.item.id: e};
  final memo = <String, RollupClock?>{};
  final visiting = <String>{};

  RollupClock? rollupFor(String id) {
    if (memo.containsKey(id)) return memo[id];
    // A corrupt loop would otherwise recurse forever; the repeated node
    // contributes nothing on its second visit.
    if (!visiting.add(id)) return null;
    RollupClock? worst;
    void consider(RollupClock? candidate) {
      if (candidate == null) return;
      if (worst == null || isMoreUrgentClock(candidate.status, worst!.status)) {
        worst = candidate;
      }
    }

    final own = byId[id];
    if (own != null) {
      for (final status in own.statuses) {
        consider((ownerId: id, ownerName: own.item.name, status: status));
      }
    }
    for (final child in childrenOf(id)) {
      consider(rollupFor(child));
    }
    visiting.remove(id);
    return memo[id] = worst;
  }

  return {for (final e in evaluated) e.item.id: ?rollupFor(e.item.id)};
}
