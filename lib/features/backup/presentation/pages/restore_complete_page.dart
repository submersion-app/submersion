import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/backup/presentation/providers/backup_operation_state.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/main.dart' show restartApp;

class RestoreCompletePage extends ConsumerWidget {
  /// The backup that went in, named under the title (issue #5347). Null
  /// shows no file chip.
  final RestoredBackup? restoredFrom;

  const RestoreCompletePage({super.key, this.restoredFrom});

  @visibleForTesting
  static const fileChipKey = ValueKey('restoreComplete.fileChip');

  @visibleForTesting
  static const madeAtKey = ValueKey('restoreComplete.madeAt');

  /// Navigate to this page using the root Navigator (not GoRouter).
  /// This ensures the page survives the ProviderScope rebuild.
  static void show(BuildContext context, {RestoredBackup? restoredFrom}) {
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => RestoreCompletePage(restoredFrom: restoredFrom),
      ),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final restored = restoredFrom;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Spacing.s32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    size: 80,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(height: Spacing.s24),
                  Text(
                    context.l10n.backup_restoreComplete_title,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  if (restored != null) ...[
                    const SizedBox(height: Spacing.s16),
                    _RestoredFileChip(restored: restored),
                  ],
                  const SizedBox(height: Spacing.s12),
                  Text(
                    context.l10n.backup_restoreComplete_description,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: Spacing.s48),
                  FilledButton.icon(
                    onPressed: () => restartApp(),
                    icon: const Icon(Icons.refresh),
                    label: Text(context.l10n.backup_restoreComplete_continue),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The restored file's name, and when the backup was made when known, in a
/// tinted chip like the details card of the restore confirmation dialog.
class _RestoredFileChip extends ConsumerWidget {
  final RestoredBackup restored;

  const _RestoredFileChip({required this.restored});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final madeAt = restored.madeAt;

    return Container(
      key: RestoreCompletePage.fileChipKey,
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s12,
        vertical: Spacing.s8,
      ),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(Radii.r12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.insert_drive_file_outlined,
            size: 20,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: Spacing.s8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  restored.fileName,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colorScheme.onSurface,
                  ),
                ),
                if (madeAt != null)
                  Text(
                    ref
                        .watch(unitFormatterProvider)
                        .formatDateTime(madeAt, l10n: context.l10n),
                    key: RestoreCompletePage.madeAtKey,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
