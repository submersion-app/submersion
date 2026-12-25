import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A setting a view-only browser shows and cannot change (issue #4165):
/// dimmed, and out of reach of a pointer and of the keyboard.
///
/// It goes around a row, never around a page: what scrolls must stay in
/// reach.
class ViewOnlyLock extends StatelessWidget {
  const ViewOnlyLock({super.key, required this.child});

  static const _opacity = 0.6;

  final Widget child;

  @override
  Widget build(BuildContext context) => offersLogbookChanges
      ? child
      : ExcludeFocus(
          child: IgnorePointer(
            child: Opacity(opacity: _opacity, child: child),
          ),
        );
}

/// [rows] of a settings page that follows the library, each locked in view
/// only. A [ViewOnlySettingsNote] above them says why.
List<Widget> viewOnlyLocked(List<Widget> rows) => offersLogbookChanges
    ? rows
    : [for (final row in rows) ViewOnlyLock(key: row.key, child: row)];

/// Says which settings are this browser's own in view only; nothing
/// elsewhere.
class ViewOnlySettingsNote extends StatelessWidget {
  const ViewOnlySettingsNote({super.key});

  @override
  Widget build(BuildContext context) {
    if (offersLogbookChanges) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(Spacing.s16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.lock_outline,
            size: Spacing.s20,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: Spacing.s12),
          Expanded(
            child: Text(
              context.l10n.viewOnly_settings_note,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
