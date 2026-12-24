import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost_dive.dart';
import 'package:submersion/features/trips/domain/services/trip_cost_dive_choice.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Opens the choice of the dives that used [line] (issue #5959) from
/// [dives], the ones that may go on it, oldest first. Pops with the ids
/// chosen, in that order, or null when closed; nothing is written here.
/// [otherLines] are the lines a dive would leave, named by [titleOf].
Future<List<String>?> showTripCostDivesSheet(
  BuildContext context, {
  required TripCost line,
  required String lineTitle,
  required List<TripCostDive> dives,
  required List<TripCost> otherLines,
  required String Function(TripCost) titleOf,
}) => showModalBottomSheet<List<String>>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  // The route leaves the bottom inset to the sheet, whose buttons stay in
  // place there and have to clear the system navigation bar.
  builder: (_) => SafeArea(
    top: false,
    child: TripCostDivesSheet(
      line: line,
      lineTitle: lineTitle,
      dives: dives,
      otherLines: otherLines,
      titleOf: titleOf,
    ),
  ),
);

/// The list of [showTripCostDivesSheet].
class TripCostDivesSheet extends ConsumerStatefulWidget {
  const TripCostDivesSheet({
    super.key,
    required this.line,
    required this.lineTitle,
    required this.dives,
    required this.otherLines,
    required this.titleOf,
  });

  final TripCost line;
  final String lineTitle;
  final List<TripCostDive> dives;
  final List<TripCost> otherLines;
  final String Function(TripCost) titleOf;

  @override
  ConsumerState<TripCostDivesSheet> createState() => _TripCostDivesSheetState();
}

class _TripCostDivesSheetState extends ConsumerState<TripCostDivesSheet> {
  late final Map<String, TripCost> _otherLineOf = {
    for (final other in widget.otherLines)
      for (final id in other.diveIds) id: other,
  };
  late Set<String> _ticked;

  @override
  void initState() {
    super.initState();
    // Those in the list: one that has left the trip has no row to untick.
    _ticked = {
      for (final dive in widget.dives)
        if (widget.line.diveIds.contains(dive.id)) dive.id,
    };
    // Only the first time: a dive the diver took off stays off.
    if (widget.line.diveIds.isEmpty) _ticked = _suggested().toSet();
  }

  /// The dives still worth ticking, given what is ticked now.
  List<String> _suggested() => suggestedPackageDives(
    line: widget.line.copyWith(diveIds: _ticked.toList()),
    assignable: widget.dives,
    otherLines: widget.otherLines,
  );

  void _toggle(String id, bool ticked) => setState(
    () => _ticked = ticked
        ? {..._ticked, id}
        : {
            for (final t in _ticked)
              if (t != id) t,
          },
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final fallback = ref.watch(defaultCurrencyProvider);
    final covered = widget.line.divesCovered;
    final over = _ticked.length - covered;
    final suggested = _suggested();
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.s16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.trips_costs_chooseDives,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    const SizedBox(width: Spacing.s12),
                    Text(
                      l10n.trips_costs_chooseCount(_ticked.length, covered),
                      style: theme.textTheme.titleSmall,
                    ),
                  ],
                ),
                Text(
                  widget.lineTitle,
                  style: muted,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (widget.dives.isEmpty) ...[
                  const SizedBox(height: Spacing.s12),
                  Text(l10n.trips_costs_noLoggedDives),
                ] else if (over >= 0) ...[
                  const SizedBox(height: Spacing.s8),
                  Text(
                    over > 0
                        ? l10n.trips_costs_tooMany(over)
                        : l10n.trips_costs_allUsed,
                    style: over > 0
                        ? theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.error,
                          )
                        : muted,
                  ),
                ],
              ],
            ),
          ),
          if (suggested.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.s4),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const ValueKey('cost-dives-tick-center'),
                  icon: const Icon(Icons.done_all),
                  label: Text(l10n.trips_costs_tickCenter),
                  onPressed: () =>
                      setState(() => _ticked = {..._ticked, ...suggested}),
                ),
              ),
            ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: widget.dives.length,
              itemBuilder: (context, index) {
                final dive = widget.dives[index];
                final ticked = _ticked.contains(dive.id);
                return CheckboxListTile(
                  key: ValueKey('cost-dive-${dive.id}'),
                  controlAffinity: ListTileControlAffinity.leading,
                  value: ticked,
                  // At the count only a ticked dive can change.
                  onChanged: ticked || over < 0
                      ? (value) => _toggle(dive.id, value ?? false)
                      : null,
                  title: Text(_title(l10n, dive, units)),
                  subtitle: Text(_details(l10n, dive, units, fallback)),
                );
              },
            ),
          ),
          const SizedBox(height: Spacing.s8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
            child: OverflowBar(
              alignment: MainAxisAlignment.end,
              spacing: Spacing.s8,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.common_action_cancel),
                ),
                FilledButton(
                  key: const ValueKey('cost-dives-confirm'),
                  onPressed: () => Navigator.of(context).pop([
                    for (final dive in widget.dives)
                      if (_ticked.contains(dive.id)) dive.id,
                  ]),
                  child: Text(l10n.trips_costs_useDives),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// "Dive 213 · Salt Pier", or whichever half the dive has, or its date.
  String _title(AppLocalizations l10n, TripCostDive dive, UnitFormatter units) {
    final parts = [
      if (dive.number case final number?) l10n.trips_costs_diveName(number),
      ?dive.siteName,
    ];
    return parts.isEmpty
        ? units.formatDateTimeBullet(dive.dateTime)
        : parts.join(' · ');
  }

  String _details(
    AppLocalizations l10n,
    TripCostDive dive,
    UnitFormatter units,
    String fallback,
  ) {
    String own(double cost) {
      final amount = formatMoney(cost, dive.currency ?? fallback);
      return widget.line.isPaid
          ? l10n.trips_costs_ownCostSetAside(amount)
          : l10n.trips_costs_ownCostUntilPaid(amount);
    }

    return [
      [units.formatDateTimeBullet(dive.dateTime), ?dive.centerName].join(' · '),
      if (dive.cost case final cost?) own(cost),
      if (_otherLineOf[dive.id] case final other?)
        l10n.trips_costs_onOtherLine(widget.titleOf(other)),
    ].join('\n');
  }
}
