import 'package:flutter/material.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/gas_calculators/domain/rmv_calculation.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/rmv_calculator_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The RMV and SAC with the steps behind them, or what is still missing.
class RmvResultCard extends ConsumerWidget {
  const RmvResultCard({super.key, required this.actions});

  /// What the diver can do with the RMV, in L/min.
  final List<Widget> Function(double litersPerMin) actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    // The figures are still those of the dive before, so there is nothing to
    // show or to hand on yet.
    if (ref.watch(rmvCalculatorProvider.select((s) => s.loading))) {
      return _Message(
        icon: Icons.hourglass_empty,
        text: l10n.common_label_loading,
      );
    }
    return switch (ref.watch(rmvOutcomeProvider)) {
      RmvBlocked(:final reason) => _Message(
        icon: Icons.info_outline,
        text: switch (reason) {
          RmvBlock.rebreather => l10n.gasCalculators_rmv_rebreather,
          RmvBlock.unmeasuredCylinder => l10n.gasCalculators_rmv_hydrotank,
          RmvBlock.surfaceSupply => l10n.gasCalculators_rmv_surfaceSupply,
        },
      ),
      RmvIncomplete() => _Message(
        icon: Icons.edit_outlined,
        text: _missingText(
          l10n,
          ref.watch(rmvCalculatorProvider.select((s) => s.inputs)),
          ref.watch(unitFormatterProvider).settings.volumeUnit,
        ),
      ),
      RmvPressureNotFalling() => _Message(
        icon: Icons.warning_amber,
        text: l10n.gasCalculators_rmv_pressureNotFalling,
      ),
      final RmvResult result => _Result(
        result: result,
        actions: actions(result.rmvLitersPerMin),
      ),
    };
  }
}

/// Names the figures still missing, or asks for them all while none is given.
String _missingText(AppLocalizations l10n, RmvInputs inputs, VolumeUnit unit) {
  final cylinders = inputs.cylinders;
  final names = <String>[
    for (final (i, c) in cylinders.indexed)
      if (c.isIncomplete)
        for (final name in [
          if (c.volumeLiters == null &&
              (c.ratedCuft == null || unit == VolumeUnit.liters))
            l10n.gasCalculators_tankSize,
          if (unit == VolumeUnit.cubicFeet &&
              c.volumeLiters == null &&
              c.workingPressureBar == null)
            l10n.unitConverter_cylinder_workingPressure,
          if (c.startBar == null) l10n.diveLog_tank_label_startPressure,
          if (c.endBar == null) l10n.diveLog_tank_label_endPressure,
        ])
          cylinders.length > 1
              ? '${l10n.diveLog_tank_title(i + 1)}: $name'
              : name,
    if (inputs.minutes == null) l10n.gasCalculators_consumption_diveTime,
    if (inputs.avgDepthMeters == null) l10n.gasCalculators_consumption_avgDepth,
  ];
  // Nothing is named when a dive's cylinders all lack figures of their own.
  if (names.isEmpty || inputs == RmvInputs()) {
    return l10n.gasCalculators_rmv_incomplete;
  }
  return l10n.gasCalculators_rmv_missing(names.join(', '));
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(Spacing.s16),
      child: Row(
        spacing: Spacing.s12,
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.onSurfaceVariant),
          Expanded(child: Text(text)),
        ],
      ),
    ),
  );
}

class _Result extends ConsumerWidget {
  const _Result({required this.result, required this.actions});

  final RmvResult result;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final units = ref.watch(unitFormatterProvider);
    final depth = ref.watch(
      rmvCalculatorProvider.select((s) => s.inputs.avgDepthMeters),
    );
    final sac = result.sacBarPerMin;
    // Minutes breathed at the surface count at their own pressure, so they
    // are steps of their own.
    final surfaced = result.surfaceMinutes > 0;
    _Step time(String label, double minutes) => _Step(
      label: label,
      value:
          '${formatFixedForDisplay(minutes, 1)} '
          '${l10n.units_profileMetric_min}',
    );
    // Always in bar: the gas used is measured at 1 bar, so only then do the
    // steps lead to the RMV above.
    _Step pressure(double meters, double bar) => _Step(
      label: l10n.gasCalculators_consumption_ambientPressure(
        formatFixedForDisplay(units.convertDepth(meters), 1),
        units.depthSymbol,
      ),
      value: '${formatFixedForDisplay(bar, 2)} ${PressureUnit.bar.symbol}',
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Spacing.s16,
      children: [
        Card(
          margin: EdgeInsets.zero,
          color: scheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(Spacing.s24),
            child: Column(
              spacing: Spacing.s16,
              children: [
                MergeSemantics(
                  child: Column(
                    children: [
                      Text(
                        l10n.gasCalculators_sacRate,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                      Text(
                        units.formatRmv(result.rmvLitersPerMin),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
                if (sac != null)
                  Text(
                    l10n.gasCalculators_rmv_sac(_formatSac(units, sac)),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ...actions,
              ],
            ),
          ),
        ),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(Spacing.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Spacing.s8,
              children: [
                Text(
                  l10n.gasCalculators_consumption_breakdown,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                _Step(
                  label: l10n.gasCalculators_rmv_gasUsed,
                  value: units.formatVolume(
                    result.litersUsed,
                    decimals: units.convertVolume(result.litersUsed) < 100
                        ? 1
                        : 0,
                  ),
                ),
                time(l10n.gasCalculators_consumption_diveTime, result.minutes),
                pressure(depth ?? 0, result.ambientBar),
                if (surfaced) ...[
                  time(
                    l10n.diveLog_tank_label_surfaceBreathing,
                    result.surfaceMinutes,
                  ),
                  pressure(0, result.surfaceBar),
                ],
                const Divider(),
                Text(
                  surfaced
                      ? l10n.gasCalculators_rmv_formulaSurface
                      : l10n.gasCalculators_rmv_formula,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// One place finer than the app's usual SAC, as the unit converter shows
  /// it: 1.33 and 1.27 bar/min are two different dives.
  static String _formatSac(UnitFormatter units, double barPerMin) =>
      '${formatFixedForDisplay(units.convertSac(barPerMin), units.sacDecimals + 1)} '
      '${units.sacSymbol}';
}

class _Step extends StatelessWidget {
  const _Step({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Row(
      spacing: Spacing.s12,
      children: [
        Expanded(child: Text(label)),
        Text(
          value,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );
}
