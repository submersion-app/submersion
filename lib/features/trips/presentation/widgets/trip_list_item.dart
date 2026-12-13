import 'package:flutter/material.dart';

import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/card_photo/card_photo.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/presentation/providers/cover_photo_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_card_photo_background.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_country_flags.dart';
import 'package:submersion/features/trips/presentation/widgets/upcoming_trip_stripe.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item_colors.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_leading.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_stat.dart';

/// One trip in the list, in detailed or compact mode (issue #5542).
///
/// The cover photo the diver chose sits behind the row (issue #2023), a trip
/// that has not ended carries the upcoming stripe (issue #5384), and its
/// country flags follow the name (issue #4426).
class TripListItem extends ConsumerWidget {
  const TripListItem({
    super.key,
    required this.tripWithStats,
    this.mode = ListViewMode.detailed,
    this.nestingNote,
    this.isSelected = false,
    this.onTap,
    this.showSharedBadge = false,
    this.isSelectionMode = false,
    this.isChecked = false,
    this.onCheckChanged,
    this.isUpcoming = false,
  });

  final TripWithStats tripWithStats;
  final ListViewMode mode;

  /// How the trip nests (issue #3658): its side trip count, or the larger
  /// trip it is part of when that trip is not listed.
  final String? nestingNote;
  final bool isSelected;
  final VoidCallback? onTap;
  final bool showSharedBadge;
  final bool isSelectionMode;
  final bool isChecked;
  final ValueChanged<bool>? onCheckChanged;

  /// Marks the row with [UpcomingTripStripe]. The trip list sets it for every
  /// trip that has not yet ended; other hosts such as global search leave it
  /// off.
  final bool isUpcoming;

  static const int _maxFlags = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final trip = tripWithStats.trip;
    final units = ref.watch(unitFormatterProvider);
    final compact = mode != ListViewMode.detailed;
    final tinted = isSelectionMode ? isChecked : isSelected;
    // The two dates are joined with a dash rather than a connector word: a
    // translated "to" would need an ARB key per locale to read correctly.
    final dateRange =
        '${units.formatDate(trip.startDate)} - ${units.formatDate(trip.endDate)}';
    // A liveaboard or resort named like the trip itself would print the name
    // twice (issue #5542).
    final place = trip.subtitle?.trim();
    final shownPlace =
        place == null ||
            place.isEmpty ||
            place.toLowerCase() == trip.name.trim().toLowerCase()
        ? null
        : place;
    final diveCount = l10n.trips_list_tile_diveCount(tripWithStats.diveCount);
    final runtime = tripWithStats.totalRuntime > 0
        ? tripWithStats.formattedRuntime
        : null;
    final CardPhoto? cover = tinted
        ? null
        : ref.watch(
            coverCardPhotoProvider((owner: CoverOwner.trip, ownerId: trip.id)),
          );
    final brightness = Theme.of(context).brightness;

    return EntityListItem(
      featureId: 'trips',
      title: trip.name,
      mode: mode,
      leading: EntityListLeading(
        child: Icon(trip.isLiveaboard ? Icons.sailing : Icons.flight_takeoff),
      ),
      titleBadges: [
        if (tripHasFlags(ref, trip.id))
          TripCountryFlags(tripId: trip.id, maxFlags: _maxFlags),
        if (showSharedBadge)
          Builder(
            builder: (context) => Tooltip(
              message: l10n.accessibility_label_sharedWithProfiles,
              child: Icon(
                Icons.people_outline,
                size: 16,
                color: EntityListItemColors.of(context).accent,
              ),
            ),
          ),
      ],
      subtitle: compact || shownPlace == null
          ? Text(dateRange)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(dateRange), Text(shownPlace)],
            ),
      stats: [
        EntityListStat(icon: Icons.scuba_diving, text: diveCount),
        // Before the runtime, so a compact row's two stats keep how the trip
        // nests (issue #3658).
        if (nestingNote case final note?)
          EntityListStat(icon: Icons.account_tree_outlined, text: note),
        if (runtime != null) EntityListStat(icon: Icons.timer, text: runtime),
      ],
      background: cover == null
          ? null
          : (context, content) =>
                DiveCardPhotoBackground(photo: cover, child: content),
      fill: cover == null ? null : DiveCardPhotoScrim.textBase(brightness),
      decoration: isUpcoming
          ? (row) => UpcomingTripStripe(show: true, onFill: tinted, child: row)
          : null,
      isSelected: isSelected,
      isChecked: isChecked,
      isSelectionMode: isSelectionMode,
      onCheckedChanged: onCheckChanged,
      onTap: onTap,
      // The dates, place and figures are read from the row itself.
      semanticsLabel: trip.name,
    );
  }
}
