import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_attribute_keys.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_browser_routes.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_browser_state.dart';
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

/// Compare's row heights, before the diver's text scale: the label column
/// stays put while the models scroll, so its rows and theirs share fixed
/// heights rather than each sizing to its own text. Two lines of a name or
/// a value fit; longer ones end in an ellipsis.
const double _headerHeight = 76;
const double _rowHeight = 56;

/// One maker's-page link row, as [CatalogueLinkRow] lays it out.
const double _linkHeight = 40;

/// Two to four catalogue models of one type side by side (issue #5301):
/// a row per spec any of them gives, then the maker's pages. The labels
/// stay in place while the models scroll sideways. Values are shown alike;
/// judging them is the diver's.
class CatalogueComparePage extends ConsumerWidget {
  const CatalogueComparePage({super.key, required this.ids});

  final List<String> ids;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final value = ref.watch(equipmentCatalogueProvider);
    final catalogue = value.value ?? EquipmentCatalogue.empty;
    // Each model once, all of the first one's type (an address can name
    // any mix), at most as many as Compare holds.
    final known = [
      for (final id in {...ids}) ?catalogue.byId(id),
    ];
    final records = [
      for (final r in known)
        if (r.type == known.first.type) r,
    ].take(kCatalogueCompareMax).toList();
    final Widget body;
    if (value.isLoading && !value.hasValue) {
      body = const Center(child: CircularProgressIndicator());
    } else if ((value.hasError && !value.hasValue) || catalogue.isEmpty) {
      // A copy that cannot be read is not one without the models; with
      // neither copy read the provider gives an empty catalogue.
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(Spacing.s24),
          child: Text(
            l10n.equipment_catalogueBrowser_unavailable,
            textAlign: TextAlign.center,
          ),
        ),
      );
    } else if (records.length < 2) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(Spacing.s24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.equipment_catalogueCompare_notEnough,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: Spacing.s12),
              OutlinedButton(
                onPressed: () => _leave(context),
                child: Text(l10n.equipment_catalogueModel_browse),
              ),
            ],
          ),
        ),
      );
    } else {
      body = SingleChildScrollView(
        padding: const EdgeInsets.all(Spacing.s16),
        child: _Table(records: records),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(l10n.equipment_catalogueCompare_title)),
      body: body,
    );
  }
}

/// Back to the browser: the page under Compare when there is one.
void _leave(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(kCatalogueBrowserPath);
  }
}

/// One row: its id (the spec key, `header` or `links`), its label, a cell
/// per model, and its height.
typedef _Row = ({String id, Widget label, List<Widget> cells, double height});

class _Table extends ConsumerWidget {
  const _Table({required this.records});

  final List<EquipmentCatalogueRecord> records;

  void _remove(BuildContext context, String id) {
    final rest = [
      for (final r in records)
        if (r.id != id) r.id,
    ];
    if (rest.length < 2) {
      _leave(context);
      return;
    }
    context.replace(catalogueCompareLocation(rest));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final scale = MediaQuery.textScalerOf(context);
    final type = records.first.type;
    final keys = [
      for (final def in catalogueAttributeDefs(type))
        if (records.any((r) => r.attributes.containsKey(def.key))) def.key,
    ];
    final labelStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final valueStyle = theme.textTheme.bodyMedium;
    Widget text(String value, TextStyle? style) =>
        Text(value, style: style, maxLines: 2, overflow: TextOverflow.ellipsis);
    final mostLinks = records
        .map((r) => catalogueWebLinks(l10n, r).length)
        .fold(1, (a, b) => a > b ? a : b);

    final rows = <_Row>[
      (
        id: 'header',
        label: const SizedBox.shrink(),
        height: scale.scale(_headerHeight),
        cells: [
          for (final record in records)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () =>
                        context.push(catalogueRecordLocation(record.id)),
                    child: text(
                      '${record.manufacturer} ${record.model}',
                      theme.textTheme.titleSmall?.copyWith(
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
        ],
      ),
      for (final key in keys)
        (
          id: key,
          label: text(attributeLabel(l10n, key), labelStyle),
          height: scale.scale(_rowHeight),
          cells: [
            for (final record in records)
              text(
                catalogueValueText(l10n, units, record, key) ??
                    l10n.equipment_catalogueCompare_notListed,
                valueStyle,
              ),
          ],
        ),
      (
        id: 'links',
        label: text(l10n.equipment_catalogueModel_links, labelStyle),
        height: scale.scale(Spacing.s16 + _linkHeight * mostLinks),
        cells: [
          for (final record in records)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (label, uri) in catalogueWebLinks(l10n, record))
                  CatalogueLinkRow(label: label, uri: uri, maxLines: 1),
                if (catalogueWebLinks(l10n, record).isEmpty)
                  text(l10n.equipment_catalogueCompare_notListed, valueStyle),
              ],
            ),
        ],
      ),
    ];

    final divider = BoxDecoration(
      border: Border(
        bottom: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
    );
    Widget cell(double width, double height, Widget child) => Container(
      width: width,
      height: height,
      decoration: divider,
      padding: const EdgeInsets.all(Spacing.s8),
      child: child,
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            for (final row in rows)
              KeyedSubtree(
                key: ValueKey('compare-label-${row.id}'),
                child: cell(kCatalogueCompareLabelWidth, row.height, row.label),
              ),
          ],
        ),
        Expanded(
          child: SingleChildScrollView(
            key: const ValueKey('compare-values'),
            scrollDirection: Axis.horizontal,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final row in rows)
                  Row(
                    key: ValueKey('compare-row-${row.id}'),
                    children: [
                      for (final c in row.cells)
                        cell(kCatalogueCompareColumnWidth, row.height, c),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
