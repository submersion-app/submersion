import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_compare_parts.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_compare_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/site_map_measure_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A label and its compact picker on one line, both in body text like the
/// layers panel's rows.
Widget sitesOptionField(BuildContext context, String label, Widget picker) {
  final textTheme = Theme.of(context).textTheme;
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: Spacing.s4),
    child: Row(
      children: [
        Expanded(flex: 2, child: Text(label, style: textTheme.bodyMedium)),
        const SizedBox(width: Spacing.s8),
        Expanded(flex: 3, child: picker),
      ],
    ),
  );
}

/// The rows a Sites choice needs beyond Size by and Color by: the custom
/// field for Custom field, the gear item for Gear used, and the currency
/// for the money choices when money exists in more than one.
class SitesOptionRows extends ConsumerWidget {
  const SitesOptionRows({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final size = ref.watch(siteMapSizeByProvider);
    final color = ref.watch(siteMapColorByProvider);
    final measure = color is SiteMapColorMeasure ? color.measure : null;
    final category = color is SiteMapColorCategory ? color.category : null;
    final rows = <Widget>[];

    if (color is SiteMapColorCompare) {
      final groups = ref.watch(siteMapCompareGroupsProvider).value ?? const [];
      final current = ref.watch(siteMapCompareGroupProvider)?.id;
      if (groups.isNotEmpty && current != null) {
        rows.add(
          sitesOptionField(
            context,
            l10n.insights_map_option_group,
            _Picker(
              key: const ValueKey('insights_map_compareGroup'),
              value: current,
              options: [
                for (final g in groups) (g.id, mapGroupName(l10n, g.name)),
              ],
              onChanged: (v) =>
                  ref.read(siteMapCompareGroupChoiceProvider.notifier).state =
                      v,
            ),
          ),
        );
      }
    }

    if (category == SiteMapCategory.customField) {
      final keys = ref.watch(siteMapCustomFieldKeysProvider).value ?? const [];
      final current = ref.watch(siteMapCustomFieldKeyProvider).value;
      if (keys.isNotEmpty && current != null) {
        rows.add(
          sitesOptionField(
            context,
            l10n.insights_map_option_field,
            _Picker(
              key: const ValueKey('insights_map_fieldKey'),
              value: current,
              options: [for (final k in keys) (k.key, k.key)],
              onChanged: (v) =>
                  ref.read(siteMapCustomFieldKeyChoiceProvider.notifier).state =
                      v,
            ),
          ),
        );
      }
    }

    if (measure == SiteMapMeasure.gearShare) {
      final items = ref.watch(siteMapGearItemsProvider).value ?? const [];
      final current = ref.watch(siteMapGearItemProvider).value;
      if (items.isNotEmpty && current != null) {
        rows.add(
          sitesOptionField(
            context,
            l10n.insights_map_option_item,
            _Picker(
              key: const ValueKey('insights_map_gearItem'),
              value: current,
              options: [for (final i in items) (i.id, i.name)],
              onChanged: (v) =>
                  ref.read(siteMapGearItemChoiceProvider.notifier).state = v,
            ),
          ),
        );
      }
    }

    // Size by stands aside while two groups are compared.
    if (size == SiteMapSizeBy.money && color is! SiteMapColorCompare ||
        measure == SiteMapMeasure.spentPerDive) {
      final currencies =
          ref.watch(siteMapCurrenciesProvider).value ?? const <String>[];
      final current = ref.watch(siteMapCurrencyProvider).value;
      if (currencies.length > 1 && current != null) {
        rows.add(
          sitesOptionField(
            context,
            l10n.insights_map_option_currency,
            _Picker(
              key: const ValueKey('insights_map_currency'),
              value: current,
              options: [for (final c in currencies) (c, c)],
              onChanged: (v) =>
                  ref.read(siteMapCurrencyChoiceProvider.notifier).state = v,
            ),
          ),
        );
      }
    }

    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

/// A compact dropdown of (value, label) options.
class _Picker extends StatelessWidget {
  const _Picker({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String value;
  final List<(String, String)> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return DropdownButton<String>(
      isExpanded: true,
      isDense: true,
      style: textTheme.bodyMedium,
      value: value,
      items: [
        for (final (v, label) in options)
          DropdownMenuItem(
            value: v,
            child: Text(label, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }
}
