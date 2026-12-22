import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_level_me.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_tryout_controller.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The workbench's bar (issue #5249), pinned above everything that
/// scrolls: the start switch, the dive when there is one, the verdict in
/// words, Level me, and Reset. It wraps to two rows when the window is
/// narrow.
class TrimWorkbenchBar extends StatelessWidget {
  const TrimWorkbenchBar({
    super.key,
    required this.startSwitch,
    required this.units,
    required this.resetKey,
    this.header,
    this.controller,
  });

  final Widget startSwitch;

  /// Under this width (a phone) the actions show as icons.
  static const double _phoneBelow = 600;
  final UnitFormatter units;
  final Key resetKey;

  /// From a dive: which dive, and Change dive.
  final Widget? header;

  /// Null until there is a scene: the bar then shows no verdict or Reset.
  final TrimTryoutController? controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final c = controller;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Spacing.s16,
          vertical: Spacing.s8,
        ),
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: Spacing.s16,
            runSpacing: Spacing.s8,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: Spacing.s16,
                runSpacing: Spacing.s8,
                children: [startSwitch, ?header],
              ),
              if (c != null)
                ListenableBuilder(
                  listenable: c,
                  builder: (context, _) => _reading(context, c),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _reading(BuildContext context, TrimTryoutController c) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final phone = MediaQuery.sizeOf(context).width < _phoneBelow;
    final verdict = Wrap(
      alignment: phone ? WrapAlignment.start : WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: Spacing.s12,
      runSpacing: Spacing.s4,
      children: [
        Text(
          trimVerdictLine(c.result, l10n),
          style: theme.textTheme.titleSmall,
        ),
        TrimLevelMe(controller: c, units: units),
        if (c.isChanged && !phone)
          Text(
            l10n.trim_bar_changed,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
    if (phone) {
      // One row: the verdict and Level me, with Reset as an icon at its
      // end, so the pinned bar leaves the screen to the divers.
      return Row(
        children: [
          Expanded(child: verdict),
          const SizedBox(width: Spacing.s8),
          IconButton.outlined(
            key: resetKey,
            tooltip: l10n.trim_tryout_reset,
            onPressed: c.isChanged ? c.reset : null,
            icon: const Icon(Icons.restart_alt),
          ),
        ],
      );
    }
    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: Spacing.s12,
      runSpacing: Spacing.s8,
      children: [
        verdict,
        OutlinedButton.icon(
          key: resetKey,
          onPressed: c.isChanged ? c.reset : null,
          icon: const Icon(Icons.restart_alt),
          label: Text(l10n.trim_tryout_reset),
        ),
      ],
    );
  }
}
