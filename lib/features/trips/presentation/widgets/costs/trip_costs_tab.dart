import 'package:flutter/material.dart';
import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/dive_centers/presentation/price_labels.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/domain/services/trip_cost_summary.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_ids.dart';
import 'package:submersion/features/trips/presentation/editing/trip_card_slots.dart';
import 'package:submersion/features/trips/presentation/editing/trip_costs_sitting.dart';
import 'package:submersion/features/trips/presentation/providers/trip_cost_providers.dart';
import 'package:submersion/features/trips/presentation/widgets/costs/trip_cost_estimate_sheet.dart';
import 'package:submersion/features/trips/presentation/widgets/costs/trip_cost_line_sheet.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/sitting_list.dart';
import 'package:submersion/shared/widgets/tile_subtitle_action.dart';

/// The trip page's Costs tab (issue #5286): the active diver's cost lines,
/// planned and paid, the trip's fills and dives that carry a cost, and a
/// total per currency. Lines are added, edited, marked paid and removed in
/// the page's sitting: a change on a locked page unlocks it first, and Save
/// writes it. Elsewhere it only reads.
class TripCostsTab extends ConsumerWidget {
  const TripCostsTab({super.key, required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slots = TripCardSlotsScope.maybeOf(context);
    final session = slots?.session;
    if (session == null) {
      final stored = ref.watch(tripCostsProvider(trip.id));
      return _content(
        context,
        ref,
        slots,
        stored.value,
        failed: stored.hasError && !stored.hasValue,
      );
    }
    final list = _list(ref);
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

  static SittingList<Trip, TripCost> _list(WidgetRef ref) => tripCostsList(
    repository: ref.read(tripCostRepositoryProvider),
    viewer: () => ref.read(validatedCurrentDiverIdProvider.future),
  );

  Widget _content(
    BuildContext context,
    WidgetRef ref,
    TripCardSlots? slots,
    List<TripCost>? lines, {
    required bool failed,
  }) {
    final l10n = context.l10n;
    final fallback = ref.watch(defaultCurrencyProvider);
    final inputs = ref.watch(tripCostInputsProvider(trip.id)).value;
    final centers = {
      for (final c in ref.watch(allDiveCentersProvider).value ?? const [])
        c.id: c.name,
    };
    final canEdit = slots != null && offersLogbookChanges;
    if (failed) return _note(context, l10n.trips_costs_errorLoading);
    if (lines == null) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    final summary = buildTripCostSummary(
      lines: lines,
      fills: inputs?.fills ?? const [],
      diveCosts: inputs?.diveCosts ?? const [],
      loggedDives: inputs?.loggedDives ?? 0,
      defaultCurrency: fallback,
      sideTripNames: inputs?.sideTripNames ?? const {},
      titleOf: (cost) => tripCostTitle(l10n, cost),
    );

    final actions = !offersLogbookChanges
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.fromLTRB(
              Spacing.s16,
              Spacing.s12,
              Spacing.s16,
              Spacing.s4,
            ),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: Spacing.s8,
              runSpacing: Spacing.s8,
              children: [
                TextButton.icon(
                  key: const Key('trip-costs-estimate'),
                  icon: const Icon(Icons.calculate_outlined),
                  label: Text(l10n.trips_costs_estimate),
                  onPressed: canEdit
                      ? () => _estimate(context, ref, lines)
                      : null,
                ),
                FilledButton.icon(
                  key: const Key('trip-costs-add'),
                  icon: const Icon(Icons.add),
                  label: Text(l10n.trips_costs_addLine),
                  onPressed: canEdit ? () => _edit(context, ref, null) : null,
                ),
              ],
            ),
          );

    return ListView(
      padding: const EdgeInsets.only(bottom: Spacing.s16),
      children: [
        actions,
        if (summary.entries.isEmpty)
          _note(context, l10n.trips_costs_empty)
        else ...[
          for (final entry in summary.entries)
            switch (entry) {
              TripCostLineEntry(:final cost, :final sideTripName) => _LineRow(
                key: Key('trip-cost-${cost.id}'),
                cost: cost,
                paidOn: cost.paidOn == null
                    ? null
                    : ref.watch(unitFormatterProvider).formatDate(cost.paidOn),
                currency: cost.currency ?? fallback,
                centerName: centers[cost.diveCenterId],
                sideTripName: sideTripName,
                onTap: canEdit ? () => _edit(context, ref, cost) : null,
                onMarkPaid: canEdit && !cost.isPaid
                    ? () => _change(
                        context,
                        ref,
                        (list) => costsMarkedPaid(list, cost.id, _today()),
                      )
                    : null,
              ),
              TripCostFillEntry(:final fills, :final amount, :final currency) =>
                ListTile(
                  leading: const Icon(Icons.propane_tank_outlined),
                  title: Text(l10n.trips_costs_fillsRow(fills)),
                  trailing: _Amount(formatMoney(amount, currency)),
                ),
              TripCostDiveEntry(
                :final diveId,
                :final diveNumber,
                :final amount,
                :final currency,
              ) =>
                ListTile(
                  leading: const Icon(Icons.scuba_diving),
                  title: Text(
                    diveNumber == null
                        ? l10n.trips_costs_diveRowUnnumbered
                        : l10n.trips_costs_diveRow(diveNumber),
                  ),
                  trailing: _Amount(formatMoney(amount, currency)),
                  onTap: () => context.push('/dives/$diveId'),
                ),
            },
          const Divider(),
          for (final total in summary.totals)
            _TotalRow(
              key: Key('trip-cost-total-${total.currency}'),
              total: total,
              loggedDives: inputs?.loggedDives ?? 0,
            ),
        ],
      ],
    );
  }

