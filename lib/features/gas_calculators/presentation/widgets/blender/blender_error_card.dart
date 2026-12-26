import 'package:flutter/material.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/gas_calculators/domain/gas_blender.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Why there is no result to show, in place of the result card.
class BlenderErrorCard extends StatelessWidget {
  const BlenderErrorCard({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      color: colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Row(
          children: [
            Icon(Icons.error_outline, color: colorScheme.onErrorContainer),
            const SizedBox(width: Spacing.s12),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onErrorContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The message for a blend that cannot be produced.
String blendErrorText(
  AppLocalizations l10n,
  UnitFormatter units,
  BlendError error, {
  double? drainToBar,
}) {
  switch (error) {
    case BlendError.targetPressureNotHigher:
      return l10n.gasCalculators_blender_error_targetPressure;
    case BlendError.invalidMix:
      return l10n.gasCalculators_blender_error_invalidMix;
    case BlendError.identicalNitroxGases:
      return l10n.gasCalculators_blender_error_identicalGases;
    case BlendError.linearlyDependentGases:
      return l10n.gasCalculators_blender_error_linearlyDependent;
    case BlendError.cannotRemoveHelium:
      return l10n.gasCalculators_blender_error_cannotRemoveHelium;
    case BlendError.insufficientFillGases:
      return l10n.gasCalculators_blender_error_insufficientGases;
    case BlendError.targetNotReached:
      return l10n.gasCalculators_blender_error_targetNotReached;
    case BlendError.implausibleStartMix:
      return l10n.gasCalculators_blender_error_implausibleStartMix;
    case BlendError.negativeAmountRequired:
      // Naming the pressure to bleed down to is the whole answer here; a
      // bare "not achievable" leaves the blender to guess it.
      if (drainToBar == null) {
        return l10n.gasCalculators_blender_error_negativeAmount;
      }
      if (drainToBar < 1) {
        return l10n.gasCalculators_blender_error_drainEmpty;
      }
      return l10n.gasCalculators_blender_error_drainTo(
        // Rounded up, the blend would still be refused at the pressure shown.
        units.formatPressureFloor(drainToBar),
      );
  }
}
