import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/refine/refine_choices.dart';
import 'package:submersion/features/dive_log/presentation/widgets/refine/refine_group_tile.dart';
import 'package:submersion/features/dive_log/presentation/utils/filter_option_search.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_filter_gear_attributes_section.dart';
import 'package:submersion/features/dive_log/presentation/widgets/searchable_filter_dropdown.dart';
import 'package:submersion/features/dive_types/domain/favourite_dive_types.dart';
import 'package:submersion/features/dive_types/presentation/dive_type_display.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/features/equipment/domain/models/equipment_attr_condition.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_type_icon.dart';
import 'package:submersion/features/insights/domain/tank_configuration/tank_configuration.dart';
import 'package:submersion/features/insights/presentation/formatters/tank_configuration_labels.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/all_filter_chip.dart';
import 'package:submersion/shared/widgets/forms/number_field.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_gas_class.dart';

const kRefineTankConfigAllChipKey = ValueKey('refine-tank-config-all');
const kRefineTankExtrasAllChipKey = ValueKey('refine-tank-extras-all');
const kRefineEquipmentAllChipKey = ValueKey('refine-equipment-all');

/// The base tank configurations in the order a diver reads them, commonest
/// first, rather than the order the classifier checks them.
const _tankConfigurationOptions = [
  TankBaseConfiguration.singleBackmount,
  TankBaseConfiguration.twinBackmount,
  TankBaseConfiguration.sidemount,
  // Beside Sidemount, so all sidemount dives are two adjacent chips (#5785).
  TankBaseConfiguration.sidemountRebreather,
  TankBaseConfiguration.rebreather,
  TankBaseConfiguration.surfaceSupply,
  TankBaseConfiguration.other,
  TankBaseConfiguration.noTanks,
];

/// A row of chips over one tank axis, always showing every option, led by
/// an All chip that clears the axis. Several chips match any of them.
class _TankChips<T> extends StatelessWidget {
  const _TankChips({
    required this.allChipKey,
    required this.options,
    required this.selected,
    required this.label,
    required this.onChanged,
  });

  final Key allChipKey;
  final List<T> options;
  final List<T> selected;
  final String Function(T) label;
  final ValueChanged<List<T>> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      AllFilterChip(
        key: allChipKey,
        selected: selected.isEmpty,
        onClear: () => onChanged(<T>[]),
      ),
      for (final option in options)
        FilterChip(
          label: Text(label(option)),
          selected: selected.contains(option),
          onSelected: (on) => onChanged(
            on
                ? [...selected, option]
                : [
                    for (final s in selected)
                      if (s != option) s,
                  ],
          ),
        ),
    ],
  );
}

/// The Refine panel's Gas and equipment group (#2773): dive type, gas mix,
/// tank configuration, equipment used, gear attributes, suit thickness and
/// dive computer.
class RefineGasEquipmentGroup extends ConsumerStatefulWidget {
  const RefineGasEquipmentGroup({
    super.key,
    required this.draft,
    required this.onChanged,
    this.ownerId,
  });

  final DiveFilterState draft;
  final ValueChanged<DiveFilterState> onChanged;

  /// Whose records the group offers, or null for the active diver's; see
  /// [RefineChoices].
  final String? ownerId;

  /// The DiveFilterState fields this group edits (read by the axis guard).
  static const fields = {
    'diveTypeId',
    'gasClass',
    'tankConfigurations',
    'tankExtras',
    'equipmentIds',
    'equipmentAttrConditions',
    'computerId',
  };

  static int activeCount(DiveFilterState f) => [
    f.diveTypeId != null,
    f.gasClass != null,
    f.tankConfigurations.isNotEmpty,
    f.tankExtras.isNotEmpty,
    f.equipmentIds.isNotEmpty,
    f.equipmentAttrConditions.isNotEmpty,
    f.computerId != null,
  ].where((active) => active).length;

  static String title(AppLocalizations l10n) =>
      l10n.diveLog_search_section_gasEquipment;

  /// Drops a computer deleted since the filter was set, so it applies as
  /// All computers. A list still loading says nothing about whether the
  /// computer exists, so the id is kept (#1064).
  static DiveFilterState resolveOnApply(
    DiveFilterState d,
    AsyncValue<List<DiveComputer>> computers,
  ) {
    final id = d.computerId;
    final list = computers.valueOrNull;
    if (id == null || list == null || list.any((c) => c.id == id)) return d;
    return d.copyWith(clearComputerId: true);
  }

