import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/courses/domain/services/course_trip_cost.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/detail_row/detail_row.dart';

/// A row of the course's Details card for what trip cost lines pay (issue
/// #5959): the amounts, and under them each trip, which opens on a tap.
class CourseTripCostRow extends StatelessWidget {
  const CourseTripCostRow({super.key, required this.label, required this.part});

  final String label;
  final CourseTripCostPart part;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return DetailRow(
      icon: Icons.payments_outlined,
      iconSize: 16,
      iconGap: Spacing.s8,
      iconColor: muted,
      label: label,
      padding: const EdgeInsets.symmetric(vertical: Spacing.s4),
      value: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              for (final a in part.amounts) formatMoney(a.amount, a.currency),
            ].join(', '),
            style: theme.textTheme.bodyMedium,
          ),
          for (final trip in part.trips)
            // A node of its own: in the Card it would merge into the card's.
            Semantics(
              container: true,
              button: true,
              child: InkWell(
                onTap: () => context.push('/trips/${trip.id}'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Spacing.s4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          context.l10n.courses_costFromTrip(trip.name),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: Spacing.s4),
                      ExcludeSemantics(
                        child: Icon(
                          Icons.chevron_right,
                          size: 16,
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
