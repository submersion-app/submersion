import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/router/track_locations.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/buddies/presentation/widgets/swap/swap_with_buddy_button.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_prefill.dart';

import 'package:submersion/features/dive_log/presentation/widgets/add_dive_bottom_sheet.dart';
import 'package:submersion/features/planner/presentation/start_new_plan.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The original Home card of quick action buttons for common tasks, back as
/// an optional Home panel (issue #5003): off in every preset, switched on
/// and placed from Settings > Home like any other panel.
class QuickActionsCard extends StatelessWidget {
  const QuickActionsCard({super.key});

  /// Between the title and the first button: a touch more than the 8 between
  /// buttons, so the title reads as a heading over them, not as one more row.
  static const double _titleGap = 10;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      // Fills its grid slot like every other panel, so it lines up with the
      // panels beside it (issue #5405).
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s12),
        child: Column(
          // Only as tall as its buttons, so the row closes up under them
          // where the buttons are shorter than the row allows for (#5818).
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.l10n.dashboard_quickActions_sectionTitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: _titleGap),
            // Self-sizing (no Expanded): Home's extraTall row is the most
            // the card grows to, sized to hold the seven buttons on touch
            // platforms; on desktop, where buttons are shorter, the row
            // closes up under the last one.
            if (offersLogbookChanges) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => showAddDiveBottomSheet(
                    context: context,
                    // PUSH (not go), matching recent_dives_card for the same
                    // callback: `go` would strand the user on the dive list, and
                    // sub-pages must stay poppable so system back returns to the
                    // dashboard (#647).
                    onLogManually: () => context.push('/dives/new'),
                    onPlanDive: () => context.push(
                      '/dives/new',
                      extra: const DivePrefill(isPlanned: true),
                    ),
                  ),
                  icon: const Icon(Icons.add),
                  label: Text(context.l10n.dashboard_quickActions_logDive),
                ),
              ),
              const SizedBox(height: Spacing.s8),
            ],
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                // A fresh start, like the hub's Dive Planner row (#5872).
                onPressed: () => openNewDivePlan(context),
                icon: const Icon(Icons.edit_calendar),
                label: Text(context.l10n.planning_card_divePlanner_title),
              ),
            ),
            // Swapping cards with a new buddy happens on the boat after a
            // dive, so it sits high in the list (#4591). Its gap lives inside
            // it and goes with it where the swap is unavailable (a browser).
            const SwapWithBuddyActionButton(
              padding: EdgeInsets.only(top: Spacing.s8),
              expand: true,
            ),
            const SizedBox(height: Spacing.s8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => context.go('/insights'),
                icon: const Icon(Icons.insights),
                label: Text(context.l10n.dashboard_quickActions_insights),
              ),
            ),
            const SizedBox(height: Spacing.s8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => context.go(kTracksLocation),
                icon: const Icon(Icons.gps_fixed),
                label: Text(context.l10n.nav_tracks),
              ),
            ),
            const SizedBox(height: Spacing.s8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () =>
                    context.push('/settings/diver-profile/emergency-card'),
                icon: const Icon(Icons.emergency_outlined),
                label: Text(context.l10n.dashboard_quickAction_emergency),
              ),
            ),
            const SizedBox(height: Spacing.s8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () =>
                    context.push('/settings/diver-profile/passport'),
                icon: const Icon(Icons.badge_outlined),
                label: Text(context.l10n.diverPassport_title),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
