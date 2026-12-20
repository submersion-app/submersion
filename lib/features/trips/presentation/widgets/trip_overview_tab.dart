import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/providers/async_value_extensions.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/services/trip_day_notes.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_ids.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_slots.dart';
import 'package:submersion/features/trips/presentation/helpers/trip_scan_in_sitting.dart';
import 'package:submersion/features/trips/presentation/providers/trip_story_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/overview/trip_prepare_overview.dart';
import 'package:submersion/features/trips/presentation/widgets/story/trip_story_view.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_detail_tabs.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Overview tab for a trip: the Prepare page before the first day, the
/// story from then on (#2845), one day at a time.
class TripOverviewTab extends ConsumerWidget {
  final TripWithStats tripWithStats;

  /// Where the Prepare overview's rows go; null uses the page's
  /// DefaultTabController.
  final ValueChanged<TripDetailTab>? onOpenTab;

  /// Which page of the story shows, held above the tabs so it survives a
  /// visit to another tab; null lets the story keep its own.
  final ValueNotifier<TripStorySelection?>? selection;

  /// Opens the trip editor at a day's note (#4625); null hides the action.
  final ValueChanged<TripNoteDay>? onEditDayNote;

  const TripOverviewTab({
    super.key,
    required this.tripWithStats,
    this.onOpenTab,
    this.selection,
    this.onEditDayNote,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trip = tripWithStats.trip;
    final storyAsync = ref.watch(tripStoryProvider(trip.id));
    // Render last-known data during reloads to avoid loading flashes on
    // sync invalidations.
    final story = storyAsync.valueOrNull;

    if (story == null) {
      if (storyAsync.hasError) {
        return Center(
          child: Text(
            '${context.l10n.common_label_error}: ${storyAsync.error}',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.error,
            ),
          ),
        );
      }
      return const Center(child: CircularProgressIndicator.adaptive());
    }

    // A page that edits in place lays the Overview out from the trip as
    // stored while unlocked: it changes at Save (issue #4527).
    final slots = TripCardSlotsScope.maybeOf(context);
    final layout = slots?.layout ?? trip;
    // A trip not dated yet has no days: the page prepares (issue #5287).
    if (!layout.hasDates) {
      return TripPrepareOverview(story: story, onOpenTab: onOpenTab);
    }
    // Before the first day the Trip tile prepares, under the same day strip
    // a trip under way has (issue #5886). From the first day on, in progress
    // or past, it tells the story. One view either way, so the strip and the
    // day chosen in it carry over the morning the trip starts.
    final planned = layout.startsAfter(clock.now());
    return TripStoryView(
      story: story,
      stats: tripWithStats,
      selection: selection,
      // The scan is the Dives card's: it unlocks a locked page, and the
      // dives it finds wait for Save. Outside a trip page it is not offered.
      onScanForDives: slots == null
          ? null
          : () {
              final session = slots.session ?? slots.unlockAt(TripCardId.dives);
              if (session != null) {
                scanForTripDivesInSitting(context, ref, session);
              }
            },
      onEditDayNote: onEditDayNote,
      tripPageBuilder: planned
          ? (_, notesKey) => TripPrepareOverview(
              story: story,
              onOpenTab: onOpenTab,
              notesKey: notesKey,
            )
          : null,
    );
  }
}
