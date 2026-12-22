import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/models/sort_state_codec.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

// The Equipment page's own item sort, kept out of equipment_providers.dart
// (which re-exports it) so the sort fields can grow without growing that
// file further (issue #2149).

/// Equipment sort state provider.
///
/// Ascending means A to Z and oldest first, the same as the dive surfaces'
/// `EquipmentArrangement`, because both sheets now share one layout and the
/// same arrow must mean the same thing on each.
///
/// Comes back as the diver left it (issue #3748): the active diver's saved
/// sort, or the starting order below when there is none (or this build
/// cannot read it). Change it through `ListArrangementWrites`.
final equipmentSortProvider = Provider<SortState<EquipmentSortField>>(
  (ref) =>
      decodeSortState(
        ref.watch(
          settingsProvider.select((s) => s.listArrangements.equipmentSort),
        ),
        EquipmentSortField.values,
      ) ??
      equipmentStartingSort,
);

/// The Equipment page's sort before the diver changes it: A to Z.
const equipmentStartingSort = SortState<EquipmentSortField>(
  field: EquipmentSortField.name,
  direction: SortDirection.ascending,
);

/// Apply sorting to a list of equipment items.
///
/// [serviceUrgency] is the most-urgent clock per equipment id (from
/// [equipmentServiceUrgencyProvider]); it is only consulted for the
/// [EquipmentSortField.serviceDue] field.
List<EquipmentItem> applyEquipmentSorting(
  List<EquipmentItem> equipment,
  SortState<EquipmentSortField> sort, {
  Map<String, ServiceClockStatus> serviceUrgency = const {},
}) {
  return List<EquipmentItem>.from(equipment)
    ..sort(equipmentSortComparator(sort, serviceUrgency: serviceUrgency));
}

/// The Equipment page's item order as a comparator.
///
/// Separate from [applyEquipmentSorting] so the grouped list can hand it to
/// `arrangeEquipment`, which orders the type axis itself and needs only the
/// order inside each group.
///
/// Matches the arranger's conventions: names compare case-insensitively,
/// undated gear sorts last in both directions, and every field falls through
/// to a name-then-id tie-break that is never inverted. List.sort is not
/// stable, so without the tie-break equal items reorder between rebuilds.
Comparator<EquipmentItem> equipmentSortComparator(
  SortState<EquipmentSortField> sort, {
  Map<String, ServiceClockStatus> serviceUrgency = const {},
}) {
  // Rank for the service-due sort: overdue (2) > dueSoon (1) > ok (0); items
  // with no clock rank -1 so they sort last on ascending (most-urgent first).
  int urgencyRank(EquipmentItem e) =>
      serviceUrgency[e.id]?.severity.index ?? -1;

  // Lowercased once per item rather than per comparison, as the arranger does.
  final lowerNames = <String, String>{};
  String lowerName(EquipmentItem item) =>
      lowerNames[item.id] ??= item.name.toLowerCase();

  DateTime? dateOf(EquipmentItem item) => switch (sort.field) {
    EquipmentSortField.purchaseDate => item.purchaseDate,
    EquipmentSortField.lastServiceDate => item.lastServiceDate,
    _ => null,
  };
  final byDate =
      sort.field == EquipmentSortField.purchaseDate ||
      sort.field == EquipmentSortField.lastServiceDate;

  // Read once per item, as the names are: the attribute lookup walks the
  // item's attribute list (issue #2149).
  final lengths = <String, double?>{};
  double? lengthOf(EquipmentItem item) => lengths.putIfAbsent(
    item.id,
    () => item.attrNum(EquipmentAttrKeys.hoseLength),
  );
  final byLength = sort.field == EquipmentSortField.hoseLength;

  return (a, b) {
    if (byDate) {
      // Undated gear sorts last in BOTH directions, so flipping the direction
      // never buries the dated items the diver was looking for.
      final aMissing = dateOf(a) == null;
      final bMissing = dateOf(b) == null;
      if (aMissing != bMissing) return aMissing ? 1 : -1;
    }
    if (byLength) {
      // Gear with no hose length (every non-hose, and a hose whose length
      // was never typed) sorts last in both directions, as undated gear does.
      final aMissing = lengthOf(a) == null;
      final bMissing = lengthOf(b) == null;
      if (aMissing != bMissing) return aMissing ? 1 : -1;
    }

    int primary;
    switch (sort.field) {
      case EquipmentSortField.name:
        primary = lowerName(a).compareTo(lowerName(b));
      case EquipmentSortField.purchaseDate:
      case EquipmentSortField.lastServiceDate:
        final da = dateOf(a), db = dateOf(b);
        primary = da == null || db == null ? 0 : da.compareTo(db);
      case EquipmentSortField.serviceDue:
        final ra = urgencyRank(a), rb = urgencyRank(b);
        if (ra != rb) {
          // Higher rank = more urgent; ascending lists most urgent first.
          primary = rb.compareTo(ra);
        } else {
          final da = serviceUrgency[a.id]?.dueDate;
          final db = serviceUrgency[b.id]?.dueDate;
          primary = (da ?? DateTime(9999)).compareTo(db ?? DateTime(9999));
        }
      case EquipmentSortField.hoseLength:
        final la = lengthOf(a), lb = lengthOf(b);
        primary = la == null || lb == null ? 0 : la.compareTo(lb);
    }
    if (sort.direction == SortDirection.descending) primary = -primary;
    if (primary != 0) return primary;

    final byName = lowerName(a).compareTo(lowerName(b));
    return byName != 0 ? byName : a.id.compareTo(b.id);
  };
}
