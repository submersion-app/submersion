import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/gas_calculators/domain/blending/top_up.dart';
import 'package:submersion/features/gas_calculators/presentation/info/calculator_info.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/fill_calculators_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/gas_blender_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_error_card.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_field_parsing.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_formatting.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_mix_row.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_number_field.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_section_title.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_step_table.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/fill_calculator_frame.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/fill_cylinder_card.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/fill_notices.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/fill_result_card.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/info_sheet/info_units.dart';

/// Partial-pressure nitrox: oxygen first, then the top-up gas.
class NitroxFillCalculator extends StatelessWidget {
  const NitroxFillCalculator({super.key});

  @override
  Widget build(BuildContext context) =>
      FillCalculatorFrame(builder: (key) => _NitroxFillForm(key: key));
}

class _NitroxFillForm extends ConsumerStatefulWidget {
  const _NitroxFillForm({super.key});

  @override
  ConsumerState<_NitroxFillForm> createState() => _NitroxFillFormState();
}

class _NitroxFillFormState extends ConsumerState<_NitroxFillForm> {
  late final TextEditingController _targetPressure;
  late final TextEditingController _targetO2;
  late final TextEditingController _topUpO2;

  @override
  void initState() {
    super.initState();
    final units = ref.read(unitFormatterProvider);
    final fill = ref.read(nitroxFillProvider);
    _targetPressure = TextEditingController(
      text: formatRoundedForInput(
        units.convertPressure(fill.targetPressureBar),
        pressureDecimalsFor(units.settings.pressureUnit),
      ),
    );
    _targetO2 = TextEditingController(
      text: formatDecimalForInput(fill.targetO2),
    );
    _topUpO2 = TextEditingController(text: formatDecimalForInput(fill.topUpO2));
  }

  @override
  void dispose() {
    _targetPressure.dispose();
    _targetO2.dispose();
    _topUpO2.dispose();
    super.dispose();
  }

  void _update(NitroxFill Function(NitroxFill fill) change) =>
      ref.read(nitroxFillProvider.notifier).update(change);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final fill = ref.watch(nitroxFillProvider);
    final outcome = ref.watch(nitroxFillResultProvider);

    return FillCalculatorLayout(
      children: [
        FillCylinderCard(
          title: l10n.gasCalculators_blender_startCylinder,
          value: fill.start,
          showHelium: false,
          onChanged: (start) => _update((f) => f.copyWith(start: start)),
          infoTitle: l10n.gasBlender_nitrox_title,
          info: (context) =>
              calculatorInfo(context.l10n, infoUnits(context), 'nitrox'),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(Spacing.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BlenderSectionTitle(l10n.gasCalculators_blender_targetFill),
                BlenderMixRow(
                  pressureSymbol: units.pressureSymbol,
                  pressureMaxIntDigits: fillPressureDigits(
                    units.settings.pressureUnit,
                  ),
                  pressureController: _targetPressure,
                  o2Controller: _targetO2,
                  onPressure: (text) {
                    final shown = pressureOrKeep(text);
                    if (shown == null) return; // the field shows why
                    _update(
                      (f) => f.copyWith(
                        targetPressureBar: units.pressureToBar(shown),
                      ),
                    );
                  },
                  onMix: () => _update(
                    (f) => f.copyWith(
                      targetO2: mixPercentOrKeep(_targetO2.text, f.targetO2),
                    ),
                  ),
                ),
                const SizedBox(height: Spacing.s12),
                BlenderNumberField(
                  controller: _topUpO2,
                  label:
                      '${l10n.gasBlender_topUpGas}: '
                      '${l10n.gasCalculators_blender_o2} (%)',
                  onChanged: (text) => _update(
                    (f) =>
                        f.copyWith(topUpO2: mixPercentOrKeep(text, f.topUpO2)),
                  ),
                ),
              ],
            ),
          ),
        ),
        ..._result(context, units, fill, outcome),
      ],
    );
  }

  List<Widget> _result(
    BuildContext context,
    UnitFormatter units,
    NitroxFill fill,
    BlenderOutcome outcome,
  ) {
    final l10n = context.l10n;
    final result = outcome.result;
    if (result == null) {
      return [
        BlenderErrorCard(
          text: isPureNitrogen(GasMix(o2: fill.topUpO2))
              ? l10n.gasBlender_error_topUpGasNitrogen
              : blendErrorText(
                  l10n,
                  units,
                  outcome.error!,
                  drainToBar: outcome.drainToBar,
                ),
        ),
      ];
    }
    final target = GasMix(o2: fill.targetO2);
    final (working, deco) = ref.watch(
      settingsProvider.select((s) => (s.ppO2MaxWorking, s.ppO2MaxDeco)),
    );
    final decimals = pressureDecimalsFor(units.settings.pressureUnit);
    final settledTemp = ref.watch(blenderSettledTempProvider);
    final color = Theme.of(context).colorScheme.onPrimaryContainer;

    return [
      FillResultCard(
        title: l10n.gasCalculators_blender_procedure,
        children: [
          BlenderStepTable(
            steps: result.steps,
            units: units,
            decimals: decimals,
          ),
          if (ref.watch(blenderFillTempProvider) != settledTemp)
            Padding(
              padding: const EdgeInsets.only(top: Spacing.s8),
              child: Text(
                l10n.gasCalculators_blender_settlesTo(
                  units.formatPressure(
                    result.settledPressureBar,
                    decimals: decimals,
                  ),
                  units.formatTemperature(settledTemp, decimals: 0),
                ),
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: color),
              ),
            ),
          const Divider(height: Spacing.s24),
          for (final ppO2 in {working, deco})
            Text(
              l10n.gasBlender_mod(
                formatFixedForDisplay(ppO2, 2),
                units.formatDepthFloor(target.mod(ppO2: ppO2)),
              ),
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: color),
            ),
        ],
      ),
      FillNotices(
        finishedMix: target,
        endPressureBar: fill.targetPressureBar,
        addedGases: result.steps.map((s) => s.fillGas).nonNulls,
        cylinder: fill.start.cylinder,
      ),
    ];
  }
}
