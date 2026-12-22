import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';

/// The one thing an empty panel invites the diver to do.
class HomePanelEmptyAction {
  final String label;
  final VoidCallback onTap;

  const HomePanelEmptyAction({required this.label, required this.onTap});
}

/// An empty panel's invitation: the panel's icon in its accent, one line
/// saying what will show here, and, where there is something to do about
/// it, a tonal button. Centred, and no taller than it needs.
class HomePanelEmpty extends StatelessWidget {
  final IconData icon;
  final String text;
  final HomePanelEmptyAction? action;

  const HomePanelEmpty({
    required this.icon,
    required this.text,
    this.action,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final action = this.action;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 24,
            color: HomePanel.accentOf(context) ?? scheme.primary,
          ),
          const SizedBox(height: 6),
          Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (action != null) ...[
            const SizedBox(height: 8),
            FilledButton.tonal(
              onPressed: action.onTap,
              child: Text(action.label),
            ),
          ],
        ],
      ),
    );
  }
}

/// Whether the diver is known to have dives logged. False while the counts
/// load, so an empty log never flashes an action the first-dive panel owns.
bool homeLogHasDives(WidgetRef ref) =>
    (ref.watch(diveStatisticsProvider).value?.totalDives ?? 0) > 0;
