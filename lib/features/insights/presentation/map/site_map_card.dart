import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_type_label_resolver.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/formatters/site_map_labels.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_map_format_of.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_compare_parts.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/map/open_map_dives.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// How many category values the card lists for a site.
const int _topKeys = 3;

/// The tapped site on the Insights map: its dives, its time underwater and
/// the value behind its color, with a way to its dives and to the site. In
/// the frame every layer's card has, so it scrolls when the map is short.
class SiteMapCard extends ConsumerWidget {
  const SiteMapCard({super.key, required this.site});

  final SiteMapAggregate site;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final format = watchSiteMapFormat(ref, context);
    final colorBy = ref.watch(siteMapColorByProvider);
    final values = site.values;
    final compare = colorBy is SiteMapColorCompare ? values.compare : null;
    if (compare != null) return SiteCompareCard(site: site, counts: compare);

    final facts = <String>[
      l10n.insights_map_card_dives(values.diveCount),
      if (values.runtimeSeconds > 0)
        formatSiteMapSize(
          SiteMapSizeBy.time,
          values.runtimeSeconds.toDouble(),
          format,
        ),
    ];

    final detail = <(String, String)>[];
    switch (colorBy) {
      case SiteMapColorNone() || SiteMapColorCompare():
        break;
      case SiteMapColorMeasure(:final measure):
        final v = values.measure(measure);
        detail.add((
          siteMapMeasureLabel(measure, l10n),
          v == null
              ? siteMapNoValueLabel(colorBy, l10n, currency: format.currency)
              : formatSiteMapMeasure(measure, v, format),
        ));
      case SiteMapColorCategory(:final category):
        final counts =
            ref
                .watch(siteMapCategoryCountsProvider(category))
                .value?[site.siteId] ??
            const <String, int>{};
        final typesById = category == SiteMapCategory.diveType
            ? watchDiveTypesById(ref)
            : null;
        final top = counts.entries.toList()
          ..sort((a, b) {
            final byCount = b.value.compareTo(a.value);
            return byCount != 0 ? byCount : a.key.compareTo(b.key);
          });
        for (final e in top.take(_topKeys)) {
          detail.add((
            siteMapKeyLabel(category, e.key, l10n, units, typesById: typesById),
            '${e.value}',
          ));
        }
    }

    return MapRecordCard(
      cardKey: const ValueKey('site_map_card'),
      titleKey: const ValueKey('site_map_card_title'),
      title: site.name,
      facts: facts,
      body: detail.isEmpty ? null : SiteCardDetail(rows: detail),
      actions: [
        TextButton(
          onPressed: () => context.push('/sites/${site.siteId}'),
          child: Text(l10n.speciesMap_card_openSite),
        ),
        TextButton(
          onPressed: () => openMapDives(
            context,
            ref,
            chart: l10n.insights_category_map_title,
            row: site.name,
            load: (repository, diverId, scope) => repository.getSiteMapDiveIds(
              siteId: site.siteId,
              diverId: diverId,
              filter: scope,
            ),
          ),
          child: Text(l10n.insights_chart_viewDives),
        ),
      ],
    );
  }
}

/// A site card's values, one a line: what each is and its value.
class SiteCardDetail extends StatelessWidget {
  const SiteCardDetail({super.key, required this.rows});

  final List<(String label, String value)> rows;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, (label, value)) in rows.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : Spacing.s4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: textTheme.bodyMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: Spacing.s8),
                Text(value, style: textTheme.labelLarge),
              ],
            ),
          ),
      ],
    );
  }
}
