import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:intl/intl.dart';

import 'package:submersion/core/buoyancy/body_composition.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/dive_log/presentation/widgets/environment_enum_display.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/equipment_picker_sheet.dart';
import 'package:submersion/features/dive_log/presentation/widgets/pickers/equipment_set_picker_sheet.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set.dart';
import 'package:submersion/features/equipment/presentation/widgets/service_status_indicator.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/features/tank_presets/domain/services/tank_preset_visibility.dart';
import 'package:submersion/features/tank_presets/presentation/providers/tank_preset_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_field.dart';

/// The rig inputs for a weight prediction: gear chips (with set/item
/// pickers), tank preset rows, water type, body weight, and optional height
/// (centimetres, or feet and inches under imperial depth units). Shared by
/// the Weight Planner tool; the plan editor derives tanks/water from the plan.
class RigComposer extends ConsumerWidget {
  final List<EquipmentItem> gear;
  final List<TankPresetEntity> tanks;
  final WaterType waterType;
  final TextEditingController bodyWeightController;
  final TextEditingController heightCmController;
  final TextEditingController heightFeetController;
  final TextEditingController heightInchesController;
  final TextEditingController bodyFatController;

  /// The body fat the prediction assumes when the field is left blank, as
  /// a whole percentage; null hides the readout (the profile lacks the sex
  /// or birth year that makes it worth showing).
  final int? bodyFatEstimate;

  /// BMI derived from the entered weight and height; null hides the readout.
  final double? bmi;
  final UnitFormatter units;
  final bool showSaveBodyWeight;
  final ValueChanged<EquipmentItem> onGearAdded;
  final void Function(EquipmentSet set, List<EquipmentItem> items)
  onGearSetAdded;
  final ValueChanged<EquipmentItem> onGearRemoved;

  /// Ids in [gear] that are parts of an assembly also in [gear]; they show
  /// inside the assembly's chip as a count rather than as chips of their
  /// own (issue #1487).
  final Set<String> partIds;

  /// Number of parts under each assembly id, for the chip label.
  final Map<String, int> partCounts;
  final ValueChanged<TankPresetEntity> onTankAdded;
  final ValueChanged<int> onTankRemoved;
  final void Function(int index, TankPresetEntity preset) onTankChanged;
  final ValueChanged<WaterType> onWaterChanged;
  final VoidCallback onSaveBodyWeight;
  final VoidCallback onChanged;

  const RigComposer({
    super.key,
    required this.gear,
    required this.tanks,
    required this.waterType,
    required this.bodyWeightController,
    required this.heightCmController,
    required this.heightFeetController,
    required this.heightInchesController,
    required this.bodyFatController,
    this.bodyFatEstimate,
    this.bmi,
    required this.units,
    required this.showSaveBodyWeight,
    required this.onGearAdded,
    required this.onGearSetAdded,
    required this.onGearRemoved,
    this.partIds = const {},
    this.partCounts = const {},
    required this.onTankAdded,
    required this.onTankRemoved,
    required this.onTankChanged,
    required this.onWaterChanged,
    required this.onSaveBodyWeight,
    required this.onChanged,
    this.framed = true,
  });

  /// False drops the card and its padding, for a host that supplies its
  /// own surface (the Trim Calculator's panel, issue #5249).
  final bool framed;

  /// A body field's width: weight, height and body fat hold a few digits,
  /// so they sit side by side, each wide enough for its label and no more.
  static const double bodyFieldWidth = 148;

