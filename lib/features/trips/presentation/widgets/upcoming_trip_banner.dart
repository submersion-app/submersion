import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/features/checklists/presentation/providers/checklist_providers.dart';
import 'package:submersion/features/equipment/domain/entities/service_clock_status.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/providers/scrubber_margin_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_scrubber_margin_details.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Countdown + checklist progress line shown on upcoming trip tiles, plus a
/// service-alert line when gear falls due before the trip ends.
///
/// A trip in progress reads "In progress" instead of a countdown. Under the
/// trip list's Current Trip header, which already says so (#5710), the list
/// turns that off with [labelInProgress], and the first line is the
/// checklist progress alone, absent when there is none.
class UpcomingTripBanner extends ConsumerWidget {
  final Trip trip;

  /// The date the countdown counts from. The trip list passes the date it
  /// split its sections by, so a row built lazily after midnight still reads
  /// the same as the section it sits in (#5384). Defaults to the clock.
  final DateTime? today;

  /// Whether a trip in progress says so. The trip list turns it off for the
  /// trips its Current Trip header speaks for (#5710), and keeps it for a
  /// running side trip, whichever section its larger trip puts it in.
  final bool labelInProgress;

  const UpcomingTripBanner({
    super.key,
    required this.trip,
    this.today,
    this.labelInProgress = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final progressAsync = ref.watch(
      tripChecklistCombinedProgressProvider(trip.id),
    );
    final progress = progressAsync.value;
    final serviceAlerts =
        ref.watch(tripServiceAlertsProvider(trip.id)).value ?? const [];
    final margins =
        ref.watch(tripScrubberMarginsProvider(trip.id)).value ?? const [];
    final marginLine = tripScrubberMarginSummary(context.l10n, margins);
    final marginCaution = margins.any((m) => m.caution);
    // Red only when a blocking clock is already overdue; gear merely coming
    // due before the trip reads amber, matching the trip page's banner.
    final serviceColor =
        serviceAlerts.any(
          (a) => a.status.severity == ServiceClockSeverity.overdue,
        )
        ? StatusColors.of(context).alert.accent
        : StatusColors.of(context).warn.accent;

    // A trip with no dates has no countdown (issue #5287); the list never
    // shows it this banner.
    final startDate = trip.startDate;
    if (startDate == null) return const SizedBox.shrink();
    final now = today ?? clock.now();
    final inProgress = !trip.startsAfter(now) && !trip.endsBefore(now);
    final daysUntilStart = calendarDaysBetween(now, startDate);
    // The first line leads with the countdown, or for a running trip with
    // "In progress" unless the header above already says it.
    final lead = !inProgress
        ? context.l10n.trips_list_countdown(
            daysUntilStart < 0 ? 0 : daysUntilStart,
          )
        : labelInProgress
        ? context.l10n.trips_list_inProgress
        : null;
    final checklist = progress != null && progress.total > 0 ? progress : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (lead != null || checklist != null)
          Row(
            children: [
              if (lead != null) ...[
                Icon(
                  Icons.schedule,
                  size: 14,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: Spacing.s4),
                Text(
                  lead,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
              if (checklist != null) ...[
                if (lead != null) const SizedBox(width: Spacing.s12),
                Expanded(
                  child: Text(
                    context.l10n.checklists_progress(
                      checklist.done,
                      checklist.total,
                    ),
                    style: theme.textTheme.labelMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ],
          ),
        if (serviceAlerts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              children: [
                Icon(Icons.build, size: 14, color: serviceColor),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    // Per-clock alerts collapse to distinct items for the
                    // "N items" phrasing.
                    context.l10n.trips_serviceAlert_count(
                      serviceAlerts.map((a) => a.item.id).toSet().length,
                    ),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: serviceColor,
                      fontWeight: FontWeight.bold,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        if (marginLine != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              children: [
                Icon(
                  Icons.air,
                  size: 14,
                  color: marginCaution
                      ? theme.colorScheme.error
                      : theme.colorScheme.primary,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    marginLine,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: marginCaution
                          ? theme.colorScheme.error
                          : theme.colorScheme.primary,
                      fontWeight: FontWeight.bold,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
