import 'package:flutter/material.dart';

import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_fixes_list.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The bar's Level me (issue #5249): how many fixes would level the diver,
/// opening the list of them, each with Apply. Level with nothing to fix, it
/// says so and is not a button; not level with nothing that helps, it says
/// that.
class TrimLevelMe extends StatelessWidget {
  const TrimLevelMe({super.key, required this.controller, required this.units});

  final TrimTryoutController controller;
  final UnitFormatter units;

  static const buttonKey = ValueKey('trim-level-me');
  static ValueKey<String> applyKey(int index) => TrimFixesList.applyKey(index);

  /// Under this width the fixes open as a bottom sheet.
  static const double sheetBelow = 600;

  /// The list's widest beside the button.
  static const double _panelWidth = 420;

  void _open(BuildContext context) {
    final panel = TrimFixesPanel(controller: controller, units: units);
    if (MediaQuery.sizeOf(context).width < sheetBelow) {
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (context) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s16,
            0,
            Spacing.s16,
            Spacing.s16,
          ),
          child: panel,
        ),
      );
      return;
    }
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        // Under the bar, at the end where the button is.
        alignment: AlignmentDirectional.topEnd,
        insetPadding: const EdgeInsets.fromLTRB(
          Spacing.s24,
          Spacing.s48 + Spacing.s48,
          Spacing.s24,
          Spacing.s24,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _panelWidth),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Spacing.s16),
            child: panel,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final l10n = context.l10n;
      final theme = Theme.of(context);
      final count = controller.fixes(trimLeadStepKg(units)).length;
      if (count > 0) {
        return FilledButton(
          key: buttonKey,
          onPressed: () => _open(context),
          child: Text(l10n.trim_level_button(count)),
        );
      }
      if (trimIsLevel(controller.result)) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle_outline, color: theme.colorScheme.primary),
            const SizedBox(width: Spacing.s4),
            Text(l10n.trim_verdict_level, style: theme.textTheme.labelLarge),
          ],
        );
      }
      return Text(
        l10n.trim_level_noFix,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    },
  );
}

/// What would level the diver now (issue #5249): the verdict and the
/// moments, then each fix with the verdict it leads to and Apply. It
/// follows the controller, so a fix applied, or a weight changed by hand
/// while it is open, is answered with the fixes for the rig as it then is.
class TrimFixesPanel extends StatelessWidget {
  const TrimFixesPanel({
    super.key,
    required this.controller,
    required this.units,
  });

  final TrimTryoutController controller;
  final UnitFormatter units;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final l10n = context.l10n;
      final theme = Theme.of(context);
      final muted = theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      );
      final result = controller.result;
      final fixes = controller.fixes(trimLeadStepKg(units));
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  trimVerdictLine(result, l10n),
                  style: theme.textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: l10n.common_action_close,
                visualDensity: VisualDensity.compact,
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Text(
            l10n.trim_tryout_moments(
              formatTrimMoment(units, result.pitchKgM),
              formatTrimMoment(units, result.rollKgM),
            ),
            style: muted,
          ),
          const SizedBox(height: Spacing.s12),
          if (fixes.isEmpty)
            Text(
              trimIsLevel(result)
                  ? l10n.trim_verdict_level
                  : l10n.trim_level_noFix,
              style: theme.textTheme.bodyLarge,
            )
          else
            TrimFixesList(
              fixes: fixes,
              units: units,
              framed: false,
              onApply: controller.applyFix,
            ),
        ],
      );
    },
  );
}

/// Whether [result] is level both ways.
bool trimIsLevel(TrimResult result) =>
    result.pitch == TrimVerdict.level && result.roll == RollVerdict.level;
