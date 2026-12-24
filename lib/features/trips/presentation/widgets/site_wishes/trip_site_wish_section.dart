import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_prefill.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_picker/site_picker_sheet.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_site_wish.dart';
import 'package:submersion/features/trips/domain/services/trip_site_wish_status.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_ids.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_slots.dart';
import 'package:submersion/features/trips/presentation/editing/trip_site_wishes_sitting.dart';
import 'package:submersion/features/trips/presentation/providers/trip_day_picker_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_site_wish_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/site_wishes/trip_site_wish_row.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

const _uuid = Uuid();

/// The trip's site wish list, at the head of its Dives tab: the sites the
/// diver hopes to dive there, each marked wished, planned, dived or ticked
/// off. On a trip page that edits in place, adding, ticking off and
/// removing a site unlock a locked page and wait for Save; Log a dive here
/// in advance makes a dive of its own and needs no unlock. Elsewhere it
/// only reads.
class TripSiteWishSection extends ConsumerWidget {
  const TripSiteWishSection({super.key, required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slots = TripCardSlotsScope.maybeOf(context);
    final session = slots?.session;
    if (session == null) {
      final stored = ref.watch(tripSiteWishesProvider(tripId));
      return _content(
        context,
        ref,
        slots,
        stored.value,
        failed: stored.hasError && !stored.hasValue,
      );
    }
    final list = tripSiteWishes(ref.read(tripSiteWishRepositoryProvider));
    return ListenableBuilder(
      listenable: list.changes(session),
      builder: (context, _) => Consumer(
        builder: (context, ref, _) => _content(
          context,
          ref,
          slots,
          list.current(session),
          failed: list.failed(session),
        ),
      ),
    );
  }

  Widget _content(
    BuildContext context,
    WidgetRef ref,
    TripCardSlots? slots,
    List<TripSiteWish>? wishes, {
    required bool failed,
  }) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final dives = ref.watch(divesForTripProvider(tripId)).value ?? const [];
    // Until the read answers, every plan counts as undived: a plan shown as
    // planned for a moment is better than one shown as dived.
    final undived =
        ref.watch(tripUndivedPlanIdsProvider(tripId)).value ??
        {
          for (final d in dives)
            if (d.isPlanned) d.id,
        };
    final canEdit = slots != null && offersLogbookChanges;
    // A planned dive would date a trip not dated yet (issue #5287).
    final canPlan =
        (slots?.shown ?? ref.watch(tripByIdProvider(tripId)).value)?.hasDates ??
        true;
    final statuses = {
      for (final w in wishes ?? const <TripSiteWish>[])
        w.id: tripSiteWishStatus(w, dives, undived),
    };
    final ordered = wishes == null
        ? const <TripSiteWish>[]
        : orderTripSiteWishes(wishes, (w) => statuses[w.id]!.state);
    final done = statuses.values.where((s) => s.state.isDone).length;

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s12,
        Spacing.s8,
        Spacing.s4,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.trips_siteWishes_title,
                  style: theme.textTheme.titleSmall,
                ),
                if (ordered.isNotEmpty)
                  Text(
                    l10n.trips_siteWishes_progress(done, ordered.length),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          if (canEdit)
            TextButton.icon(
              key: const Key('trip-site-wish-add'),
              icon: const Icon(Icons.add_location_alt_outlined),
              label: Text(l10n.trips_siteWishes_add),
              onPressed: () => _addSite(context, ref, wishes),
            ),
        ],
      ),
    );

    final Widget body;
    if (failed) {
      body = _note(context, l10n.trips_siteWishes_errorLoading);
    } else if (wishes == null) {
      body = const Padding(
        padding: EdgeInsets.all(Spacing.s16),
        child: Center(child: CircularProgressIndicator.adaptive()),
      );
    } else if (ordered.isEmpty) {
      body = _note(context, l10n.trips_siteWishes_empty);
    } else {
      body = Column(
        children: [
          for (final wish in ordered)
            TripSiteWishRow(
              key: Key('trip-site-wish-${wish.id}'),
              wish: wish,
              status: statuses[wish.id]!,
              onCheckedChanged: canEdit
                  ? (checked) => _change(
                      context,
                      ref,
                      (list) => withWishCheckedOff(
                        list,
                        wish.id,
                        checked: checked,
                        now: clock.now(),
                      ),
                    )
                  : null,
              onRemove: canEdit
                  ? () => _change(
                      context,
                      ref,
                      (list) => withoutWish(list, wish.id),
                    )
                  : null,
              onPlanDive: canPlan
                  ? (site) => _planDive(context, ref, site)
                  : null,
              onOpenDive: (dive) => context.push('/dives/${dive.id}'),
              onOpenSite: () => context.push('/sites/${wish.siteId}'),
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [header, body, const Divider()],
    );
  }

  Widget _note(BuildContext context, String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s4,
        Spacing.s16,
        Spacing.s12,
      ),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Future<void> _addSite(
    BuildContext context,
    WidgetRef ref,
    List<TripSiteWish>? wishes,
  ) async {
    final site = await pickOrCreateSite(context, ref, selectedSiteId: null);
    if (site == null || !context.mounted) return;
    await _change(
      context,
      ref,
      (list) => withSiteWished(
        list,
        tripId: tripId,
        siteId: site.id,
        id: _uuid.v4(),
        now: clock.now(),
      ),
    );
  }

  /// Applies [change] to the sitting's wish list, unlocking the page first
  /// when it is locked.
  Future<void> _change(
    BuildContext context,
    WidgetRef ref,
    List<TripSiteWish> Function(List<TripSiteWish> list) change,
  ) async {
    final slots = TripCardSlotsScope.maybeOf(context);
    final EditSession<Trip>? session =
        slots?.session ?? slots?.unlockAt(TripCardId.siteWishes);
    if (session == null) return;
    final list = tripSiteWishes(ref.read(tripSiteWishRepositoryProvider));
    final current = await list.currentOrRead(session);
    if (current == null) return;
    list.set(session, change(current));
  }

  void _planDive(BuildContext context, WidgetRef ref, DiveSite site) {
    // Dated from the trip as the page shows it, as Plan dive is offered
    // from it: the sitting's dates while unlocked, which may not be saved
    // yet (issue #5287).
    final trip =
        TripCardSlotsScope.maybeOf(context)?.shown ??
        ref.read(tripByIdProvider(tripId)).value;
    // A trip with no dates suggests no day (issue #5287).
    final date = switch ((trip?.startDate, trip?.endDate)) {
      (final startDate?, final endDate?) => wishPlanDate((
        startDate: startDate,
        endDate: endDate,
      ), clock.now()),
      _ => null,
    };
    context.push(
      Uri(path: '/dives/new', queryParameters: {'tripId': tripId}).toString(),
      extra: DivePrefill(isPlanned: true, site: site, dateTime: date),
    );
  }
}
