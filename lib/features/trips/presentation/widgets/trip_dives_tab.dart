import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_number_badge.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_ids.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_slots.dart';
import 'package:submersion/features/trips/presentation/editing/trip_dives_sitting.dart';
import 'package:submersion/features/trips/presentation/helpers/trip_scan_in_sitting.dart';
import 'package:submersion/features/trips/presentation/navigation/plan_dive_for_trip.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/trips/presentation/providers/side_trip_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/side_trip_tag.dart';
import 'package:submersion/features/trips/presentation/widgets/site_wishes/trip_site_wish_section.dart';
import 'package:submersion/core/theme/spacing.dart';

/// The Dives tab: every dive on the trip in time order, each opening its
/// dive (#2845 put it on every trip; it was the liveaboard layout's).
///
/// On a trip page that edits in place (issue #4527) it is the Dives card:
/// it offers Scan for dives, which unlocks a locked page first, and lists
/// the dives the scan added in the sitting, marked and with Take out.
///
/// On every trip page it offers Log a dive in advance, a new planned dive
/// already on the trip (issue #5245).
class TripDivesTab extends ConsumerWidget {
  final Trip trip;

  const TripDivesTab({super.key, required this.trip});

  String get tripId => trip.id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slots = TripCardSlotsScope.maybeOf(context);
    final session = slots?.session;
    if (session == null) return _build(context, ref, slots, null);
    // A Consumer of its own, so what the list watches is watched by the
    // element that rebuilds with the sitting.
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) => Consumer(
        builder: (context, ref, _) => _build(context, ref, slots, session),
      ),
    );
  }

  Widget _build(
    BuildContext context,
    WidgetRef ref,
    TripCardSlots? slots,
    EditSession<Trip>? session,
  ) {
    final divesAsync = ref.watch(divesForTripProvider(tripId));
    // A larger trip lists its side trips' dives too, each tagged with its
    // side trip (issue #3658).
    final sideTripNames = {
      for (final t in ref.watch(sideTripsProvider(tripId)).value ?? const [])
        t.id: t.name,
    };
    final held = session == null
        ? const <Dive>[]
        : scannedDivesOf(session).dives;
    final heldIds = {for (final d in held) d.id};
    void scan() {
      final open = slots?.session ?? slots?.unlockAt(TripCardId.dives);
      if (open != null) scanForTripDivesInSitting(context, ref, open);
    }

    final scanButton = slots == null
        ? null
        : FilledButton.tonalIcon(
            key: const Key('trip-dives-scan'),
            icon: const Icon(Icons.playlist_add),
            label: Text(context.l10n.trips_diveScan_findButton),
            onPressed: scan,
          );
    // Log a dive in advance, and Scan for dives where the page edits in
    // place. With no dives yet it is the way in, so it is the filled button
    // there.
    Widget actions({required bool empty}) {
      if (!offersLogbookChanges) return const SizedBox.shrink();
      const icon = Icon(Icons.edit_calendar_outlined);
      final label = Text(context.l10n.trips_detail_dives_planDive);
      // Dated from the trip as the page shows it: the sitting's dates while
      // unlocked, which may not be saved yet.
      void plan() => planDiveForTrip(context, session?.working ?? trip);
      return Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          Spacing.s16,
          Spacing.s12,
          Spacing.s16,
          0,
        ),
        child: Wrap(
          alignment: empty ? WrapAlignment.center : WrapAlignment.end,
          spacing: Spacing.s8,
          runSpacing: Spacing.s8,
          children: [
            if (empty)
              FilledButton.icon(
                key: const Key('trip-dives-plan'),
                onPressed: plan,
                icon: icon,
                label: label,
              )
            else
              TextButton.icon(
                key: const Key('trip-dives-plan'),
                onPressed: plan,
                icon: icon,
                label: label,
              ),
            ?scanButton,
          ],
        ),
      );
    }

    final wishes = TripSiteWishSection(tripId: tripId);
    return divesAsync.when(
      data: (stored) {
        final dives = [...stored, ...held];
        // Entry-time order, as the story and the dive list order them.
        final sortedDives = List.of(
          dives,
        )..sort((a, b) => a.effectiveEntryTime.compareTo(b.effectiveEntryTime));
        // The site wish list heads the tab, with or without dives: before a
        // trip it is most of what there is to see.
        const lead = 2;
        return ListView.builder(
          padding: const EdgeInsets.only(bottom: 16),
          itemCount: lead + (sortedDives.isEmpty ? 1 : sortedDives.length),
          itemBuilder: (context, index) {
            if (index == 0) return wishes;
            if (index == 1) {
              // With no dives the actions sit under the empty message.
              if (sortedDives.isEmpty) {
                return const SizedBox(height: Spacing.s16);
              }
              return Align(
                alignment: AlignmentDirectional.centerEnd,
                child: actions(empty: false),
              );
            }
            if (sortedDives.isEmpty && !(session?.working ?? trip).hasDates) {
              // A trip not dated yet holds no dives: neither a planned one
              // nor a scan, which would date it (issue #5287).
              return Padding(
                padding: const EdgeInsets.all(Spacing.s16),
                child: Column(
                  children: [
                    Text(
                      context.l10n.trips_detail_dives_undated,
                      textAlign: TextAlign.center,
                    ),
                    if (slots != null && offersLogbookChanges)
                      Padding(
                        padding: const EdgeInsets.only(top: Spacing.s12),
                        child: FilledButton.icon(
                          key: const Key('trip-dives-set-dates'),
                          onPressed: () => slots.openCard(TripCardId.header),
                          icon: const Icon(Icons.calendar_today),
                          label: Text(
                            context.l10n.trips_detail_dives_undatedAction,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            }
            if (sortedDives.isEmpty) {
              return Padding(
                padding: const EdgeInsets.all(Spacing.s16),
                child: Column(
                  children: [
                    Text(
                      context.l10n.trips_detail_dives_empty,
                      textAlign: TextAlign.center,
                    ),
                    actions(empty: true),
                  ],
                ),
              );
            }
            final dive = sortedDives[index - lead];
            final isHeld = heldIds.contains(dive.id);
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _DiveRow(
                dive: dive,
                sideTripName: sideTripNames[dive.tripId],
                onTakeOut: isHeld && session != null
                    ? () => takeOutScannedDive(
                        session,
                        ref.read(tripRepositoryProvider),
                        dive.id,
                      )
                    : null,
              ),
            );
          },
        );
      },
      loading: () => const Center(child: CircularProgressIndicator.adaptive()),
      error: (e, _) =>
          Center(child: Text(context.l10n.trips_detail_dives_errorLoading)),
    );
  }
}

/// One dive of the trip, opening its page. With [onTakeOut] it is one the
/// trip's sitting added: marked as not saved, with Take out.
class _DiveRow extends ConsumerWidget {
  const _DiveRow({required this.dive, this.sideTripName, this.onTakeOut});

  final Dive dive;
  final String? sideTripName;
  final VoidCallback? onTakeOut;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitFormatterProvider);
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final takeOut = onTakeOut;
    return InkWell(
      key: Key('trip-dive-${dive.id}'),
      onTap: () => context.push('/dives/${dive.id}'),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          children: [
            DiveNumberBadge(diveNumber: dive.diveNumber),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    dive.site?.name ??
                        context.l10n.trips_detail_dives_unknownSite,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Text(units.formatMonthDay(dive.dateTime), style: small),
                      if (sideTripName case final name?)
                        Flexible(child: SideTripTag(name: name)),
                    ],
                  ),
                  if (takeOut != null)
                    Text(
                      context.l10n.trips_sitting_notSaved,
                      style: small?.copyWith(
                        color: theme.colorScheme.primary,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (dive.maxDepth != null)
                  Text(
                    units.formatDepth(dive.maxDepth),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                // Measured runtime, matching the trip totals so these rows
                // add up to the figure the Overview tab reports (issue
                // #889).
                if (dive.measuredRuntime case final runtime?)
                  Text(
                    context.l10n.diveLog_sources_minutes(runtime.inMinutes),
                    style: small,
                  ),
              ],
            ),
            const SizedBox(width: 4),
            if (takeOut != null)
              TextButton(
                key: Key('trip-dive-takeOut-${dive.id}'),
                onPressed: takeOut,
                child: Text(context.l10n.trips_sitting_takeOut),
              )
            else
              Icon(
                Icons.chevron_right,
                color: theme.colorScheme.onSurfaceVariant,
                size: 20,
              ),
          ],
        ),
      ),
    );
  }
}
