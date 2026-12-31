import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_computer/domain/services/dive_computer_merge_rules.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// Pure rules for merging Dive Computer Equipment items (issue #5840).
///
/// A dive computer is an Equipment item with zero or more registrations
/// (`dive_computers` rows) behind it: none when the diver added it by hand,
/// one per host that registered the unit otherwise. Merging items folds
/// every registration behind them into one and every other item into the
/// item the diver keeps, which may be one added by hand.

/// One item offered for a merge, with the registrations behind it.
typedef MergeCandidate = ({String itemId, List<DiveComputer> computers});

/// What a merge of [MergeCandidate]s does.
class ComputerItemMergePlan {
  const ComputerItemMergePlan({
    required this.keepItemId,
    this.survivorComputerId,
    required this.duplicateComputerIds,
    required this.foldItemIds,
  });

  /// The item the diver keeps; every other item folds into it.
  final String keepItemId;

  /// The registration left standing for the kept item, or null when no
  /// item has one (a merge of items added by hand).
  final String? survivorComputerId;

  /// The registrations folded into [survivorComputerId], in candidate order.
  final List<String> duplicateComputerIds;

  /// The items folded into [keepItemId], in candidate order.
  final List<String> foldItemIds;
}

/// Plans the merge of [candidates] keeping [keepItemId].
///
/// [loose] are registrations with no item: the diver deleted the computer's
/// gear item and kept the device, and only a genuine computer insert ever
/// mints it another. They join the merge as registrations and bring no item.
///
/// The surviving registration is the [defaultSurvivor] among the kept
/// item's own registrations, or, when it was added by hand, among every
/// registration, [loose] included. A repeated item counts once.
///
/// Throws [ArgumentError] when [keepItemId] is not a candidate or there is
/// nothing to merge: one item, no loose registration and fewer than two
/// registrations.
ComputerItemMergePlan planComputerItemMerge({
  required List<MergeCandidate> candidates,
  required String keepItemId,
  List<DiveComputer> loose = const [],
}) {
  final unique = _distinct(candidates);
  final kept = unique.where((c) => c.itemId == keepItemId).firstOrNull;
  if (kept == null) {
    throw ArgumentError.value(keepItemId, 'keepItemId', 'is not a candidate');
  }
  final all = [
    for (final c in unique) ...c.computers,
    for (final c in loose)
      if (!unique.any((u) => u.computers.any((r) => r.id == c.id))) c,
  ];
  if (unique.length + loose.length < 2 && all.length < 2) {
    throw ArgumentError('Nothing to merge: one item with one registration');
  }

  final pool = kept.computers.isNotEmpty ? kept.computers : all;
  final survivor = pool.isEmpty ? null : defaultSurvivor(pool);
  return ComputerItemMergePlan(
    keepItemId: keepItemId,
    survivorComputerId: survivor?.id,
    duplicateComputerIds: [
      for (final c in all)
        if (c.id != survivor?.id) c.id,
    ],
    foldItemIds: [
      for (final c in unique)
        if (c.itemId != keepItemId) c.itemId,
    ],
  );
}

/// The item a merge keeps unless the diver picks another: the one holding
/// the [defaultSurvivor] of every registration, else the first candidate.
String defaultKeptItemId(List<MergeCandidate> candidates) {
  final all = [for (final c in candidates) ...c.computers];
  if (all.isEmpty) return candidates.first.itemId;
  final survivor = defaultSurvivor(all);
  return candidates.firstWhere((c) => c.computers.contains(survivor)).itemId;
}

/// Whether [item] can take part in a merge: a Dive Computer the active
/// diver has, and not Wanted or Not owned unless a registration stands behind
/// it (the rule the Dive Computers list uses). With no active diver, any owner.
bool computerItemQualifies({
  required EquipmentItem item,
  required bool hasRegistration,
  required String? activeDiverId,
}) {
  if (item.type != EquipmentType.computer) return false;
  if (activeDiverId != null && item.diverId != activeDiverId) return false;
  return !item.isOutsideKit || hasRegistration;
}

List<MergeCandidate> _distinct(List<MergeCandidate> candidates) {
  final seen = <String>{};
  return [
    for (final c in candidates)
      if (seen.add(c.itemId)) c,
  ];
}
