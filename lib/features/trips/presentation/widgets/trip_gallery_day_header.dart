import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_gallery_dive_header.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The heading of a run of the trip's own photos in the trip gallery (issue
/// #1746): the day, then that they were taken off the dives and how many.
/// Tapping it collapses or expands the run, as a dive's header does, and it
/// takes the same height ([TripGalleryDiveHeader.extentOf]).
class TripGalleryDayHeader extends ConsumerWidget {
  const TripGalleryDayHeader({
    super.key,
    required this.day,
    required this.photoCount,
    required this.expanded,
    required this.onToggle,
  });

  /// Midnight UTC of the wall-clock date.
  final DateTime day;
  final int photoCount;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    return TripGalleryHeaderLayout(
      title: units.formatWeekdayMonthDay(day),
      subtitle: l10n.trips_gallery_daySection_subtitle(
        photoCount,
        l10n.trips_gallery_diveSection_photoCount(photoCount),
      ),
      expanded: expanded,
      onToggle: onToggle,
    );
  }
}
