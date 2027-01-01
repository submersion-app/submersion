import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/opening_hours/opening_hours_view.dart';

/// As wide as the week gets: the page spans a desktop window, and a day must
/// stay near its hours to be read as one row.
const double _maxWeekWidth = 480;

/// The dive center page's Opening hours (issue #4667): whether it is open
/// now, on the center's own clock, then its week. A permanently closed
/// center shows the week alone.
class DiveCenterOpeningHoursSection extends StatelessWidget {
  const DiveCenterOpeningHoursSection({
    super.key,
    required this.center,
    this.pencil,
    this.now,
  });

  final DiveCenter center;

  /// The card's pencil.
  final Widget? pencil;

  /// The current instant; a seam for tests.
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    final hours = center.openingHours;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.l10n.diveCenters_section_openingHours,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              ?pencil,
            ],
          ),
          if (hours != null && !hours.isEmpty) ...[
            const SizedBox(height: Spacing.s12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maxWeekWidth),
              child: OpeningHoursView(
                hours: hours,
                latitude: center.latitude,
                longitude: center.longitude,
                showsNow: !center.isPermanentlyClosed,
                now: now,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