  @override
  ConsumerState<RefineGasEquipmentGroup> createState() =>
      _RefineGasEquipmentGroupState();
}

class _RefineGasEquipmentGroupState
    extends ConsumerState<RefineGasEquipmentGroup> {
  double? _suitMin;
  double? _suitMax;
  EquipmentType? _gearCategory;
  List<EquipmentAttrCondition> _gearConditions = const [];

  @override
  void initState() {
    super.initState();
    for (final condition in widget.draft.equipmentAttrConditions) {
      if (condition.isSuitThickness) {
        _suitMin = condition.min;
        _suitMax = condition.max;
      } else {
        _gearConditions = [..._gearConditions, condition];
        if (condition.types.length == 1) {
          _gearCategory ??= condition.types.first;
        }
      }
    }
  }

  void _writeConditions() => widget.onChanged(
    widget.draft.copyWith(
      equipmentAttrConditions: [
        if (_suitMin != null || _suitMax != null)
          EquipmentAttrCondition.suitThickness(min: _suitMin, max: _suitMax),
        ..._gearConditions,
      ],
    ),
  );

  /// Suit thickness in the diver's locale: blank clears, unreadable keeps
  /// [previous] while the field shows its error (#1900, #1091).
  static double? _thickness(String text, double? previous) =>
      switch (readNumber(text)) {
        NumberValue(:final value) => value,
        NumberBlank() => null,
        NumberInvalid() => previous,
      };

  Widget _thicknessField(
    BuildContext context, {
    required Key key,
    required String label,
    required double? value,
    required ValueChanged<String> onChanged,
  }) => TextFormField(
    key: key,
    initialValue: value == null ? '' : formatDecimalForInput(value),
    decoration: InputDecoration(labelText: label),
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: numberInputFormatters(),
    autovalidateMode: AutovalidateMode.onUserInteraction,
    validator: numberValidator(context),
    onChanged: onChanged,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final d = widget.draft;
    void setGas(DiveGasClass? gas) =>
        widget.onChanged(d.copyWith(gasClass: gas, clearGasClass: gas == null));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RefineSubLabel(l10n.diveLog_filter_sectionDiveType),
        ref
            .watch(refineDiveTypes(widget.ownerId))
            .when(
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => Text(l10n.diveLog_listPage_errorLoading(e)),
              data: (types) => SearchableFilterDropdown<String>(
                value: d.diveTypeId,
                allOptionLabel: l10n.diveLog_filter_allTypes,
                searchHintText: l10n.diveLog_filter_searchTypesHint,
                icon: Icons.category,
                options: [
                  // Starred types lead, as in the type checklist (#4413).
                  // Hidden built-ins stay listed here, as they always have,
                  // but hiding wins over a star: they are not lifted.
                  for (final type in favouritesFirst(
                    types,
                    ref.watch(liftedFavouriteDiveTypeIdsProvider),
                    idOf: (t) => t.id,
                  ))
                    FilterDropdownOption(
                      value: type.id,
                      label: type.localizedName(l10n),
                    ),
                ],
                onChanged: (v) => widget.onChanged(
                  d.copyWith(diveTypeId: v, clearDiveType: v == null),
                ),
              ),
            ),
        RefineSubLabel(l10n.diveLog_filter_sectionGasMix),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            // A dive's gas class from its bottom gas (issue #5510), as
            // Insights counts it.
            for (final (label, gas) in <(String, DiveGasClass?)>[
              (l10n.diveLog_filter_gasAll, null),
              (l10n.insights_focus_gas_air, DiveGasClass.air),
              (l10n.insights_focus_gas_nitrox, DiveGasClass.nitrox),
              (l10n.insights_focus_gas_trimix, DiveGasClass.trimix),
            ])
              ChoiceChip(
                label: Text(label),
                selected: d.gasClass == gas,
                onSelected: (selected) {
                  if (selected) setGas(gas);
                },
              ),
          ],
        ),
        RefineSubLabel(l10n.diveLog_filter_sectionTankConfiguration),
        _TankChips(
          allChipKey: kRefineTankConfigAllChipKey,
          options: _tankConfigurationOptions,
          selected: d.tankConfigurations,
          label: (c) => tankBaseConfigurationLabel(l10n, c),
          onChanged: (v) => widget.onChanged(d.copyWith(tankConfigurations: v)),
        ),
        RefineSubLabel(l10n.diveLog_filter_sectionTankExtras),
        _TankChips(
          allChipKey: kRefineTankExtrasAllChipKey,
          options: TankConfigurationExtra.values,
          selected: d.tankExtras,
          label: (e) => tankConfigurationExtraLabel(l10n, e),
          onChanged: (v) => widget.onChanged(d.copyWith(tankExtras: v)),
        ),
        RefineSubLabel(l10n.diveLog_search_label_equipment),
        ref
            .watch(refineEquipment(widget.ownerId))
            .when(
              loading: () => const LinearProgressIndicator(),
              error: (_, _) => Text(l10n.diveLog_search_errorLoadingEquipment),
              data: (all) {
                // Wishlist gear (#2025) is never on a dive, so it gets no
                // chip, unless the filter already holds it: then it stays
                // visible so the diver can clear it.
                final items = [
                  for (final item in all)
                    if (!item.isWanted || d.equipmentIds.contains(item.id))
                      item,
                ];
                // A held item that has since gone still needs the row, so
                // All can clear it.
                return items.isEmpty && d.equipmentIds.isEmpty
                    ? Text(
                        l10n.diveLog_equipmentPicker_noEquipment,
                        style: const TextStyle(fontStyle: FontStyle.italic),
                      )
                    : Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          AllFilterChip(
                            key: kRefineEquipmentAllChipKey,
                            selected: d.equipmentIds.isEmpty,
                            onClear: () => widget.onChanged(
                              d.copyWith(equipmentIds: const []),
                            ),
                          ),
                          for (final item in items)
                            FilterChip(
                              avatar: Icon(equipmentItemIcon(item), size: 18),
                              label: Text(item.name),
                              selected: d.equipmentIds.contains(item.id),
                              onSelected: (selected) => widget.onChanged(
                                d.copyWith(
                                  equipmentIds: selected
                                      ? [...d.equipmentIds, item.id]
                                      // Every copy goes: an imported filter
                                      // can carry an id twice.
                                      : [
                                          for (final id in d.equipmentIds)
                                            if (id != item.id) id,
                                        ],
                                ),
                              ),
                            ),
                        ],
                      );
              },
            ),
        RefineSubLabel(l10n.diveLog_filter_sectionSuitThickness),
        Row(
          children: [
            Expanded(
              child: _thicknessField(
                context,
                key: const ValueKey('refine-suit-min'),
                label: l10n.diveLog_filter_thicknessMin,
                value: _suitMin,
                onChanged: (text) {
                  _suitMin = _thickness(text, _suitMin);
                  _writeConditions();
                },
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: _thicknessField(
                context,
                key: const ValueKey('refine-suit-max'),
                label: l10n.diveLog_filter_thicknessMax,
                value: _suitMax,
                onChanged: (text) {
                  _suitMax = _thickness(text, _suitMax);
                  _writeConditions();
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        DiveFilterGearAttributesSection(
          ownerId: widget.ownerId,
          category: _gearCategory,
          conditions: _gearConditions,
          onChanged: (category, conditions) {
            setState(() {
              _gearCategory = category;
              _gearConditions = conditions;
            });
            _writeConditions();
          },
        ),
        RefineSubLabel(l10n.diveLog_filter_sectionDiveComputer),
        ref
            .watch(refineDiveComputers(widget.ownerId))
            .when(
              loading: () => const LinearProgressIndicator(),
              error: (_, _) => Text(l10n.transfer_computers_errorLoading),
              data: (computers) {
                // Every registered computer is offered, serial or not (#1064).
                if (computers.isEmpty) {
                  return Text(
                    l10n.diveLog_filter_noComputersRegistered,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  );
                }
                // A computer deleted since the filter was set shows as All;
                // the draft itself is corrected on apply (resolveOnApply).
                final valid = computers.any((c) => c.id == d.computerId)
                    ? d.computerId
                    : null;
                return SearchableFilterDropdown<String>(
                  value: valid,
                  allOptionLabel: l10n.diveLog_filter_allComputers,
                  searchHintText: l10n.diveLog_filter_searchComputersHint,
                  icon: Icons.watch,
                  options: [
                    for (final c in computers)
                      FilterDropdownOption(
                        value: c.id,
                        label: c.displayName,
                        // Findable by the make and model printed on it.
                        searchText: buildFilterSearchText([
                          c.displayName,
                          c.manufacturer,
                          c.model,
                        ]),
                      ),
                  ],
                  onChanged: (v) => widget.onChanged(
                    d.copyWith(computerId: v, clearComputerId: v == null),
                  ),
                );
              },
            ),
      ],
    );
  }
}
