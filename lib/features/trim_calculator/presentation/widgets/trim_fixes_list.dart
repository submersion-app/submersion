import 'package:flutter/material.dart';

import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/trim_calculator/domain/trim_fixes.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// "What would level you" (spec section 14 B): each fix in words with the
/// verdict it leads to. Nothing when there is nothing to fix.
class TrimFixesList extends StatelessWidget {
  const TrimFixesList({
    super.key,
    required this.fixes,
    required this.units,
    this.onApply,
  });

  final List<TrimFix> fixes;
  final UnitFormatter units;

  /// Makes a fix (issue #5249). With it, each fix that carries an edit gets
  /// an Apply button; a fix that is advice (other fins) never does.
  final ValueChanged<TrimFix>? onApply;

  static ValueKey<String> applyKey(int index) =>
      ValueKey('trim-fix-apply-$index');

  @override
  Widget build(BuildContext context) {
    if (fixes.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          l10n.trim_fixes_title,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        for (final (i, fix) in fixes.indexed)
          // A row, not a ListTile: Apply is a text button, which a tile's
          // trailing slot would let crowd the fix's words (issue #2717).
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Spacing.s8),
            child: Row(
              children: [
                Icon(_icon(fix.kind)),
                const SizedBox(width: Spacing.s16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        trimFixText(fix, units, l10n),
                        style: theme.textTheme.bodyMedium,
                      ),
                      Text(
                        l10n.trim_fix_then(trimVerdictLine(fix.result, l10n)),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onApply != null && fix.edit != null) ...[
                  const SizedBox(width: Spacing.s8),
                  FilledButton.tonal(
                    key: applyKey(i),
                    onPressed: () => onApply!(fix),
                    child: Text(l10n.trim_fix_apply),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  static IconData _icon(TrimFixKind kind) => switch (kind) {
    TrimFixKind.lessLead => Icons.remove_circle_outline,
    TrimFixKind.tankHeight => Icons.swap_vert,
    TrimFixKind.lighterFins || TrimFixKind.heavierFins => Icons.scuba_diving,
    TrimFixKind.moveLead || TrimFixKind.moveAcross => Icons.open_with,
  };
}

/// [fix] in words, in the diver's units.
String trimFixText(TrimFix fix, UnitFormatter units, AppLocalizations l10n) {
  String lead() => formatTrimLead(units, fix.kg ?? 0);
  return switch (fix.kind) {
    TrimFixKind.lessLead => l10n.trim_fix_lessLead(lead()),
    TrimFixKind.tankHeight =>
      (fix.metres ?? 0) < 0
          ? l10n.trim_fix_tankUp(formatTrimDistance(units, fix.metres!))
          : l10n.trim_fix_tankDown(formatTrimDistance(units, fix.metres ?? 0)),
    TrimFixKind.lighterFins => l10n.trim_fix_lighterFins,
    TrimFixKind.heavierFins => l10n.trim_fix_heavierFins(lead()),
    TrimFixKind.moveLead => l10n.trim_fix_moveLead(
      lead(),
      fix.from?.label(l10n) ?? '',
      fix.to?.label(l10n) ?? '',
    ),
    TrimFixKind.moveAcross =>
      fix.fromSide == TrimLateral.left
          ? l10n.trim_fix_moveLeftToRight(lead())
          : l10n.trim_fix_moveRightToLeft(lead()),
  };
}
