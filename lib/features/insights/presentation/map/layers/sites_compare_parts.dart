import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/domain/map/map_compare.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/map/open_map_dives.dart';
import 'package:submersion/features/insights/presentation/map/site_map_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_compare_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// What the Sites layer says while it compares two groups (issue #6431):
/// its legend's rows and notes, and the card of a site.

/// A group's [name], or All dives.
String mapGroupName(AppLocalizations l10n, String? name) =>
    name ?? l10n.insights_filterBar_allDives;

/// What the map's own group is called, as the group menu calls it.
String mapFirstGroupName(WidgetRef ref, AppLocalizations l10n) {
  final first = ref.watch(mapFirstGroupProvider);
  return first.id == null
      ? l10n.insights_filterBar_customFilter
      : mapGroupName(l10n, first.name);
}

/// The legend's rows, from mostly the first group to mostly the second; one
/// saying so with no group to compare with.
List<(Color, String)> siteCompareRows(WidgetRef ref, AppLocalizations l10n) {
  final second = ref.watch(siteMapCompareGroupProvider);
  if (second == null) {
    return [(MapDataColors.noData, l10n.insights_map_compare_noGroup)];
  }
  final a = mapFirstGroupName(ref, l10n);
  final b = mapGroupName(l10n, second.name);
  const colors = MapDataColors.diverging;
  return [
    (colors[0], l10n.insights_map_compare_mostly(a)),
    (colors[1], l10n.insights_map_compare_more(a)),
    (colors[2], l10n.insights_map_compare_even),
    (colors[3], l10n.insights_map_compare_more(b)),
    (colors[4], l10n.insights_map_compare_mostly(b)),
  ];
}

/// What the colors cannot say: dives counted for both groups, the second
/// group's dives the map cannot draw, and that the other layers compare
/// nothing.
class SiteCompareNotes extends ConsumerWidget {
  const SiteCompareNotes({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final second = ref.watch(siteMapCompareGroupProvider);
    if (second == null) return const SizedBox.shrink();
    final rows =
        ref.watch(siteMapCompareProvider(MapReadScope.shown)).value ??
        const <SiteCompareRow>[];
    final both = rows.fold(0, (sum, r) => sum + r.counts.both);
    final offMap = ref.watch(siteMapCompareOffMapProvider);
    final others = ref.watch(
      enabledInsightsMapLayersProvider.select((on) => on.length > 1),
    );
    final notes = [
      if (both > 0) l10n.insights_map_compare_both(both),
      if (offMap > 0)
        l10n.insights_map_compare_offMap(
          offMap,
          mapGroupName(l10n, second.name),
        ),
      if (others)
        l10n.insights_map_compare_onlySites(mapFirstGroupName(ref, l10n)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final note in notes)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.s4),
            child: Text(
              note,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

/// A site's card while two groups are compared: each group's dives there,
/// and a way to each group's.
class SiteCompareCard extends ConsumerWidget {
  const SiteCompareCard({super.key, required this.site, required this.counts});

  final SiteMapAggregate site;
  final SiteCompareCounts counts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final first = mapFirstGroupName(ref, l10n);
    final second = mapGroupName(
      l10n,
      ref.watch(siteMapCompareGroupProvider)?.name,
    );

    Widget view(
      String key,
      String group, {
      required bool ofSecond,
    }) => TextButton(
      key: ValueKey(key),
      onPressed: () => openMapDives(
        context,
        ref,
        chart: l10n.insights_category_map_title,
        row: l10n.insights_map_semantics_mark(site.name, group),
        load: (repository, diverId, scope) => repository.getSiteMapDiveIds(
          siteId: site.siteId,
          diverId: diverId,
          filter: ofSecond
              ? ref.read(siteMapCompareFilterProvider(MapReadScope.shown)) ??
                    scope
              : scope,
        ),
      ),
      child: Text(
        l10n.insights_map_card_labelValue(l10n.insights_chart_viewDives, group),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );

    return MapRecordCard(
      cardKey: const ValueKey('site_map_card'),
      titleKey: const ValueKey('site_map_card_title'),
      title: site.name,
      facts: [if (counts.both > 0) l10n.insights_map_compare_both(counts.both)],
      body: SiteCardDetail(
        rows: [
          (first, l10n.insights_map_card_dives(counts.first)),
          (second, l10n.insights_map_card_dives(counts.second)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => context.push('/sites/${site.siteId}'),
          child: Text(l10n.speciesMap_card_openSite),
        ),
        // A group with no dive here has none to show.
        if (counts.first > 0)
          view('insights_map_compare_first', first, ofSecond: false),
        if (counts.second > 0)
          view('insights_map_compare_second', second, ofSecond: true),
      ],
    );
  }
}
