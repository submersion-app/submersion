import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/domain/services/bailout_solver.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';
import 'package:submersion/shared/widgets/info_sheet/info_units.dart';

/// What the bailout's required, usable and total figures mean (#5425).
InfoContent bailoutGasInfo(
  AppLocalizations l10n,
  UnitFormatter units, {
  required double reservePressure,
}) => InfoContent(
  title: l10n.plannerCanvas_bailoutInfo_title,
  summary: l10n.plannerCanvas_bailoutInfo_summary,
  terms: [
    InfoEntry(
      term: l10n.plannerCanvas_bailoutInfo_requiredTerm,
      body: l10n.plannerCanvas_bailoutInfo_required,
    ),
    InfoEntry(
      term: l10n.plannerCanvas_bailoutInfo_usableTerm,
      body: l10n.plannerCanvas_bailoutInfo_usable(
        units.formatPressure(reservePressure),
      ),
    ),
    InfoEntry(
      term: l10n.plannerCanvas_bailoutInfo_totalTerm,
      body: l10n.plannerCanvas_bailoutInfo_total,
    ),
  ],
);

/// "Required X · Usable Y (total Z)" for the worst-case bailout, with an info
/// icon that explains the three (#5425). Usable is what the diver may breathe
/// before each cylinder's reserve; the reserve is set on the Gas page, out of
/// sight here, so the total stays beside it.
class BailoutGasFigures extends StatelessWidget {
  const BailoutGasFigures({
    super.key,
    required this.outcome,
    required this.units,
  });

  final BailoutOutcome outcome;
  final UnitFormatter units;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final body = theme.textTheme.bodyMedium;
    final requiredColor = outcome.sufficient
        ? theme.colorScheme.onSurface
        : theme.colorScheme.error;
    return Row(
      children: [
        Expanded(
          child: Wrap(
            spacing: Spacing.s16,
            runSpacing: Spacing.s4,
            children: [
              Text(
                l10n.plannerCanvas_bailout_required(
                  units.formatVolume(outcome.worstCase.litersRequired),
                ),
                style: body?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: requiredColor,
                ),
              ),
              Text(
                l10n.plannerCanvas_bailout_usableOfTotal(
                  units.formatVolume(outcome.usableLiters),
                  units.formatVolume(outcome.availableLiters),
                ),
                style: body,
              ),
            ],
          ),
        ),
        InfoButton(
          title: l10n.plannerCanvas_bailoutInfo_title,
          content: (context) => bailoutGasInfo(
            context.l10n,
            infoUnits(context),
            reservePressure: outcome.reservePressure,
          ),
        ),
      ],
    );
  }
}