  static DateTime _today() {
    final now = clock.now();
    return DateTime.utc(now.year, now.month, now.day);
  }

  Widget _note(BuildContext context, String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(Spacing.s16),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  /// Opens the line sheet for [cost], a new line when null, and holds what
  /// it returns in the sitting.
  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    TripCost? cost,
  ) async {
    final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
    if (diverId == null || !context.mounted) return;
    final edit = await showTripCostLineSheet(
      context,
      trip: trip,
      diverId: diverId,
      editing: cost,
      currency: cost?.currency ?? ref.read(defaultCurrencyProvider),
    );
    if (edit == null || !context.mounted) return;
    await _change(
      context,
      ref,
      (list) => edit.removed
          ? costsWithout(list, edit.cost.id)
          : costsWith(list, edit.cost),
    );
  }

  /// Opens the estimate sheet and adds the planned lines it returns.
  Future<void> _estimate(
    BuildContext context,
    WidgetRef ref,
    List<TripCost> lines,
  ) async {
    final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
    if (diverId == null || !context.mounted) return;
    final inputs = await ref.read(tripCostInputsProvider(trip.id).future);
    if (!context.mounted) return;
    final added = await showTripCostEstimateSheet(
      context,
      trip: trip,
      diverId: diverId,
      loggedDives: inputs.loggedDives,
      tripCenterIds: {for (final l in lines) ?l.diveCenterId},
    );
    if (added == null || added.isEmpty || !context.mounted) return;
    await _change(context, ref, (list) => [...list, ...added]);
  }

  /// Applies [change] to the sitting's lines, unlocking the page first when
  /// it is locked.
  Future<void> _change(
    BuildContext context,
    WidgetRef ref,
    List<TripCost> Function(List<TripCost> list) change,
  ) async {
    final slots = TripCardSlotsScope.maybeOf(context);
    final EditSession<Trip>? session =
        slots?.session ?? slots?.unlockAt(TripCardId.costs);
    if (session == null) return;
    final list = _list(ref);
    final current = await list.currentOrRead(session);
    if (current == null) return;
    list.set(session, change(current));
  }
}

/// One cost line: what it was for, its status as a word and an icon, the
/// centre and side trip it belongs to, and its total.
class _LineRow extends StatelessWidget {
  const _LineRow({
    super.key,
    required this.cost,
    required this.currency,
    this.paidOn,
    this.centerName,
    this.sideTripName,
    this.onTap,
    this.onMarkPaid,
  });

  final TripCost cost;
  final String currency;

  /// When a paid line was paid, in the diver's date format.
  final String? paidOn;
  final String? centerName;
  final String? sideTripName;
  final VoidCallback? onTap;
  final VoidCallback? onMarkPaid;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final title = tripCostTitle(l10n, cost);
    final quantity = cost.quantity == 1
        ? null
        : '${NumberFormat.decimalPattern(locale).format(cost.quantity)} x '
              '${formatMoney(cost.unitAmount, currency)}';
    final details = [
      tripCostStatusName(l10n, cost.status),
      if (cost.isPaid) ?paidOn,
      ?centerName,
      if (sideTripName != null) l10n.trips_costs_onSideTrip(sideTripName!),
      ?quantity,
    ].join(' · ');
    return ListTile(
      onTap: onTap,
      leading: Icon(
        cost.isPaid ? Icons.check_circle_outline : Icons.schedule,
        color: cost.isPaid
            ? theme.colorScheme.primary
            : theme.colorScheme.onSurfaceVariant,
      ),
      title: Text(title),
      subtitle: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(details),
          if (onMarkPaid != null)
            TileSubtitleAction(
              actionKey: Key('trip-cost-mark-paid-${cost.id}'),
              label: l10n.trips_costs_markPaid,
              onPressed: onMarkPaid!,
            ),
        ],
      ),
      trailing: _Amount(formatMoney(cost.total, currency)),
    );
  }
}

/// A currency's paid and planned totals, and paid per logged dive.
class _TotalRow extends StatelessWidget {
  const _TotalRow({super.key, required this.total, required this.loggedDives});

  final TripCurrencyTotal total;
  final int loggedDives;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final c = total.currency;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s16,
        vertical: Spacing.s4,
      ),
      child: Wrap(
        spacing: Spacing.s16,
        runSpacing: Spacing.s4,
        children: [
          Text(
            l10n.trips_costs_totalPaid(formatMoney(total.paid, c)),
            style: theme.textTheme.titleSmall,
          ),
          if (total.planned > 0)
            Text(
              l10n.trips_costs_totalPlanned(formatMoney(total.planned, c)),
              style: theme.textTheme.bodyMedium,
            ),
          if (total.perDive case final perDive?)
            Text(
              l10n.trips_costs_perDive(formatMoney(perDive, c), loggedDives),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

/// An amount at the end of a row, in the weight the line totals use.
class _Amount extends StatelessWidget {
  const _Amount(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
  );
}
