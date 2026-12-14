import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_country_flags.dart';
import 'package:submersion/features/trips/presentation/widgets/upcoming_trip_stripe.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/selection_checkbox_slot.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

/// Single-row flat tile for the trip list (maximum density).
///
/// Row: Trip name (expanded) | Abbreviated date range (~100px) | Dive count (~40px) | Chevron
class DenseTripListTile extends ConsumerWidget {
  final TripWithStats tripWithStats;
  final bool isSelected;
  final VoidCallback? onTap;
  final bool showSharedBadge;
  final bool isSelectionMode;
  final bool isChecked;
  final ValueChanged<bool>? onCheckChanged;

  /// Marks the row with [UpcomingTripStripe] (issue #5384). The trip list
  /// sets it for every trip that has not yet ended, by the trip's own dates,
  /// so an ended side trip listed under an upcoming trip stays unmarked.
  /// Other hosts such as global search leave it off.
  final bool isUpcoming;

  /// How the trip nests (issue #3658): its side trip count, or the larger
  /// trip it is part of when that trip is not listed.
  final String? nestingNote;

  const DenseTripListTile({
    super.key,
    required this.tripWithStats,
    this.nestingNote,
    this.isSelected = false,
    this.onTap,
    this.showSharedBadge = false,
    this.isSelectionMode = false,
    this.isChecked = false,
    this.onCheckChanged,
    this.isUpcoming = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trip = tripWithStats.trip;
    final colorScheme = Theme.of(context).colorScheme;
    final rowColor = isSelected
        ? colorScheme.primaryContainer.withValues(alpha: 0.5)
        : null;
    final secondaryTextColor = colorScheme.onSurfaceVariant;

    // Month and day, plus the year outside the current one, ordered by the
    // diver's date format preference (#964).
    final units = ref.watch(unitFormatterProvider);
    final startStr = units.formatMonthDayWithYear(trip.startDate);
    final endStr = units.formatMonthDayWithYear(trip.endDate);
    final dateRangeStr = trip.hasDates
        ? '$startStr - $endStr'
        : context.l10n.trips_list_datesNotSet;

    return Semantics(
      button: true,
      label: '${trip.name}, $dateRangeStr',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: rowColor,
          border: Border(
            bottom: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.5),
              width: 0.5,
            ),
          ),
        ),
        child: UpcomingTripStripe(
          show: isUpcoming,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: kRecordRowDenseHorizontalPadding,
                vertical: 10,
              ),
              child: Row(
                children: [
                  SelectionCheckboxSlot(
                    isSelectionMode: isSelectionMode,
                    isChecked: isChecked,
                    onChanged: onCheckChanged,
                    gap: 8,
                  ),
                  // Trip name (expanded), then how it nests
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            trip.name,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(fontWeight: FontWeight.w600),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        TripCountryFlags(tripId: trip.id, maxFlags: 3, gap: 6),
                        if (nestingNote != null) ...[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              nestingNote!,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: secondaryTextColor),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (showSharedBadge) ...[
                    const SizedBox(width: 6),
                    Tooltip(
                      message:
                          context.l10n.accessibility_label_sharedWithProfiles,
                      child: Icon(
                        Icons.people_outline,
                        size: 16,
                        color: colorScheme.primary,
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  // Abbreviated date range (~100px)
                  SizedBox(
                    width: 100,
                    child: Text(
                      dateRangeStr,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: secondaryTextColor,
                      ),
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Dive count (~40px)
                  SizedBox(
                    width: 40,
                    child: Text(
                      '${tripWithStats.diveCount}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: secondaryTextColor,
                      ),
                      textAlign: TextAlign.right,
                    ),
                  ),
                  RecordListChevron(
                    size: RecordListChevron.denseSize,
                    color: secondaryTextColor,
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
