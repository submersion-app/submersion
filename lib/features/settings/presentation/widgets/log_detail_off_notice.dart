import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/settings/presentation/providers/debug_mode_provider.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Shown on the debug log viewer while debug mode is off: the file then keeps
/// only warnings, errors and the backup and media breadcrumbs, so a diver
/// who lowers the severity filter to find info lines learns why there are
/// none, and can turn on debug mode from here instead of the hidden five-tap
/// gesture (#5462). Turning it on keeps everything logged from then on; lines
/// dropped before that are not recovered.
class LogDetailOffNotice extends ConsumerWidget {
  const LogDetailOffNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(debugModeNotifierProvider)) return const SizedBox.shrink();

    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        Spacing.s12,
        Spacing.s8,
        Spacing.s12,
        0,
      ),
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(
          Spacing.s12,
          Spacing.s8,
          Spacing.s4,
          Spacing.s8,
        ),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(Radii.r12),
        ),
        child: Row(
          children: [
            Icon(
              Icons.info_outline,
              size: 20,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: Spacing.s8),
            Expanded(
              child: Text(
                l10n.settings_debugLog_detailOffNotice,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: Spacing.s4),
            TextButton(
              onPressed: () =>
                  ref.read(debugModeNotifierProvider.notifier).enable(),
              child: Text(l10n.settings_debugLog_detailOffAction),
            ),
          ],
        ),
      ),
    );
  }
}
