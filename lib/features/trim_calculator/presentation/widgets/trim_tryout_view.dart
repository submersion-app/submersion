import 'package:flutter/material.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_fixes_list.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_gear_card.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_lead_card.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_section_card.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_stage.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_sliders.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/l10n/l10n_extension.dart';

export 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_sliders.dart'
    show TrimMoment;

/// The trim calculator's working area as cards (issue #5028): Your lead,
/// Your diver (the stage), Trim (the verdict, the moments and what would
/// level you) and Gear on this rig. The workbench (issue #5249) replaces
/// it; until it does, this hosts the stage. Nothing in it is saved.
class TrimTryoutView extends StatelessWidget {
  const TrimTryoutView({
    super.key,
    required this.controller,
    required this.moments,
    required this.units,
    this.caption,
    this.suggestedLeadKg,
  });

  final TrimTryoutController controller;

  /// From your gear: the lead the diver's history suggests for the rig,
  /// shown beside Your lead's total.
  final double? suggestedLeadKg;

  /// What the verdict is for, shown under the diver card's title.
  final String? caption;
  final List<TrimMoment> moments;
  final UnitFormatter units;

  static const armsKey = TrimTryoutSliders.armsKey;
  static const kneesKey = TrimTryoutSliders.kneesKey;
  static const timeKey = TrimTryoutSliders.timeKey;
  static const tankKey = TrimTryoutSliders.tankKey;

  /// From this width the behind view sits beside the side view.
  static const double sideBySideWidth = 600;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final l10n = context.l10n;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Inside a card's own padding.
            final inner = constraints.maxWidth - 2 * Spacing.s16;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                TrimLeadCard(
                  controller: controller,
                  units: units,
                  suggestedKg: suggestedLeadKg,
                ),
                const SizedBox(height: Spacing.s12),
                TrimSectionCard(
                  icon: Icons.accessibility_new,
                  title: l10n.trim_section_diver,
                  help: [?caption],
                  child: TrimStage(
                    controller: controller,
                    moments: moments,
                    units: units,
                    stacked: inner < sideBySideWidth,
                  ),
                ),
                const SizedBox(height: Spacing.s12),
                _trimCard(context),
                const SizedBox(height: Spacing.s12),
                TrimGearCard(controller: controller, units: units),
                const SizedBox(height: Spacing.s16),
              ],
            );
          },
        ),
      );
    },
  );

  Widget _trimCard(BuildContext context) {
    final result = controller.result;
    final found = controller.fixes(trimLeadStepKg(units));
    return TrimSectionCard(
      icon: Icons.balance,
      title: context.l10n.trim_section_trim,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            trimVerdictLine(result, context.l10n),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: Spacing.s4),
          Text(
            context.l10n.trim_tryout_moments(
              _formatMoment(result.pitchKgM),
              _formatMoment(result.rollKgM),
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (found.isNotEmpty) ...[
            const SizedBox(height: Spacing.s12),
            TrimFixesList(fixes: found, units: units, framed: false),
          ],
        ],
      ),
    );
  }

  String _formatMoment(double kgM) =>
      units.settings.weightUnit == WeightUnit.pounds
      ? '${formatFixedForDisplay(kgM * _lbFtPerKgM, 2)} lb·ft'
      : '${formatFixedForDisplay(kgM, 2)} kg·m';

  /// 1 kg m in pound-feet.
  static const _lbFtPerKgM = 2.20462262 * 3.2808399;
}
