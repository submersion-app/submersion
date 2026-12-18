import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/presentation/formatters/site_map_labels.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Sites layer's two choices: what a bubble's size and its color stand
/// for.
class SitesOptions extends ConsumerWidget {
  const SitesOptions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final size = ref.watch(siteMapSizeByProvider);
    final color = ref.watch(siteMapColorByProvider);

    DropdownMenuItem<SiteMapColorBy> heading(String text) => DropdownMenuItem(
      enabled: false,
      child: Text(text, style: textTheme.labelSmall),
    );

    // A label and its compact picker on one line, both in body text like
    // the panel's rows.
    Widget field(String label, Widget picker) => Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.s4),
      child: Row(
        children: [
          Expanded(flex: 2, child: Text(label, style: textTheme.bodyMedium)),
          const SizedBox(width: Spacing.s8),
          Expanded(flex: 3, child: picker),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        0,
        Spacing.s16,
        Spacing.s4,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          field(
            l10n.insights_map_sizeBy,
            DropdownButton<SiteMapSizeBy>(
              key: const ValueKey('insights_map_sizeBy'),
              isExpanded: true,
              isDense: true,
              style: textTheme.bodyMedium,
              value: size,
              items: [
                for (final s in SiteMapSizeBy.values)
                  DropdownMenuItem(
                    value: s,
                    child: Text(siteMapSizeByLabel(s, l10n)),
                  ),
              ],
              onChanged: (s) {
                if (s == null) return;
                ref.read(siteMapSizeByProvider.notifier).state = s;
              },
            ),
          ),
          field(
            l10n.insights_map_colorBy,
            DropdownButton<SiteMapColorBy>(
              key: const ValueKey('insights_map_colorBy'),
              isExpanded: true,
              isDense: true,
              style: textTheme.bodyMedium,
              value: color,
              items: [
                DropdownMenuItem(
                  value: const SiteMapColorNone(),
                  child: Text(l10n.insights_map_color_none),
                ),
                heading(l10n.insights_map_color_measures),
                for (final m in SiteMapMeasure.values)
                  DropdownMenuItem(
                    value: SiteMapColorMeasure(m),
                    child: Text(siteMapMeasureLabel(m, l10n)),
                  ),
                heading(l10n.insights_map_color_categories),
                for (final c in SiteMapCategory.values)
                  DropdownMenuItem(
                    value: SiteMapColorCategory(c),
                    child: Text(siteMapCategoryLabel(c, l10n)),
                  ),
              ],
              onChanged: (c) {
                if (c == null) return;
                ref.read(siteMapColorByProvider.notifier).state = c;
              },
            ),
          ),
        ],
      ),
    );
  }
}
