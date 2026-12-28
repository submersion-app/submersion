import 'package:flutter/material.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/opening_hours/opening_hours_view.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_header.dart';

/// A site's opening hours (issue #5073) on their own card, with "open now"
/// read in the site's own time zone.
class SiteOpeningHoursCard extends StatelessWidget {
  const SiteOpeningHoursCard({super.key, required this.site, this.now});

  final DiveSite site;

  /// The current instant; a seam for tests.
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    final hours = site.openingHours;
    // Hours from a newer version can hold nothing this one shows.
    if (hours == null || hours.isEmpty) return const SizedBox.shrink();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RecordCardHeader(
              title: context.l10n.diveSites_detail_section_openingHours,
              leading: Icon(
                Icons.schedule,
                size: 20,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(height: 8),
            OpeningHoursView(
              hours: hours,
              latitude: site.location?.latitude,
              longitude: site.location?.longitude,
              now: now,
            ),
          ],
        ),
      ),
    );
  }
}
