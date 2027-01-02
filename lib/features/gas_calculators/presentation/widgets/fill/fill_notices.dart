import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/gas_percent.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/equipment/presentation/providers/exposure_thresholds_provider.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/mod_calculator_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/safety_note.dart';

/// What to watch for in a finished fill. Informs, never blocks.
class FillNotices extends ConsumerWidget {
  const FillNotices({
    super.key,
    required this.finishedMix,
    required this.highestPressureBar,
    required this.addedGases,
    this.ratedBar,
    this.cylinderName,
  });

  final GasMix finishedMix;

  /// The highest the gauge reads: the settled pressure, or the one to stop at
  /// where a warm fill reads above it.
  final double highestPressureBar;

  /// The gases that go into the cylinder.
  final Iterable<GasMix> addedGases;

  /// The working pressure of the cylinder being filled, when it is known.
  final double? ratedBar;

  /// What the diver calls that cylinder; null for one they entered by hand,
  /// which only a transfill's receiving cylinder can be.
  final String? cylinderName;

  /// The slack the fill log allows before it warns too.
  static const double _pressureSlackBar = 0.5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final minPpO2 = ref.watch(
      modCalculatorNotifierProvider.select((p) => p.minPpO2),
    );
    final highO2 = ref.watch(exposureThresholdsProvider).highO2Fraction * 100;
    final rated = ratedBar;
    final name = cylinderName;
    var richest = 0.0;
    for (final gas in addedGases) {
      if (gas.o2 > richest) richest = gas.o2;
    }

    final notes = [
      if (rated != null && highestPressureBar > rated + _pressureSlackBar)
        if (name == null)
          l10n.gasBlender_notice_overReceiverPressure(
            units.formatPressure(highestPressureBar),
            units.formatPressure(rated),
          )
        else
          l10n.gasBlender_notice_overPressure(
            units.formatPressure(highestPressureBar),
            name,
            units.formatPressure(rated),
          ),
      // At the surface, 1 bar, the ppO2 is the oxygen fraction.
      if (finishedMix.o2 / 100 < minPpO2 - 1e-6)
        l10n.gasBlender_notice_hypoxic(formatFixedForDisplay(minPpO2, 2)),
      // The threshold elsewhere judges the finished mix. Here it judges what
      // flows through the valve, which for a blend is often pure oxygen.
      if (richest > highO2 || richest >= 99)
        l10n.gasBlender_notice_oxygenClean(formatGasPercent(richest))
      else if (finishedMix.o2 > highO2)
        l10n.gasBlender_notice_oxygenCleanMix(formatGasPercent(finishedMix.o2)),
      l10n.gasCalculators_blender_analyseNote,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, note) in notes.indexed) ...[
          if (index > 0) const SizedBox(height: Spacing.s8),
          SafetyNote(text: note),
        ],
      ],
    );
  }
}
