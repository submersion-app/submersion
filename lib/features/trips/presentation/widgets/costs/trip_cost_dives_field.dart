import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center_price.dart';
import 'package:submersion/features/trips/domain/entities/trip_cost.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The part of the cost line sheet about dives (issue #5959): how many a
/// package covers, what one costs, and the row that opens those that used
/// it. Nothing for a line that covers no dives and has none.
class TripCostDivesField extends StatelessWidget {
  const TripCostDivesField({
    super.key,
    required this.kind,
    required this.divesEach,
    this.divesEachError,
    this.priceCount,
    required this.line,
    required this.currency,
    required this.onChanged,
    required this.onChoose,
  });

  final PriceKind kind;

  /// The dives in each, asked for a dive package only.
  final TextEditingController divesEach;
  final String? divesEachError;

  /// The count of the centre price the line was made from, offered while
  /// the field is blank.
  final int? priceCount;

  /// The line as the sheet holds it now; null while a number in it cannot be
  /// read.
  final TripCost? line;
  final String currency;

  /// The count changed, by typing or by taking [priceCount].
  final VoidCallback onChanged;

  /// Opens the choice of dives, or null when they could not be read.
  final VoidCallback? onChoose;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final line = this.line;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final offer = divesEach.text.trim().isEmpty ? priceCount : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (kind == PriceKind.divePackage) ...[
          const SizedBox(height: Spacing.s12),
          TextField(
            key: const ValueKey('cost-dives-each'),
            controller: divesEach,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: l10n.trips_costs_divesEachLabel,
              errorText: divesEachError,
            ),
            onChanged: (_) => onChanged(),
          ),
          if (offer != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () {
                  divesEach.text = '$offer';
                  onChanged();
                },
                child: Text(l10n.trips_costs_divesEachFromPrice(offer)),
              ),
            ),
        ],
        if (line != null && line.divesCovered > 0) ...[
          const SizedBox(height: Spacing.s8),
          Text(
            l10n.trips_costs_divesInAll(
              line.divesCovered,
              formatMoney(line.diveShare!, currency),
            ),
            style: muted,
          ),
          ListTile(
            key: const ValueKey('cost-dives-row'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.scuba_diving),
            title: Text(l10n.trips_costs_divesRow),
            subtitle: Text(
              line.diveIds.length > line.divesCovered
                  ? l10n.trips_costs_divesOver(
                      line.diveIds.length,
                      line.divesCovered,
                    )
                  : l10n.trips_costs_divesUsed(
                      line.diveIds.length,
                      line.divesCovered,
                      line.divesLeft,
                      formatMoney(line.diveShare! * line.divesLeft, currency),
                    ),
            ),
            trailing: onChoose == null ? null : const Icon(Icons.chevron_right),
            onTap: onChoose,
          ),
          if (onChoose == null)
            Text(
              l10n.diveLog_error_loadingDives,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
        ] else if (line != null && line.diveIds.isNotEmpty) ...[
          const SizedBox(height: Spacing.s8),
          Text(
            l10n.trips_costs_divesReleased(line.diveIds.length),
            style: muted,
          ),
        ],
      ],
    );
  }
}
