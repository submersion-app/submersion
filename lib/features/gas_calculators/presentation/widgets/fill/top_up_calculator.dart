import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/gas_calculators/domain/blending/top_up.dart';
import 'package:submersion/features/gas_calculators/domain/gas_blender.dart';
import 'package:submersion/features/gas_calculators/presentation/info/calculator_info.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/fill_calculators_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/gas_blender_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_error_card.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_field_parsing.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_formatting.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_mix_row.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_number_field.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_section_title.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/fill_calculator_frame.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/fill_cylinder_card.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/fill_mod_lines.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/fill_notices.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/fill_result_card.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/info_sheet/info_units.dart';

/// Which mix a cylinder holds after topping it up with one gas.
class TopUpCalculator extends StatelessWidget {
  const TopUpCalculator({super.key});

  @override
  Widget build(BuildContext context) =>
      FillCalculatorFrame(builder: (key) => _TopUpForm(key: key));
}

class _TopUpForm extends ConsumerStatefulWidget {
  const _TopUpForm({super.key});

  @override
  ConsumerState<_TopUpForm> createState() => _TopUpFormState();
}

class _TopUpFormState extends ConsumerState<_TopUpForm> {
  late final TextEditingController _endPressure;
  late final TextEditingController _gasO2;
  late final TextEditingController _gasHe;

  @override
  void initState() {
    super.initState();
    final units = ref.read(unitFormatterProvider);
    final fill = ref.read(topUpFillProvider);
    _endPressure = TextEditingController(
      text: formatRoundedForInput(
        units.convertPressure(fill.endPressureBar),
        pressureDecimalsFor(units.settings.pressureUnit),
      ),
    );
    _gasO2 = TextEditingController(
      text: formatDecimalForInput(fill.fillGas.o2),
    );
    _gasHe = TextEditingController(
      text: formatDecimalForInput(fill.fillGas.he),
    );
  }

  @override
  void dispose() {
    _endPressure.dispose();
    _gasO2.dispose();
    _gasHe.dispose();
    super.dispose();
  }

  void _update(TopUpFill Function(TopUpFill fill) change) =>
      ref.read(topUpFillProvider.notifier).update(change);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final fill = ref.watch(topUpFillProvider);
    final (:result, :error) = ref.watch(topUpResultProvider);
    final fillTemp = ref.watch(blenderFillTempProvider);
    final warm = fillTemp != ref.watch(blenderSettledTempProvider);

    return FillCalculatorLayout(
      children: [
        FillCylinderCard(
          title: l10n.gasCalculators_blender_startCylinder,
          value: fill.start,
          onChanged: (start) => _update((f) => f.copyWith(start: start)),
          infoTitle: l10n.gasBlender_topUp_title,
          info: (context) =>
              calculatorInfo(context.l10n, infoUnits(context), 'top-up'),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(Spacing.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BlenderSectionTitle(l10n.gasBlender_topUpGas),
                BlenderMixRow(
                  pressureSymbol: units.pressureSymbol,
                  o2Controller: _gasO2,
                  heController: _gasHe,
                  errorText: isValidGasMix(fill.fillGas)
                      ? null
                      : l10n.gasCalculators_blender_error_invalidMix,
                  onMix: () => _update(
                    (f) => f.copyWith(
                      fillGas: GasMix(
                        o2: mixPercentOrKeep(_gasO2.text, f.fillGas.o2),
                        he: mixPercentOrKeep(_gasHe.text, f.fillGas.he),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: Spacing.s12),
                BlenderNumberField(
                  controller: _endPressure,
                  label:
                      '${l10n.gasCalculators_blender_lineEndPressure} '
                      '(${units.pressureSymbol})',
                  maxIntDigits: fillPressureDigits(units.settings.pressureUnit),
                  onChanged: (text) {
                    final shown = pressureOrKeep(text);
                    if (shown == null) return; // the field shows why
                    _update(
                      (f) => f.copyWith(
                        endPressureBar: units.pressureToBar(shown),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        if (result == null)
          BlenderErrorCard(
            text: isPureNitrogen(fill.fillGas)
                ? l10n.gasBlender_error_topUpGasNitrogen
                : blendErrorText(l10n, units, error!),
          )
        else ...[
          FillResultCard(
            title: l10n.gasBlender_result,
            rows: [
              (
                l10n.gasBlender_finishedMix,
                formatFinishedMix(context, result.mix),
              ),
              if (warm)
                (
                  l10n.gasBlender_fillTo(
                    units.formatTemperature(fillTemp, decimals: 0),
                  ),
                  units.formatPressure(
                    result.fillToBar,
                    decimals: pressureDecimalsFor(units.settings.pressureUnit),
                  ),
                ),
            ],
            children: [FillModLines(mix: result.mix)],
          ),
          FillNotices(
            finishedMix: result.mix,
            highestPressureBar: math.max(fill.endPressureBar, result.fillToBar),
            addedGases: [fill.fillGas],
            ratedBar: fill.start.cylinder?.workingPressureBar,
            cylinderName: fill.start.cylinder?.name,
          ),
        ],
      ],
    );
  }
}
