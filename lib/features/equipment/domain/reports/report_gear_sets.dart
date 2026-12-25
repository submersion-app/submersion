import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/components_index.dart';
import 'package:submersion/features/equipment/domain/services/equipment_ownership.dart';

/// Which gear each equipment report covers. One place, so the reports and
/// their tests cannot drift apart. Ownership is the rule that decides who may
/// delete an item: a library with no active diver counts everything, and an
/// ownerless item belongs to whoever is looking at it.
bool isOwnedByDiver(EquipmentItem item, String? diverId) =>
    canDeleteEquipment(item, diverId);

/// The inventory: gear the diver holds today. Shared gear belongs on its
/// owner's inventory. A fill card (issue #6093) is held too, though its
/// price is left out of the totals.
bool isOwnedNow(EquipmentItem item, String? diverId) =>
    isOwnedByDiver(item, diverId) && _isHeld(item);

bool _isHeld(EquipmentItem item) =>
    item.isMaintained && item.status != EquipmentStatus.lost;

/// The service report's "All gear". The caller has already narrowed the list
/// to what the diver can see, so shared gear stays: the diver dives it. A
/// rental (issue #5838) is dived too, but is not the diver's to service, and
/// a fill card needs none.
bool isServiceable(EquipmentItem item) => _isHeld(item) && !item.isFillCard;

/// Cost of ownership: sold and retired gear still cost that money, and
/// wishlist gear never did. Nor did a rental, which was never bought. A fill
/// card is gas: its price counts in dive spending instead.
bool isEverOwned(EquipmentItem item, String? diverId) =>
    isOwnedByDiver(item, diverId) &&
    !item.isWanted &&
    !item.isRental &&
    !item.isFillCard;

/// Idle gear: a spare is meant to sit on the shelf, and a fill card is never
/// dived.
bool isIdleCandidate(EquipmentItem item, String? diverId) =>
    isOwnedNow(item, diverId) &&
    item.status != EquipmentStatus.spare &&
    !item.isFillCard;

/// [items] as the reports nest them. Gear hangs together two ways: an item can
/// be installed in another (`parentEquipmentId`), or be a part in an assembly's
/// template (`equipment_components`). A report treats both as the same thing,
/// so a part with no installed-in parent takes its assembly as its parent here.
///
/// A template can share a part between assemblies, but a printed list holds it
/// once: under a fitted assembly first, then the first by name. The copies are
/// for arranging a report only, because the exposure and clock wiring reads
/// `parentEquipmentId` as install history and needs the stored rows.
List<EquipmentItem> withAssemblyParents(
  List<EquipmentItem> items,
  ComponentsIndex index,
) {
  final byId = {for (final item in items) item.id: item};
  return [
    for (final item in items)
      switch (item.parentEquipmentId == null
          ? _assemblyOf(item, byId, index)
          : null) {
        final assembly? => item.copyWith(parentEquipmentId: assembly.id),
        null => item,
      },
  ];
}

EquipmentItem? _assemblyOf(
  EquipmentItem part,
  Map<String, EquipmentItem> byId,
  ComponentsIndex index,
) {
  final assemblies = [for (final id in index.parentIdsOf(part.id)) ?byId[id]]
    ..sort((a, b) {
      if (a.isFitted != b.isFitted) return a.isFitted ? -1 : 1;
      final byName = compareTextForSort(a.name, b.name);
      return byName != 0 ? byName : a.id.compareTo(b.id);
    });
  return assemblies.firstOrNull;
}

/// One printed row: an item and how deeply it sits under its parent.
typedef ReportRow = ({EquipmentItem item, int depth});

/// [items] with each part following its parent, in the given order. A part
/// whose parent is not in [items] is a top-level row, and so is the first
/// item met in a parent loop, so every item prints exactly once.
List<ReportRow> arrangeAsTree(List<EquipmentItem> items) {
  final ids = {for (final item in items) item.id};
  final children = <String, List<EquipmentItem>>{};
  for (final item in items) {
    final parent = item.parentEquipmentId;
    if (parent != null && ids.contains(parent)) {
      (children[parent] ??= []).add(item);
    }
  }
  final seen = <String>{};
  final rows = <ReportRow>[];
  void visit(EquipmentItem item, int depth) {
    if (!seen.add(item.id)) return;
    rows.add((item: item, depth: depth));
    for (final child in children[item.id] ?? const <EquipmentItem>[]) {
      visit(child, depth + 1);
    }
  }

  for (final item in items) {
    final parent = item.parentEquipmentId;
    if (parent == null || !ids.contains(parent)) visit(item, 0);
  }
  // Only a parent loop is left: no member of one is reachable from a root.
  for (final item in items) {
    visit(item, 0);
  }
  return rows;
}

/// The item whose usage stands for [rootId]: itself when it has dives, or its
/// busiest part when only the parts went on them, so an assembly in regular
/// use never reads as undived.
String usageSourceOf(
  String rootId,
  List<EquipmentItem> all,
  ComponentsIndex index,
  int Function(String id) divesOf,
) {
  if (divesOf(rootId) > 0) return rootId;
  var busiest = rootId;
  var most = 0;
  for (final id in withInstalledParts(rootId, all, index: index)) {
    final dives = divesOf(id);
    if (dives > most) {
      most = dives;
      busiest = id;
    }
  }
  return busiest;
}

/// [rootId] and everything fitted to it at any depth, installed or as a part
/// of its assembly template. [index] reaches a shared part from every assembly
/// it belongs to, which `parentEquipmentId` alone cannot.
Set<String> withInstalledParts(
  String rootId,
  List<EquipmentItem> all, {
  ComponentsIndex index = ComponentsIndex.empty,
}) {
  final found = <String>{rootId};
  final pending = [rootId];
  while (pending.isNotEmpty) {
    final parent = pending.removeLast();
    for (final item in all) {
      if (item.parentEquipmentId == parent && found.add(item.id)) {
        pending.add(item.id);
      }
    }
    for (final edge in index.byParent[parent] ?? const []) {
      if (found.add(edge.componentEquipmentId)) {
        pending.add(edge.componentEquipmentId);
      }
    }
  }
  return found;
}

/// The gear a service report covers for [rootIds]: each root whatever its
/// status, so a past trip keeps what has been retired since, plus the parts
/// still in service. A retired part has been replaced, and its clock would
/// print as overdue on gear it is no longer part of. Wishlist gear never counts.
List<EquipmentItem> gearWithParts(
  Set<String> rootIds,
  List<EquipmentItem> all,
  ComponentsIndex index,
) {
  final fitted = {
    for (final id in rootIds) ...withInstalledParts(id, all, index: index),
  };
  return [
    for (final item in all)
      if (!item.isWanted &&
          (rootIds.contains(item.id) ||
              (fitted.contains(item.id) && isServiceable(item))))
        item,
  ];
}
