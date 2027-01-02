import 'package:flutter/widgets.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/features/insights/domain/map/map_ring_records.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_ring_painters.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_ring_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// What the Seasons layer draws around a site.
class SeasonsSource extends SiteAnchoredSource {
  const SeasonsSource();

  @override
  String get layerId => kSeasonsLayerId;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_seasons;

  @override
  Color get hue => MapDataColors.seasons;

  @override
  Provider<Set<String>> get drawn => mapSeasonsDrawnProvider;

  @override
  SiteMarkPart? watchPart(
    WidgetRef ref,
    List<String> siteIds,
    SiteBands bands,
  ) {
    final bySite = ref.watch(mapSeasonsShownProvider).value?.bySite;
    if (bySite == null) return null;
    final months = addMonths([for (final id in siteIds) ?bySite[id]]);
    if (monthsWithDives(months) == 0) return null;
    return MonthRingPart(months: months, band: bands.seasons!);
  }
}

/// What the Buddies layer draws around a site: the ring split by buddy, or
/// the picked buddy's share of it.
class BuddiesSource extends SiteAnchoredSource {
  const BuddiesSource();

  @override
  String get layerId => kBuddiesLayerId;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_buddies;

  @override
  Color get hue => MapDataColors.buddies;

  @override
  Provider<Set<String>> get drawn => mapBuddiesDrawnProvider;

  @override
  SiteMarkPart? watchPart(
    WidgetRef ref,
    List<String> siteIds,
    SiteBands bands,
  ) {
    final data = ref.watch(mapBuddiesShownProvider).value;
    final picked = ref.watch(mapBuddyPickedProvider);
    if (data == null) return null;
    final site = MapBuddySite.combine([
      for (final id in siteIds) ?data.bySite[id],
    ]);
    if (picked != null) {
      final share = buddyShare(site, picked);
      return share == null
          ? null
          : BuddyRingPart.share(
              share: share,
              color: buddyColour(data, picked),
              band: bands.buddies!,
            );
    }
    final arcs = buddyArcs(site, data.colouredIds);
    return arcs.isEmpty
        ? null
        : BuddyRingPart.split(arcs: arcs, band: bands.buddies!);
  }
}

/// The color of a picked buddy: the one they have in the split ring, or the
/// layer's own for a buddy who has none.
Color buddyColour(MapBuddies data, String buddyId) {
  final index = data.colouredIds.indexOf(buddyId);
  return index < 0 ? MapDataColors.buddies : MapDataColors.categorical[index];
}
