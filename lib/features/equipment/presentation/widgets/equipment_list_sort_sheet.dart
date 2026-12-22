import 'package:flutter/material.dart';

import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/constants/sort_options_display.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/models/sort_state_codec.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_type_order.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_arrangement_provider.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_sort_sheet_layout.dart';
import 'package:submersion/features/equipment/presentation/widgets/group_by_location_switch.dart';
import 'package:submersion/features/equipment/presentation/widgets/nest_parts_switch.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Opens the Equipment page's sort sheet.
///
/// Shared by the phone app bar, the master-detail compact bar and table
/// mode's toolbar so all three edit the same sort. Table mode passes
/// [showGrouping] false: the table stays flat, so grouping controls there
/// would change nothing on screen.
Future<void> showEquipmentListSortSheet(
  BuildContext context, {
  bool showGrouping = true,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => EquipmentListSortSheet(showGrouping: showGrouping),
  );
}

/// The Equipment page's sort sheet: the shared gear grouping on top, the
/// page's own item sort below.
///
/// The grouping controls edit the one gear arrangement every surface shares,
/// so grouping the inventory here also groups the gear on a dive. The item
/// sort stays the page's own because it offers Service Due, which needs the
/// clock-urgency map the dive surfaces never load.
class EquipmentListSortSheet extends ConsumerWidget {
  const EquipmentListSortSheet({super.key, this.showGrouping = true});

  final bool showGrouping;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final sort = ref.watch(equipmentSortProvider);
    // The type order is the first key whether or not headings are drawn: a
    // flat list is still ordered by type before this sort. Without the
    // grouping controls (the table) this sort is the only key, so "Then by"
    // would name a first key that is not there.
    //
    // The table's sheet never touches the arrangement, so it is only watched
    // when the grouping is shown: watching it would otherwise start the
    // arrangement notifier's settings read and subscription for nothing.
    final typesOrderFirst =
        showGrouping &&
        ref.watch(equipmentArrangementProvider).typeOrder !=
            EquipmentTypeOrder.none;

    // Builds on the saved sort as it is when the change applies rather than
    // the `sort` this build saw: the sheet stays open, and two taps before
    // the save lands would otherwise both start from the same snapshot, the
    // second undoing the first. Saved for the diver (issue #3748). The
    // change can run after the sheet is closed (it waits for the diver's
    // settings to load), so it must not touch this widget's ref.
    void updateSort({EquipmentSortField? field, SortDirection? direction}) {
      // The table re-sorts its rows by any column header the diver clicked,
      // which would hide the order picked here (issue #2149). The table's
      // sheet is the one without the grouping, so it hands the order back.
      if (!showGrouping) {
        ref.read(equipmentTableConfigProvider.notifier).clearSort();
      }
      ref.read(settingsProvider.notifier).updateListArrangements((saved) {
        final current =
            decodeSortState(saved.equipmentSort, EquipmentSortField.values) ??
            equipmentStartingSort;
        return saved.copyWith(
          equipmentSort: encodeSortState(
            SortState(
              field: field ?? current.field,
              direction: direction ?? current.direction,
            ),
          ),
        );
      });
    }

    return EquipmentSortSheetLayout<EquipmentSortField>(
      direction: sort.direction,
      onDirectionChanged: (direction) => updateSort(direction: direction),
      fieldsLabel: typesOrderFirst
          ? l10n.equipment_arrange_itemOrderLabel
          : l10n.equipment_arrange_itemOrderLabelFlat,
      fields: EquipmentSortField.values,
      selectedField: sort.field,
      fieldLabel: (field) => field.localizedName(l10n),
      fieldIcon: (field) => field.icon,
      onFieldSelected: (field) => updateSort(field: field),
      showGrouping: showGrouping,
      // Page-only switches: where gear is kept, and parts under their
      // assembly (issue #5071).
      pageGrouping: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [GroupByLocationSwitch(), NestPartsSwitch()],
      ),
    );
  }
}