  void _showGearPicker(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scrollController) => EquipmentPickerSheet(
          scrollController: scrollController,
          selectedEquipmentIds: gear.map((e) => e.id).toSet(),
          hideSpare: true,
          hideAssemblyParts: true,
          onEquipmentSelected: (equipment) {
            onGearAdded(equipment);
            Navigator.of(context).pop();
          },
        ),
      ),
    );
  }

  void _showSetPicker(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scrollController) => EquipmentSetPickerSheet(
          scrollController: scrollController,
          requireGear: true,
          onSetSelected: (set, items) {
            onGearSetAdded(set, items);
            Navigator.of(context).pop();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    // `value`, not `valueOrNull`: hiding a preset reloads tankPresetsProvider
    // through its settings dependency, and only `value` keeps the previous
    // list until the filtered one lands (see async_value_reload_test.dart).
    final visiblePresets = ref.watch(tankPresetsProvider).value ?? const [];

    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Wrap, not Row: the two action labels are unconstrained and in
        // longer locales ("Set verwenden", "Ausrüstung hinzufügen") they
        // squeeze the title to nothing and overflow the row. Wrapping keeps
        // every label readable and drops the actions to a second line only
        // when they genuinely do not fit.
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Spacing.s8,
          children: [
            Text(
              context.l10n.equipment_appBar_title,
              style: theme.textTheme.titleMedium,
            ),
            TextButton.icon(
              icon: const Icon(Icons.inventory_2, size: 18),
              label: Text(context.l10n.tools_weight_useSet),
              onPressed: () => _showSetPicker(context),
            ),
            TextButton.icon(
              icon: const Icon(Icons.add, size: 18),
              label: Text(context.l10n.tools_weight_addGear),
              onPressed: () => _showGearPicker(context),
            ),
          ],
        ),
        if (gear.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Spacing.s8),
            child: Text(
              context.l10n.tools_weight_noGear,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          Wrap(
            spacing: Spacing.s8,
            runSpacing: Spacing.s4,
            children: [
              for (final item in gear)
                if (!partIds.contains(item.id))
                  InputChip(
                    avatar: ServiceStatusIndicatorFor(
                      equipmentId: item.id,
                      density: ServiceIndicatorDensity.dot,
                    ),
                    label: Text(switch (partCounts[item.id]) {
                      final n? when n > 0 =>
                        context.l10n.equipment_assemblyChip_label(n, item.name),
                      _ => item.name,
                    }),
                    onDeleted: () => onGearRemoved(item),
                  ),
            ],
          ),
        const SizedBox(height: Spacing.s12),
        // Same overflow shape as the equipment header above.
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Spacing.s8,
          children: [
            Text(
              context.l10n.tools_weight_tanks,
              style: theme.textTheme.titleMedium,
            ),
            TextButton.icon(
              icon: const Icon(Icons.add, size: 18),
              label: Text(context.l10n.tools_weight_addTank),
              onPressed: visiblePresets.isEmpty
                  ? null
                  : () => onTankAdded(visiblePresets.first),
            ),
          ],
        ),
        // Each tank keeps its own preset in its dropdown even after the
        // diver hides it (issue #2305), without offering it to the
        // other tanks; adding a tank offers visible presets only.
        for (final (i, presets) in [
          for (var i = 0; i < tanks.length; i++)
            (i, withKeptTankPresets(visiblePresets, [tanks[i].name])),
        ])
          Row(
            children: [
              // As wide as its longest choice, not the row, and never
              // wider than the row leaves it (issue #5249).
              Flexible(
                child: IntrinsicWidth(
                  child: DropdownButtonFormField<TankPresetEntity>(
                    isExpanded: true,
                    decoration: const InputDecoration(isDense: true),
                    initialValue: presets
                        .where((p) => p.name == tanks[i].name)
                        .firstOrNull,
                    items: [
                      for (final preset in presets)
                        DropdownMenuItem(
                          value: preset,
                          child: Text(
                            preset.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (preset) {
                      if (preset != null) onTankChanged(i, preset);
                    },
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: tanks.length > 1 ? () => onTankRemoved(i) : null,
              ),
            ],
          ),
        const SizedBox(height: Spacing.s12),
        Text(
          context.l10n.tools_weight_waterType,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: Spacing.s4),
        SegmentedButton<WaterType>(
          segments: [
            for (final type in WaterType.values)
              ButtonSegment(
                value: type,
                label: Text(type.localizedName(context.l10n)),
              ),
          ],
          selected: {waterType},
          onSelectionChanged: (selection) => onWaterChanged(selection.first),
        ),
        const SizedBox(height: Spacing.s12),
        // Each holds a few digits, so they share a line and wrap when
        // the room runs out (issue #5249). The labels float always: at
        // this width a resting label would be cut short.
        Wrap(
          spacing: Spacing.s12,
          runSpacing: Spacing.s12,
          crossAxisAlignment: WrapCrossAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _bodyField(
                  NumberField(
                    controller: bodyWeightController,
                    decoration: _bodyDecoration(
                      context.l10n.tools_weight_bodyWeightOptional,
                      suffixText: units.weightSymbol,
                    ),
                    onChanged: (_) => onChanged(),
                  ),
                ),
                if (showSaveBodyWeight && offersLogbookChanges)
                  IconButton(
                    icon: const Icon(Icons.save_outlined),
                    tooltip: context.l10n.tools_weight_saveToProfile,
                    onPressed: onSaveBodyWeight,
                  ),
              ],
            ),
            ..._heightFields(context),
            _bodyField(
              NumberField(
                controller: bodyFatController,
                decoration: _bodyDecoration(
                  context.l10n.bodyWeight_bodyFatLabel,
                ),
                check: (value) => BodyComposition.isPlausibleBodyFat(value)
                    ? null
                    : context.l10n.bodyWeight_bodyFatRange,
                onChanged: (_) => onChanged(),
              ),
            ),
          ],
        ),
        if (bodyFatEstimate != null)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.s4),
            child: Text(
              context.l10n.bodyWeight_bodyFatEstimate(bodyFatEstimate!),
              style: small,
            ),
          ),
        if (bmi != null)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.s4),
            child: Text(
              context.l10n.tools_weight_bmiHelper(
                NumberFormat.decimalPatternDigits(
                  locale: Localizations.localeOf(context).toString(),
                  decimalDigits: 1,
                ).format(bmi),
              ),
              style: small,
            ),
          ),
      ],
    );
    if (!framed) return content;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: content,
      ),
    );
  }

  static Widget _bodyField(Widget field) =>
      SizedBox(width: bodyFieldWidth, child: field);

  static InputDecoration _bodyDecoration(String label, {String? suffixText}) =>
      InputDecoration(
        labelText: label,
        suffixText: suffixText,
        isDense: true,
        floatingLabelBehavior: FloatingLabelBehavior.always,
      );

  /// Height entry in the diver's units. Mirrors the body-weight history
  /// dialog: one centimetre field, or feet and inches side by side.
  List<Widget> _heightFields(BuildContext context) {
    if (units.heightIsMetric) {
      return [
        _bodyField(
          NumberField(
            controller: heightCmController,
            decoration: _bodyDecoration(
              context.l10n.tools_weight_heightOptional,
              suffixText: 'cm',
            ),
            onChanged: (_) => onChanged(),
          ),
        ),
      ];
    }
    return [
      _bodyField(
        NumberField(
          controller: heightFeetController,
          decoration: _bodyDecoration(context.l10n.bodyWeight_heightFeetLabel),
          onChanged: (_) => onChanged(),
        ),
      ),
      _bodyField(
        NumberField(
          controller: heightInchesController,
          decoration: _bodyDecoration(
            context.l10n.bodyWeight_heightInchesLabel,
          ),
          onChanged: (_) => onChanged(),
        ),
      ),
    ];
  }
}
