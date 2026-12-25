import 'package:flutter/material.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/gas_calculators/domain/rmv_calculation.dart';
import 'package:submersion/features/gas_calculators/domain/tank_spec.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/rmv_calculator_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/rmv/rmv_field_pair.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/rmv/rmv_number_field.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/unit_converter/domain/cylinder_conversion.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The rated pressure a cylinder of unknown rating is sized in cubic feet
/// with, as the logbook's own tank size display assumes.
const double _assumedWorkingBar = 200;

/// The size and pressures of cylinder [index] of the RMV calculator.
///
/// In liters the size is the water volume. In cubic feet it is the rated
/// capacity, which says nothing without the pressure it is rated at, so that
/// is a field too.
class RmvCylinderFields extends ConsumerStatefulWidget {
  const RmvCylinderFields({super.key, required this.index});

  final int index;

  @override
  ConsumerState<RmvCylinderFields> createState() => _RmvCylinderFieldsState();
}

class _RmvCylinderFieldsState extends ConsumerState<RmvCylinderFields> {
  double? _cuft;
  double? _workingBar;

  RmvCylinder get _initial =>
      ref.read(rmvCalculatorProvider).inputs.cylinders[widget.index];

  @override
  void initState() {
    super.initState();
    final volume = _initial.volumeLiters;
    _workingBar = _initial.workingPressureBar;
    if (volume != null) {
      _workingBar ??= _assumedWorkingBar;
      _cuft = ratedCuftFor(volume, _workingBar!);
    }
  }

  RmvCalculatorNotifier get _notifier =>
      ref.read(rmvCalculatorProvider.notifier);

  void _sizeFromCuft() {
    final cuft = _cuft;
    final bar = _workingBar;
    _notifier.setSize(
      widget.index,
      volumeLiters: cuft == null || bar == null
          ? null
          : waterLitersFor(cuft, bar),
      workingBar: bar,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final inputs = ref.watch(rmvCalculatorProvider.select((s) => s.inputs));
    final cylinder = inputs.cylinders[widget.index];
    final metric = units.settings.volumeUnit == VolumeUnit.liters;
    final pressureDecimals = units.settings.pressureUnit == PressureUnit.bar
        ? 1
        : 0;
    double? toBar(double? v) => v == null ? null : units.pressureToBar(v);
    double? shown(double? bar) =>
        bar == null ? null : units.convertPressure(bar);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Spacing.s12,
      children: [
        // One cylinder is the usual case and needs no number.
        if (inputs.cylinders.length > 1)
          Text(
            l10n.diveLog_tank_title(widget.index + 1),
            style: Theme.of(context).textTheme.titleSmall,
          )
        else
          _SizeChips(cylinder: cylinder, units: units, metric: metric),
        if (metric)
          RmvNumberField(
            label: l10n.gasCalculators_tankSize,
            unit: units.volumeSymbol,
            value: cylinder.volumeLiters,
            decimals: 1,
            allowZero: false,
            onChanged: (v) => _notifier.setSize(
              widget.index,
              volumeLiters: v,
              workingBar: cylinder.workingPressureBar,
            ),
          )
        else
          RmvFieldPair(
            first: RmvNumberField(
              label: l10n.gasCalculators_tankSize,
              unit: units.volumeSymbol,
              value: _cuft,
              decimals: 1,
              allowZero: false,
              onChanged: (v) {
                _cuft = v;
                _sizeFromCuft();
              },
            ),
            second: RmvNumberField(
              label: l10n.unitConverter_cylinder_workingPressure,
              unit: units.pressureSymbol,
              value: shown(_workingBar),
              decimals: pressureDecimals,
              allowZero: false,
              onChanged: (v) {
                _workingBar = toBar(v);
                _sizeFromCuft();
              },
            ),
          ),
        RmvFieldPair(
          first: RmvNumberField(
            label: l10n.diveLog_tank_label_startPressure,
            unit: units.pressureSymbol,
            value: shown(cylinder.startBar),
            decimals: pressureDecimals,
            onChanged: (v) => _notifier.setStart(widget.index, toBar(v)),
          ),
          second: RmvNumberField(
            label: l10n.diveLog_tank_label_endPressure,
            unit: units.pressureSymbol,
            value: shown(cylinder.endBar),
            decimals: pressureDecimals,
            onChanged: (v) => _notifier.setEnd(widget.index, toBar(v)),
          ),
        ),
        if (inputs.cylinders.length > 1 &&
            cylinder.litersUsed(ref.watch(gasModelProvider)) == null)
          Text(
            l10n.gasCalculators_rmv_notCounted,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}

/// The common cylinders, as the consumption calculator offers them.
class _SizeChips extends ConsumerWidget {
  const _SizeChips({
    required this.cylinder,
    required this.units,
    required this.metric,
  });

  final RmvCylinder cylinder;
  final UnitFormatter units;
  final bool metric;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Wrap(
    spacing: Spacing.s8,
    runSpacing: Spacing.s8,
    children: [
      for (final choice in metric ? metricTankChoices() : imperialTankChoices())
        ChoiceChip(
          label: Text(
            units.formatTankVolume(
              choice.waterVolumeLiters,
              choice.workingPressureBar,
              ratedCapacityCuft: choice.ratedCapacityCuft,
            ),
          ),
          selected:
              cylinder.volumeLiters == choice.waterVolumeLiters &&
              (metric ||
                  cylinder.workingPressureBar == choice.workingPressureBar),
          onSelected: (_) => ref
              .read(rmvCalculatorProvider.notifier)
              .pickSize(
                0,
                volumeLiters: choice.waterVolumeLiters,
                workingBar: choice.workingPressureBar,
              ),
        ),
    ],
  );
}
