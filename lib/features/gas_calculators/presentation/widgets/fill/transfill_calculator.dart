import 'package:flutter/material.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/gas_calculators/domain/blending/transfill.dart';
import 'package:submersion/features/gas_calculators/presentation/info/calculator_info.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/fill_calculators_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_error_card.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_field_parsing.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_formatting.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_number_field.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/fill_calculator_frame.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/fill_cylinder_card.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/fill_mod_lines.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/fill_notices.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/fill/fill_result_card.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/info_sheet/info_units.dart';

/// Pressures and mix after letting a storage cylinder flow into another.
class TransfillCalculator extends StatelessWidget {
  const TransfillCalculator({super.key});

  @override
  Widget build(BuildContext context) =>
      FillCalculatorFrame(builder: (key) => _TransfillForm(key: key));
}

class _TransfillForm extends ConsumerStatefulWidget {
  const _TransfillForm({super.key});

  @override
  ConsumerState<_TransfillForm> createState() => _TransfillFormState();
}

class _TransfillFormState extends ConsumerState<_TransfillForm> {
  late final TextEditingController _increase;

  @override
  void initState() {
    super.initState();
    final units = ref.read(unitFormatterProvider);
    _increase = TextEditingController(
      text: formatRoundedForInput(
        units.convertPressure(ref.read(transfillProvider).increaseBar),
        pressureDecimalsFor(units.settings.pressureUnit),
      ),
    );
  }

  @override
  void dispose() {
    _increase.dispose();
    super.dispose();
  }

  void _update(Transfill Function(Transfill fill) change) =>
      ref.read(transfillProvider.notifier).update(change);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final fill = ref.watch(transfillProvider);
    final (:result, :error) = ref.watch(transfillResultProvider);

    return FillCalculatorLayout(
      children: [
        FillCylinderCard(
          title: l10n.gasBlender_storage,
          value: fill.storage,
          showVolume: true,
          onChanged: (storage) => _update((f) => f.copyWith(storage: storage)),
          infoTitle: l10n.gasBlender_transfill_title,
          info: (context) =>
              calculatorInfo(context.l10n, infoUnits(context), 'transfill'),
        ),
        FillCylinderCard(
          title: l10n.gasBlender_receiver,
          value: fill.receiver,
          showVolume: true,
          onChanged: (receiver) =>
              _update((f) => f.copyWith(receiver: receiver)),
          footer: _mode(context, l10n, units, fill),
        ),
        if (result == null)
          BlenderErrorCard(text: _errorText(l10n, error!))
        else ...[
          _resultCard(context, units, result),
          FillNotices(
            finishedMix: result.receiverMix,
            highestPressureBar: result.receiverEndBar,
            addedGases: [fill.storage.mix],
            ratedBar: _receiverRating(units, fill.receiver),
            cylinderName: fill.receiver.cylinder?.name,
          ),
        ],
      ],
    );
  }

  /// The receiver's rating as the diver sees it. In cubic feet that is the
  /// field on its card. In liters only a chosen cylinder shows one, so what a
  /// removed cylinder left behind does not count.
  double? _receiverRating(UnitFormatter units, FillCylinderInput receiver) {
    if (units.settings.volumeUnit != VolumeUnit.liters) {
      return receiver.sizingPressureBar;
    }
    return receiver.cylinder == null ? null : receiver.workingPressureBar;
  }

  Widget _mode(
    BuildContext context,
    AppLocalizations l10n,
    UnitFormatter units,
    Transfill fill,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: [
          ButtonSegment(value: true, label: Text(l10n.gasBlender_equalize)),
          ButtonSegment(value: false, label: Text(l10n.gasBlender_increase)),
        ],
        selected: {fill.equalize},
        onSelectionChanged: (selection) =>
            _update((f) => f.copyWith(equalize: selection.single)),
      ),
      if (!fill.equalize) ...[
        const SizedBox(height: Spacing.s12),
        BlenderNumberField(
          controller: _increase,
          label: '${l10n.gasBlender_increase} (${units.pressureSymbol})',
          maxIntDigits: fillPressureDigits(units.settings.pressureUnit),
          onChanged: (text) {
            final shown = pressureOrKeep(text);
            if (shown == null) return; // the field shows why
            _update((f) => f.copyWith(increaseBar: units.pressureToBar(shown)));
          },
        ),
      ],
    ],
  );

  Widget _resultCard(
    BuildContext context,
    UnitFormatter units,
    TransfillResult result,
  ) {
    final l10n = context.l10n;
    final color = Theme.of(context).colorScheme.onPrimaryContainer;
    String pressure(double bar) => units.formatPressure(
      bar,
      decimals: pressureDecimalsFor(units.settings.pressureUnit),
    );

    return FillResultCard(
      title: l10n.gasBlender_result,
      rows: [
        (l10n.gasBlender_receiver, pressure(result.receiverEndBar)),
        (
          l10n.gasBlender_finishedMix,
          formatFinishedMix(context, result.receiverMix),
        ),
        (l10n.gasBlender_storage, pressure(result.storageEndBar)),
      ],
      children: [
        if (!result.increaseReached)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.s8),
            child: Text(
              l10n.gasBlender_increaseNotReached,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: color),
            ),
          ),
        FillModLines(mix: result.receiverMix),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton.icon(
            key: const Key('transfill-carry-over'),
            style: TextButton.styleFrom(foregroundColor: color),
            icon: const Icon(Icons.redo, size: 18),
            label: Text(l10n.gasBlender_carryOver),
            onPressed: () {
              _update(
                (f) => f.copyWith(
                  storage: f.storage.copyWith(
                    pressureBar: result.storageEndBar,
                  ),
                ),
              );
              ref.read(fillCalculatorsEpochProvider.notifier).state++;
            },
          ),
        ),
      ],
    );
  }

  String _errorText(
    AppLocalizations l10n,
    TransfillError error,
  ) => switch (error) {
    TransfillError.invalidMix => l10n.gasCalculators_blender_error_invalidMix,
    TransfillError.implausibleMix =>
      l10n.gasCalculators_blender_error_implausibleStartMix,
    TransfillError.volumeRequired =>
      l10n.gasCalculators_blender_lineNeedsCylinder,
    TransfillError.increaseRequired => l10n.gasBlender_error_increaseRequired,
    TransfillError.storageNotHigher => l10n.gasBlender_error_storageNotHigher,
    TransfillError.sameCylinder => l10n.gasBlender_error_sameCylinder,
  };
}
