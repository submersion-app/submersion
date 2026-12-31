import 'package:flutter/material.dart';

import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/log_failure.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/gas_calculators/presentation/info/calculator_info.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/rmv_calculator_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/rmv/rmv_cylinder_fields.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/rmv/rmv_field_pair.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/rmv/rmv_number_field.dart';
import 'package:submersion/features/media/presentation/widgets/dive_picker_sheet.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import 'package:submersion/shared/widgets/info_sheet/info_units.dart';

/// The dive the RMV is worked out from: chosen from the logbook, or entered.
class RmvInputCard extends ConsumerStatefulWidget {
  const RmvInputCard({super.key});

  @override
  ConsumerState<RmvInputCard> createState() => _RmvInputCardState();
}

class _RmvInputCardState extends ConsumerState<RmvInputCard> {
  Future<void> _chooseDive() async {
    // All read before the list opens: a tablet turned meanwhile leaves the
    // split view, and this card with it, while the calculator keeps its
    // figures.
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final units = ref.read(unitFormatterProvider);
    final repository = ref.read(diveRepositoryProvider);
    // The list is this diver's, and so is the notifier it is loaded into.
    final notifier = ref.read(rmvCalculatorProvider.notifier);
    final row = await showDivePickerRowSheet(
      context,
      title: l10n.gasCalculators_rmv_chooseDive,
      // A plan's pressures come from an assumed RMV, not a measured one.
      loggedOnly: true,
    );
    if (row == null) return;
    final date = units.formatDate(row.dateTime);
    final name = divePickerRowLabel(row);
    await notifier.loadDive(
      () => repository.getDiveById(row.id),
      label: name.isEmpty ? date : '$name, $date',
      onFailed: () {
        if (!messenger.mounted) return;
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.common_error_tryAgain)),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final units = ref.watch(unitFormatterProvider);
    final state = ref.watch(rmvCalculatorProvider);
    // Another diver gets another notifier, whose revisions start over.
    final notifier = ref.watch(rmvCalculatorProvider.notifier);
    final inputs = state.inputs;
    final depth = inputs.avgDepthMeters;
    final surfaceMinutes = inputs.surfaceMinutes;
    final noteStyle = textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    // The fields hold their own text, so new figures or new units mean new
    // fields.
    final fieldsKey = (
      notifier,
      state.revision,
      units.settings.volumeUnit,
      units.settings.pressureUnit,
      units.settings.depthUnit,
    );

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Spacing.s16,
          children: [
            InfoTitleRow(
              title: Text(
                l10n.decoCalculator_diveParameters,
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              label: l10n.gasCalculators_tab_rmv,
              info: (context) =>
                  calculatorInfo(context.l10n, infoUnits(context), 'rmv'),
            ),
            _DiveRow(
              label: state.diveLabel,
              onChoose: () =>
                  logFailure(_chooseDive(), RmvInputCard, 'load the dive'),
              onClear: notifier.reset,
            ),
            if (inputs.block == null)
              KeyedSubtree(
                key: ValueKey(fieldsKey),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: Spacing.s16,
                  children: [
                    for (var i = 0; i < inputs.cylinders.length; i++)
                      RmvCylinderFields(index: i),
                    RmvFieldPair(
                      first: RmvNumberField(
                        label: l10n.gasCalculators_consumption_diveTime,
                        unit: l10n.units_profileMetric_min,
                        value: inputs.minutes,
                        decimals: 1,
                        allowZero: false,
                        onChanged: notifier.setMinutes,
                      ),
                      second: RmvNumberField(
                        label: l10n.gasCalculators_consumption_avgDepth,
                        unit: units.depthSymbol,
                        value: depth == null ? null : units.convertDepth(depth),
                        decimals: units.settings.depthUnit == DepthUnit.meters
                            ? 1
                            : 0,
                        onChanged: (v) => notifier.setAvgDepth(
                          v == null ? null : units.depthToMeters(v),
                        ),
                      ),
                    ),
                    if (inputs.surfaceTimeLeftOut)
                      Text(l10n.gasCalculators_rmv_timeNote, style: noteStyle),
                    if (surfaceMinutes > 0)
                      Text(
                        '${l10n.diveLog_tank_label_surfaceBreathing}: '
                        '${formatFixedForDisplay(surfaceMinutes, 1)} '
                        '${l10n.units_profileMetric_min}',
                        style: noteStyle,
                      ),
                    // Ideal gas gives the same RMV whatever the mix.
                    if (inputs.countsAsAir &&
                        ref.watch(gasModelProvider) == GasModel.real)
                      Text(l10n.gasCalculators_rmv_airNote, style: noteStyle),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The chosen dive with a way to let go of it, or the button that picks one.
class _DiveRow extends StatelessWidget {
  const _DiveRow({
    required this.label,
    required this.onChoose,
    required this.onClear,
  });

  final String? label;
  final VoidCallback onChoose;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final dive = label;
    if (dive == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Spacing.s8,
        children: [
          Text(
            l10n.gasCalculators_rmv_diveHint,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          FilledButton.tonalIcon(
            onPressed: onChoose,
            icon: const Icon(Icons.scuba_diving),
            label: Text(l10n.gasCalculators_rmv_chooseDive),
          ),
        ],
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(Radii.r12),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: Spacing.s12),
        child: Row(
          spacing: Spacing.s8,
          children: [
            Icon(
              Icons.scuba_diving,
              color: theme.colorScheme.onSecondaryContainer,
            ),
            Expanded(
              child: Text(
                dive,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              ),
            ),
            IconButton(
              tooltip: l10n.gasCalculators_rmv_chooseDive,
              color: theme.colorScheme.onSecondaryContainer,
              icon: const Icon(Icons.swap_horiz),
              onPressed: onChoose,
            ),
            IconButton(
              tooltip: l10n.gasCalculators_rmv_clearDive,
              color: theme.colorScheme.onSecondaryContainer,
              icon: const Icon(Icons.close),
              onPressed: onClear,
            ),
          ],
        ),
      ),
    );
  }
}
