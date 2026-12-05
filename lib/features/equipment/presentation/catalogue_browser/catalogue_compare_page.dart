import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/util/web_link.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_attribute_keys.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_browser_routes.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_value_text.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_l10n.dart';
import 'package:submersion/features/equipment/presentation/widgets/catalogue_link_row.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// How wide Compare draws its label column: room for the longest spec
/// labels ("Scrubber duration") on two lines.
const double kCatalogueCompareLabelWidth = 140;

/// How wide Compare draws each model's column: a maker and model on two
/// lines, and a value with its unit on one.
const double kCatalogueCompareColumnWidth = 180;

/// Two to four catalogue models of one type side by side (issue #5301):
/// a row per spec any of them gives, then the maker's pages. Values are
/// shown alike; judging them is the diver's.
class CatalogueComparePage extends ConsumerWidget {
  const CatalogueComparePage({super.key, required this.ids});

  final List<String> ids;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final catalogue =
        ref.watch(equipmentCatalogueProvider).value ?? EquipmentCatalogue.empty;
    final records = [
      for (final id in ids)
        if (catalogue.byId(id) case final record?) record,
    ];
    return Scaffold(
      appBar: AppBar(title: Text(l10n.equipment_catalogueCompare_title)),
      body: records.length < 2
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(Spacing.s24),
                child: Text(
                  l10n.equipment_catalogueCompare_notEnough,
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(Spacing.s16),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: _Table(records: records),
              ),
            ),
    );
  }
}

class _Table extends ConsumerWidget {
  const _Table({required this.records});

  final List<EquipmentCatalogueRecord> records;

  void _remove(BuildContext context, String id) {
    final rest = [
      for (final r in records)
        if (r.id != id) r.id,
    ];
    if (rest.length < 2) {
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(kCatalogueBrowserPath);
      }
      return;
    }
    context.replace(catalogueCompareLocation(rest));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final type = records.first.type;
    final keys = [
      for (final def in catalogueAttributeDefs(type))
        if (records.any((r) => r.attributes.containsKey(def.key))) def.key,
    ];
    final labelStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final valueStyle = theme.textTheme.bodyMedium;
    final divider = BorderSide(color: theme.colorScheme.outlineVariant);

    // Fixed column widths, so each row lines up with the others; a row is
    // as tall as its tallest cell.
    Widget row(Key key, Widget label, List<Widget> cells) => DecoratedBox(
      key: key,
      decoration: BoxDecoration(border: Border(bottom: divider)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: kCatalogueCompareLabelWidth,
            child: Padding(
              padding: const EdgeInsets.all(Spacing.s8),
              child: label,
            ),
          ),
          for (final cell in cells)
            SizedBox(
              width: kCatalogueCompareColumnWidth,
              child: Padding(
                padding: const EdgeInsets.all(Spacing.s8),
                child: cell,
              ),
            ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row(const ValueKey('compare-row-header'), const SizedBox.shrink(), [
          for (final record in records)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () =>
                        context.push(catalogueRecordLocation(record.id)),
                    child: Text(
                      '${record.manufacturer} ${record.model}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  key: ValueKey('compare-remove-${record.id}'),
                  icon: const Icon(Icons.close),
                  tooltip: l10n.equipment_catalogueCompare_remove(
                    '${record.manufacturer} ${record.model}',
                  ),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _remove(context, record.id),
                ),
              ],
            ),
        ]),
        for (final key in keys)
          row(
            ValueKey('compare-row-$key'),
            Text(attributeLabel(l10n, key), style: labelStyle),
            [
              for (final record in records)
                Text(
                  catalogueValueText(l10n, units, record, key) ??
                      l10n.equipment_catalogueCompare_notListed,
                  style: valueStyle,
                ),
            ],
          ),
        row(
          const ValueKey('compare-row-links'),
          Text(l10n.equipment_catalogueModel_links, style: labelStyle),
          [
            for (final record in records)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (label, url) in [
                    (l10n.equipment_manufacturer_product, record.links.product),
                    (l10n.equipment_manufacturer_manual, record.links.manual),
                    (l10n.equipment_manufacturer_support, record.links.support),
                  ])
                    if (parseWebLink(url) case final uri?)
                      CatalogueLinkRow(label: label, uri: uri),
                  if (record.links.isEmpty)
                    Text(
                      l10n.equipment_catalogueCompare_notListed,
                      style: valueStyle,
                    ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}
