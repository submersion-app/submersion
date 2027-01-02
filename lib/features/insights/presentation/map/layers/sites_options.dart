import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/presentation/formatters/site_map_labels.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_option_rows.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_compare_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/site_map_measure_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Sites layer's choices: what a bubble's size and its color stand for,
/// and the field, gear item or currency a choice reads.
///
/// A choice with nothing on the map to show (no custom fields, no gear, no
/// money logged) is listed disabled with the reason, rather than opening an
/// empty picker. While those lists load, the choices stay enabled.
class SitesOptions extends ConsumerWidget {
  const SitesOptions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final size = ref.watch(siteMapSizeByProvider);
    final color = ref.watch(siteMapColorByProvider);

    bool empty(AsyncValue<List<Object?>> list) => list.value?.isEmpty ?? false;
    final noGear = empty(ref.watch(siteMapGearItemsProvider));
    final noFields = empty(ref.watch(siteMapCustomFieldKeysProvider));
    final noGroups = empty(ref.watch(siteMapCompareGroupsProvider));
    final comparing = color is SiteMapColorCompare;
    // An existence check, not the money itself: the options panel is open
    // on every desktop map, whatever the diver colors by.
    final noMoney = ref.watch(siteMapHasMoneyProvider).value == false;

    String? sizeReason(SiteMapSizeBy s) => s == SiteMapSizeBy.money && noMoney
        ? l10n.insights_map_reason_noCosts
        : null;
    String? colorReason(SiteMapColorBy c) => switch (c) {
      SiteMapColorMeasure(measure: SiteMapMeasure.gearShare) when noGear =>
        l10n.insights_map_reason_noGear,
      SiteMapColorMeasure(measure: SiteMapMeasure.spentPerDive) when noMoney =>
        l10n.insights_map_reason_noCosts,
      SiteMapColorCategory(category: SiteMapCategory.customField)
          when noFields =>
        l10n.insights_map_reason_noFields,
      SiteMapColorCompare() when noGroups => l10n.insights_map_reason_noGroup,
      _ => null,
    };

    final sizes = [
      for (final s in SiteMapSizeBy.values) (s, siteMapSizeByLabel(s, l10n)),
    ];
    final colors = <(SiteMapColorBy?, String)>[
      (const SiteMapColorNone(), l10n.insights_map_color_none),
      (null, l10n.insights_map_color_measures),
      for (final m in SiteMapMeasure.values)
        (SiteMapColorMeasure(m), siteMapMeasureLabel(m, l10n)),
      (null, l10n.insights_map_color_categories),
      for (final c in SiteMapCategory.values)
        (SiteMapColorCategory(c), siteMapCategoryLabel(c, l10n)),
      (null, l10n.insights_map_color_compareHeading),
      (const SiteMapColorCompare(), l10n.insights_map_color_compare),
    ];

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
          sitesOptionField(
            context,
            l10n.insights_map_sizeBy,
            DropdownButton<SiteMapSizeBy>(
              key: const ValueKey('insights_map_sizeBy'),
              isExpanded: true,
              isDense: true,
              // Entries size to their content: a disabled one carries its
              // reason on a second line.
              itemHeight: null,
              style: textTheme.bodyMedium,
              // Two groups compared are sized by the dives of either, so the
              // choice waits, shown as what the bubbles are, until then.
              value: comparing ? null : size,
              disabledHint: _closed(l10n.insights_map_size_eitherGroup),
              selectedItemBuilder: (context) => [
                for (final (_, label) in sizes) _closed(label),
              ],
              items: [
                for (final (s, label) in sizes)
                  _item(s, label, sizeReason(s), theme),
              ],
              onChanged: comparing
                  ? null
                  : (s) {
                      if (s == null) return;
                      ref.read(siteMapSizeByProvider.notifier).state = s;
                    },
            ),
          ),
          sitesOptionField(
            context,
            l10n.insights_map_colorBy,
            DropdownButton<SiteMapColorBy>(
              key: const ValueKey('insights_map_colorBy'),
              isExpanded: true,
              isDense: true,
              // Entries size to their content: a disabled one carries its
              // reason on a second line.
              itemHeight: null,
              style: textTheme.bodyMedium,
              value: color,
              selectedItemBuilder: (context) => [
                for (final (_, label) in colors) _closed(label),
              ],
              items: [
                for (final (c, label) in colors)
                  c == null
                      ? DropdownMenuItem<SiteMapColorBy>(
                          enabled: false,
                          child: Text(label, style: textTheme.labelSmall),
                        )
                      : _item(c, label, colorReason(c), theme),
              ],
              onChanged: (c) {
                if (c == null) return;
                ref.read(siteMapColorByProvider.notifier).state = c;
              },
            ),
          ),
          const SitesOptionRows(),
        ],
      ),
    );
  }

  /// The closed button's face: the label alone, never a reason line.
  static Widget _closed(String label) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
  );

  /// A menu entry, disabled with [reason] under its label when it has one.
  static DropdownMenuItem<T> _item<T>(
    T value,
    String label,
    String? reason,
    ThemeData theme,
  ) {
    if (reason == null) {
      return DropdownMenuItem(value: value, child: Text(label));
    }
    return DropdownMenuItem(
      value: value,
      enabled: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label),
          Text(
            reason,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
