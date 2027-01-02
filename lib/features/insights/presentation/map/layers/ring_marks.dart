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
