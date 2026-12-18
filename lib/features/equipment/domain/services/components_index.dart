import 'package:submersion/features/equipment/domain/entities/equipment_component.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// Forward and reverse adjacency over every assembly edge, built once per
/// change tick so list tiles and pickers read by id instead of querying.
///
/// Lives in the domain layer so the dive repository can build one from
/// junction rows without depending on presentation providers.
class ComponentsIndex {
  /// Parts of each assembly, in sort order.
  final Map<String, List<EquipmentComponent>> byParent;

  /// The assemblies each part belongs to.
  final Map<String, List<EquipmentComponent>> byComponent;

  const ComponentsIndex({required this.byParent, required this.byComponent});

  static const empty = ComponentsIndex(byParent: {}, byComponent: {});

  factory ComponentsIndex.fromRows(Iterable<EquipmentComponent> rows) {
    final byParent = <String, List<EquipmentComponent>>{};
    final byComponent = <String, List<EquipmentComponent>>{};
    for (final row in rows) {
      byParent.putIfAbsent(row.parentEquipmentId, () => []).add(row);
      byComponent.putIfAbsent(row.componentEquipmentId, () => []).add(row);
    }
    for (final parts in byParent.values) {
      // The row id breaks sort_order ties: List.sort is not stable, and a
      // sync merge of concurrent reorders can leave two parts on one order.
      parts.sort((a, b) {
        final byOrder = a.sortOrder.compareTo(b.sortOrder);
        return byOrder != 0 ? byOrder : a.id.compareTo(b.id);
      });
    }
    return ComponentsIndex(byParent: byParent, byComponent: byComponent);
  }

  /// This index without the edges by which an assembly that has left the
  /// kit still holds a part in service (issue #5745): tanks taken out of a
  /// retired twin set and dived as sidemount no longer read as parts of it.
  ///
  /// An edge is dropped when its part is in [inService] and its assembly is
  /// in [leftKit] (retired, sold or lost). An assembly in neither, such as a
  /// wishlist rig or another profile's gear, keeps its parts. A part retired
  /// with its assembly keeps its edge, so a decommissioned set still reads
  /// as one; so does a retired part of an assembly in service. The stored
  /// edges are untouched, so the assembly's own Components card still lists
  /// every part. Returns this index itself when nothing is dropped.
  ComponentsIndex withoutRetiredHolds({
    required Set<String> inService,
    required Set<String> leftKit,
  }) {
    bool held(EquipmentComponent edge) =>
        !inService.contains(edge.componentEquipmentId) ||
        !leftKit.contains(edge.parentEquipmentId);
    final all = [for (final parts in byParent.values) ...parts];
    final kept = all.where(held).toList();
    return kept.length == all.length ? this : ComponentsIndex.fromRows(kept);
  }

  int componentCount(String id) => byParent[id]?.length ?? 0;

  bool isAssembly(String id) => componentCount(id) > 0;

  /// Each assembly's part names in template order, for the CSV and Excel
  /// exports. A part whose item is not in [itemsById] falls back to its id
  /// rather than vanishing from the row.
  Map<String, List<String>> namesByParent(
    Map<String, EquipmentItem> itemsById,
  ) => {
    for (final entry in byParent.entries)
      entry.key: [
        for (final edge in entry.value)
          itemsById[edge.componentEquipmentId]?.name ??
              edge.componentEquipmentId,
      ],
  };

  List<String> parentIdsOf(String id) => [
    for (final edge in byComponent[id] ?? const <EquipmentComponent>[])
      edge.parentEquipmentId,
  ];

  /// The ids in [offered] that are a part of another assembly in [offered]:
  /// the rows a gear picker can leave out, since picking the assembly brings
  /// them along (#2514). [offered] must hold only gear the expander attaches,
  /// so a retired part (never brought along) and a retired assembly (whose
  /// parts are the way to add them) are left out: call it through
  /// `assemblyPartsAmong`, which applies that filter.
  ///
  /// A part stays when none of its assemblies is offered (each is Spare,
  /// retired, or on the dive already), and when one of them is in
  /// [attached], the gear already on the dive: an assembly row there cannot
  /// bring a dropped part back. An assembly that is also below the part, a
  /// corrupt loop, hides nothing, so a loop never hides all of its members.
  Set<String> partsWithin(
    Set<String> offered, {
    Set<String> attached = const {},
  }) {
    final parts = <String>{};
    for (final id in offered) {
      final parents = parentIdsOf(id);
      if (parents.any(attached.contains)) continue;
      final offeredParents = [
        for (final p in parents)
          if (offered.contains(p)) p,
      ];
      if (offeredParents.isEmpty) continue;
      final below = descendantsOf(id);
      if (offeredParents.any((p) => !below.contains(p))) parts.add(id);
    }
    return parts;
  }

  /// Every id reachable downward from [id], excluding [id] itself unless a
  /// corrupt loop leads back to it. A visited set guarantees termination.
  Set<String> descendantsOf(String id) => _walk(id, (current) sync* {
    for (final edge in byParent[current] ?? const <EquipmentComponent>[]) {
      yield edge.componentEquipmentId;
    }
  });

  /// Every id reachable upward from [id]; same termination guarantee.
  Set<String> ancestorsOf(String id) => _walk(id, (current) sync* {
    for (final edge in byComponent[current] ?? const <EquipmentComponent>[]) {
      yield edge.parentEquipmentId;
    }
  });

  /// The outermost assemblies above [id]: every ancestor that is not itself
  /// a part of anything. Empty for a top-level item. Assemblies form a DAG,
  /// so a shared part can sit under several roots at once.
  Set<String> rootsOf(String id) => {
    for (final ancestor in ancestorsOf(id))
      if (!byComponent.containsKey(ancestor)) ancestor,
  };

  Set<String> _walk(String start, Iterable<String> Function(String) next) {
    final seen = <String>{};
    final queue = <String>[start];
    while (queue.isNotEmpty) {
      final current = queue.removeLast();
      for (final id in next(current)) {
        if (seen.add(id)) queue.add(id);
      }
    }
    return seen;
  }
}
