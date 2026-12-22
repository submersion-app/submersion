import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip_site_wish.dart';
import 'package:submersion/features/trips/domain/services/trip_site_wish_status.dart';
import 'package:submersion/l10n/l10n_extension.dart';

enum _WishAction { planDive, openDive, openSite, remove }

/// One site on a trip's wish list: a tick, the site and where it is, its
/// state as an icon and a word, and a menu to plan a dive there, open the
/// dive or the site, or take it off the list.
///
/// A dived wish is ticked and the tick cannot be taken back: the dive meets
/// it. Null [onCheckedChanged] and [onRemove] leave the list read-only.
class TripSiteWishRow extends ConsumerWidget {
  const TripSiteWishRow({
    super.key,
    required this.wish,
    required this.status,
    this.onPlanDive,
    required this.onOpenDive,
    required this.onOpenSite,
    this.onCheckedChanged,
    this.onRemove,
  });

  final TripSiteWish wish;
  final TripSiteWishStatus status;

  /// Null hides Plan dive: a trip not dated yet holds no dives, planned
  /// ones included (issue #5287).
  final ValueChanged<DiveSite>? onPlanDive;
  final ValueChanged<Dive> onOpenDive;
  final VoidCallback onOpenSite;
  final ValueChanged<bool>? onCheckedChanged;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final site = ref.watch(siteProvider(wish.siteId)).value;
    final state = status.state;
    final dived = state == TripSiteWishState.dived;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    final (IconData icon, String word) = switch (state) {
      TripSiteWishState.wished => (
        Icons.star_border,
        l10n.trips_siteWishes_state_wished,
      ),
      TripSiteWishState.planned => (
        Icons.event_outlined,
        l10n.trips_siteWishes_state_planned(
          units.formatMonthDay(status.plannedDives.first.dateTime),
        ),
      ),
      TripSiteWishState.checkedOff => (
        Icons.check,
        l10n.trips_siteWishes_state_checkedOff,
      ),
      TripSiteWishState.dived => (
        Icons.check_circle_outline,
        status.loggedDives.length == 1
            ? l10n.trips_siteWishes_state_dived(
                units.formatMonthDay(status.loggedDives.first.dateTime),
              )
            : l10n.trips_siteWishes_state_divedTimes(status.loggedDives.length),
      ),
    };
    final stateColor = state.isDone
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;
    final location = site?.locationString ?? '';
    final dive =
        status.loggedDives.firstOrNull ?? status.plannedDives.firstOrNull;
    final onChecked = onCheckedChanged;

    return InkWell(
      onTap: onOpenSite,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Spacing.s8,
          vertical: Spacing.s4,
        ),
        child: Row(
          children: [
            Tooltip(
              message: dived ? l10n.trips_siteWishes_divedTooltip : '',
              child: Checkbox(
                key: Key('trip-site-wish-check-${wish.id}'),
                value: state.isDone,
                onChanged: onChecked == null || dived
                    ? null
                    : (v) => onChecked(v ?? false),
              ),
            ),
            const SizedBox(width: Spacing.s4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    site?.name ?? l10n.trips_detail_dives_unknownSite,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                      decoration: state.isDone
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (location.isNotEmpty)
                    Text(
                      location,
                      style: small,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  const SizedBox(height: Spacing.s2),
                  Row(
                    children: [
                      Icon(icon, size: 14, color: stateColor),
                      const SizedBox(width: Spacing.s4),
                      Flexible(
                        child: Text(
                          word,
                          style: small?.copyWith(color: stateColor),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            PopupMenuButton<_WishAction>(
              key: Key('trip-site-wish-menu-${wish.id}'),
              tooltip: l10n.trips_siteWishes_menuTooltip,
              onSelected: (action) => switch (action) {
                _WishAction.planDive =>
                  site == null ? null : onPlanDive?.call(site),
                _WishAction.openDive => dive == null ? null : onOpenDive(dive),
                _WishAction.openSite => onOpenSite(),
                _WishAction.remove => onRemove?.call(),
              },
              itemBuilder: (context) => [
                if (onPlanDive != null)
                  PopupMenuItem(
                    value: _WishAction.planDive,
                    enabled: site != null,
                    child: ListTile(
                      leading: const Icon(Icons.event_available_outlined),
                      title: Text(l10n.trips_siteWishes_planDive),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                if (dive != null)
                  PopupMenuItem(
                    value: _WishAction.openDive,
                    child: ListTile(
                      leading: const Icon(Icons.scuba_diving),
                      title: Text(
                        status.loggedDives.isNotEmpty
                            ? l10n.trips_siteWishes_openDive
                            : l10n.trips_siteWishes_openPlannedDive,
                      ),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                PopupMenuItem(
                  value: _WishAction.openSite,
                  child: ListTile(
                    leading: const Icon(Icons.place_outlined),
                    title: Text(l10n.trips_siteWishes_openSite),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                if (onRemove != null)
                  PopupMenuItem(
                    value: _WishAction.remove,
                    child: ListTile(
                      leading: const Icon(Icons.remove_circle_outline),
                      title: Text(l10n.trips_siteWishes_remove),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
