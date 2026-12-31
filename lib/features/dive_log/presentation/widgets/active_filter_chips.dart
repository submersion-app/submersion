import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/query/presentation/query_tree_edit.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/active_filter_chip_labels.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_date_chip_label.dart';
import 'package:submersion/features/dive_log/presentation/widgets/refine/refine_choices.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/dive_role_display.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/dive_types/presentation/dive_type_display.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/features/query/presentation/dive_query_chips.dart';
import 'package:submersion/features/query/presentation/providers/query_unit_prefs_provider.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One removable chip per active axis of the filter in [filterProvider].
/// Shared by the dive list's filter bar and the Connections Filter tab, so
/// both describe a filter the same way.
List<Widget> activeDiveFilterChips(
  BuildContext context,
  WidgetRef ref,
  StateProvider<DiveFilterState> filterProvider,
) {
  final filter = ref.watch(filterProvider);
  final units = ref.watch(unitFormatterProvider);
  final chips = <Widget>[];
  final owner = filterProvider == diveFilterProvider
      ? ref.watch(otherDiveListOwnerProvider)
      : null;

  // "All dives" (#2773): the axes stay visible but dimmed and locked, so
  // the diver sees what will come back when the search returns to them.
  final suspended = filter.axesSuspended;
  Widget axisChip(String label, VoidCallback onRemove) =>
      _chip(context, label, suspended ? null : onRemove, dimmed: suspended);

  if (filter.startDate != null || filter.endDate != null) {
    String dateText;
    if (filter.startDate != null && filter.endDate != null) {
      dateText = context.l10n.diveLog_filterChip_dateRange(
        units.formatMonthDayWithYear(filter.startDate),
        units.formatMonthDayWithYear(filter.endDate),
      );
    } else if (filter.startDate != null) {
      dateText = context.l10n.diveLog_filterChip_from(
        units.formatMonthDayWithYear(filter.startDate),
      );
    } else {
      dateText = context.l10n.diveLog_filterChip_until(
        units.formatMonthDayWithYear(filter.endDate),
      );
    }
    chips.add(
      axisChip(dateText, () {
        ref.read(filterProvider.notifier).state = filter.copyWith(
          clearStartDate: true,
          clearEndDate: true,
        );
      }),
    );
  }

  if (filter.diveTypeId != null) {
    final diveTypeName =
        ref
            .watch(diveTypeProvider(filter.diveTypeId!))
            .value
            ?.localizedName(context.l10n) ??
        builtInDiveTypeName(context.l10n, filter.diveTypeId!) ??
        filter.diveTypeId!;
    chips.add(
      axisChip(diveTypeName, () {
        ref.read(filterProvider.notifier).state = filter.copyWith(
          clearDiveType: true,
        );
      }),
    );
  }

  if (filter.siteId != null) {
    final siteName =
        ref.watch(siteProvider(filter.siteId!)).value?.name ??
        context.l10n.diveLog_edit_row_site;
    chips.add(
      axisChip(siteName, () {
        ref.read(filterProvider.notifier).state = filter.copyWith(
          clearSiteId: true,
        );
      }),
    );
  }

  if (filter.tripId != null) {
    final tripName =
        ref.watch(tripByIdProvider(filter.tripId!)).value?.name ??
        context.l10n.diveLog_edit_row_trip;
    chips.add(
      axisChip(tripName, () {
        ref.read(filterProvider.notifier).state = filter.copyWith(
          clearTripId: true,
        );
      }),
    );
  }

  if (filter.diveCenterId != null) {
    final centerName =
        ref.watch(diveCenterByIdProvider(filter.diveCenterId!)).value?.name ??
        context.l10n.diveLog_search_label_diveCenter;
    chips.add(
      axisChip(centerName, () {
        ref.read(filterProvider.notifier).state = filter.copyWith(
          clearDiveCenterId: true,
        );
      }),
    );
  }

  if (filter.equipmentIds.isNotEmpty) {
    final label = filter.equipmentIds.length == 1
        ? (ref
                  .watch(equipmentItemProvider(filter.equipmentIds.first))
                  .value
                  ?.name ??
              context.l10n.diveLog_edit_section_equipment)
        : context.l10n.diveLog_filterChip_equipmentCount(
            filter.equipmentIds.length,
          );
    chips.add(
      axisChip(label, () {
        ref.read(filterProvider.notifier).state = filter.copyWith(
          equipmentIds: [],
        );
      }),
    );
  }

  if (filter.minDepth != null || filter.maxDepth != null) {
    // Bounds are stored in meters; show them in the diver's depth unit.
    final unit = units.depthSymbol;
    final minValue = filter.minDepth == null
        ? null
        : units.convertDepth(filter.minDepth!).round();
    final maxValue = filter.maxDepth == null
        ? null
        : units.convertDepth(filter.maxDepth!).round();
    String depthText;
    if (minValue != null && maxValue != null) {
      depthText = '$minValue-$maxValue$unit';
    } else if (minValue != null) {
      depthText = '>$minValue$unit';
    } else {
      depthText = '<${maxValue!}$unit';
    }
    chips.add(
      axisChip(depthText, () {
        ref.read(filterProvider.notifier).state = filter.copyWith(
          clearMinDepth: true,
          clearMaxDepth: true,
        );
      }),
    );
  }

  // Every axis the blocks above and below do not cover: Explore's axes
  // (#2195) plus the older ones this function has no block for (rating,
  // weekdays, O2, bottom time, computer, custom field, deco, attributes),
  // so a filter, including an Explore handoff, is never invisible.
  for (final extra in activeFilterChipLabels(
    filter,
    context.l10n,
    units.settings,
    siteName: (id) => ref.watch(siteProvider(id)).value?.name,
    speciesName: (id) =>
        ref.watch(speciesProvider(id)).value?.localizedCommonName(context.l10n),
    computerName: (id) => ref
        .watch(refineDiveComputers(owner))
        .value
        ?.where((c) => c.id == id)
        .firstOrNull
        ?.name,
  )) {
    chips.add(
      axisChip(extra.label, () {
        ref.read(filterProvider.notifier).state = extra.clear(filter);
      }),
    );
  }

  // Handoffs with no Refine control (a buddy's "View all" sets both) still
  // get a removable chip each, so they are never stuck behind Clear all.
  if (filter.buddyId != null) {
    final name = ref
        .watch(refineBuddies(owner))
        .value
        ?.where((b) => b.id == filter.buddyId)
        .firstOrNull
        ?.labelWithSuffix;
    chips.add(
      axisChip(name ?? context.l10n.diveLog_filter_sectionBuddy, () {
        ref.read(filterProvider.notifier).state = filter.copyWith(
          clearBuddyId: true,
        );
      }),
    );
  }

  if (filter.diveIds.isNotEmpty) {
    chips.add(
      axisChip(
        filter.diveIdsLabel == null
            ? context.l10n.connections_selection_dives(filter.diveIds.length)
            : context.l10n.diveLog_filterChip_namedDives(
                filter.diveIdsLabel!,
                filter.diveIds.length,
              ),
        () {
          ref.read(filterProvider.notifier).state = filter.copyWith(
            clearDiveIds: true,
          );
        },
      ),
    );
  }

  if (filter.favoritesOnly == true) {
    chips.add(
      axisChip(context.l10n.diveLog_filterChip_favorites, () {
        ref.read(filterProvider.notifier).state = filter.copyWith(
          clearFavoritesOnly: true,
        );
      }),
    );
  }

  if (filter.noBuddyOnly == true) {
    chips.add(
      axisChip(context.l10n.diveLog_filterChip_noBuddy, () {
        ref.read(filterProvider.notifier).state = filter.copyWith(
          clearNoBuddyOnly: true,
        );
      }),
    );
  }

  // The diver's own role (#4409): Not set is one more choice on the axis.
  final roleChoices =
      filter.diverRoleIds.length + (filter.noRoleOnly == true ? 1 : 0);
  if (roleChoices > 0) {
    final String label;
    if (roleChoices > 1) {
      label = context.l10n.diveLog_filterChip_roleCount(roleChoices);
    } else if (filter.noRoleOnly == true) {
      label = context.l10n.diveLog_filterChip_noRole;
    } else {
      final id = filter.diverRoleIds.single;
      final role = ref.watch(diveRoleMapProvider).value?[id];
      label = (role ?? DiveRole.synthetic(id)).localizedName(context.l10n);
    }
    chips.add(
      axisChip(label, () {
        ref.read(filterProvider.notifier).state = filter.copyWith(
          clearNoRoleOnly: true,
          clearDiverRoleIds: true,
        );
      }),
    );
  }

  if (filter.noEntryMethodOnly == true) {
    chips.add(
      axisChip(context.l10n.diveLog_filterChip_noEntryMethod, () {
        ref.read(filterProvider.notifier).state = filter.copyWith(
          clearNoEntryMethodOnly: true,
        );
      }),
    );
  }

  if (filter.tagIds.isNotEmpty) {
    final tagCount = filter.tagIds.length;
    chips.add(
      axisChip(context.l10n.diveLog_detail_tagCount(tagCount), () {
        ref.read(filterProvider.notifier).state = filter.copyWith(
          clearTagIds: true,
        );
      }),
    );
  }

  if (filter.buddyNameFilter != null && filter.buddyNameFilter!.isNotEmpty) {
    chips.add(
      axisChip(filter.buddyNameFilter!, () {
        ref.read(filterProvider.notifier).state = filter.copyWith(
          clearBuddyNameFilter: true,
        );
      }),
    );
  }

  // The advanced query: one chip per top-level AND child, printed in the
  // diver's units (#2365).
  final queryLabels = diveQueryChipLabels(
    filter.query,
    ref.watch(queryUnitPrefsProvider),
  );
  final queryParts = topLevelConjuncts(filter.query);
  for (var i = 0; i < queryLabels.length; i++) {
    final date = diveDateChipLabel(
      queryParts[i],
      l10n: context.l10n,
      units: units,
    );
    chips.add(
      _chip(context, date ?? queryLabels[i], () {
        ref.read(filterProvider.notifier).state = removeDiveQueryChip(
          filter,
          i,
        );
      }, isDate: date != null),
    );
  }

  return chips;
}

Widget _chip(
  BuildContext context,
  String label,
  VoidCallback? onRemove, {
  bool dimmed = false,
  bool isDate = false,
}) {
  final scheme = Theme.of(context).colorScheme;
  final chip = Padding(
    padding: const EdgeInsetsDirectional.only(end: 8),
    child: Chip(
      // A date is understood, not searched for as text (#3457), so it reads
      // apart from the word chips beside it.
      avatar: isDate
          ? Icon(
              Icons.calendar_today,
              size: 14,
              color: scheme.onPrimaryContainer,
            )
          : null,
      backgroundColor: isDate ? scheme.primaryContainer : null,
      side: isDate ? BorderSide(color: scheme.primary) : null,
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          color: isDate ? scheme.onPrimaryContainer : null,
        ),
      ),
      deleteIcon: const Icon(Icons.close, size: 16),
      deleteIconColor: isDate ? scheme.onPrimaryContainer : null,
      onDeleted: onRemove,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
    ),
  );
  return dimmed ? Opacity(opacity: 0.4, child: chip) : chip;
}
