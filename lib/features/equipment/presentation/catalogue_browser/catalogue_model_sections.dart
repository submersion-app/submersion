import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/util/web_link.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_attribute_keys.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_record_row.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_value_text.dart';
import 'package:submersion/features/equipment/presentation/helpers/catalogue_suggestion_actions.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_l10n.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/equipment/presentation/widgets/catalogue_link_row.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A titled block of the model page.
class CatalogueModelSection extends StatelessWidget {
  const CatalogueModelSection({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: Spacing.s8),
      ...children,
    ],
  );
}

/// The diver's items linked to the model, each opening its own page:
/// one named in a line, several counted with each listed under it.
class CatalogueInYourGear extends StatelessWidget {
  const CatalogueInYourGear({
    super.key,
    required this.items,
    required this.onOpen,
  });

  final List<EquipmentItem> items;

  /// Null leaves the items as plain lines.
  final ValueChanged<EquipmentItem>? onOpen;

  String _name(AppLocalizations l10n, EquipmentItem item) =>
      item.status == EquipmentStatus.active
      ? item.name
      : l10n.equipment_catalogueModel_itemWithStatus(
          item.name,
          item.status.localizedName(l10n),
        );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    Widget row(String text, EquipmentItem item, {bool bold = false}) => InkWell(
      onTap: onOpen == null ? null : () => onOpen!(item),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Spacing.s4),
        child: Row(
          children: [
            Icon(
              Icons.inventory_2_outlined,
              size: 18,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: Spacing.s8),
            Expanded(
              child: Text(
                text,
                style:
                    (bold
                            ? theme.textTheme.titleSmall
                            : theme.textTheme.bodyMedium)
                        ?.copyWith(color: theme.colorScheme.primary),
              ),
            ),
          ],
        ),
      ),
    );
    if (items.length == 1) {
      final item = items.single;
      return row(
        l10n.equipment_catalogueModel_inYourGearOne(_name(l10n, item)),
        item,
        bold: true,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.equipment_catalogueModel_inYourGearMany(items.length),
          style: theme.textTheme.titleSmall,
        ),
        for (final item in items) row(_name(l10n, item), item),
      ],
    );
  }
}

/// Every spec the record gives, label and value, in the catalogue's order.
class CatalogueSpecs extends ConsumerWidget {
  const CatalogueSpecs({super.key, required this.record});

  final EquipmentCatalogueRecord record;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final rows = [
      for (final def in catalogueAttributeDefs(record.type))
        if (catalogueValueText(l10n, units, record, def.key) case final v?)
          (attributeLabel(l10n, def.key), v),
    ];
    return CatalogueModelSection(
      title: l10n.equipment_catalogueModel_specs,
      children: rows.isEmpty
          ? [
              Text(l10n.equipment_catalogueModel_noSpecs),
              // The way to add one, beside the message (spec).
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const ValueKey('catalogue-specs-suggest'),
                  icon: const Icon(Icons.edit_note),
                  label: Text(l10n.equipment_catalogueModel_suggestCorrection),
                  onPressed: () =>
                      suggestCatalogueCorrection(context, ref, record),
                ),
              ),
            ]
          : [
              for (final (label, value) in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Spacing.s4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: Spacing.s12),
                      Flexible(child: Text(value, textAlign: TextAlign.end)),
                    ],
                  ),
                ),
            ],
    );
  }
}

/// The maker's product, manual and support pages.
class CatalogueMakerLinks extends StatelessWidget {
  const CatalogueMakerLinks({super.key, required this.record});

  final EquipmentCatalogueRecord record;

  /// Whether any of [record]'s pages opens: text that is not a web link
  /// gets no row, so it gets no heading either.
  static bool hasContent(AppLocalizations l10n, EquipmentCatalogueRecord r) =>
      catalogueWebLinks(l10n, r).isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return CatalogueModelSection(
      title: l10n.equipment_catalogueModel_links,
      children: [
        for (final (label, uri) in catalogueWebLinks(l10n, record))
          CatalogueLinkRow(label: label, uri: uri),
      ],
    );
  }
}

/// Each source: who published it and when it was read, the fields it
/// gives, and its page when it is on the web.
class CatalogueSources extends ConsumerWidget {
  const CatalogueSources({super.key, required this.record});

  final EquipmentCatalogueRecord record;

  static String _publisher(AppLocalizations l10n, CataloguePublisher p) =>
      switch (p) {
        CataloguePublisher.manufacturer =>
          l10n.equipment_catalogue_publisher_manufacturer,
        CataloguePublisher.libdivecomputer =>
          l10n.equipment_catalogue_publisher_libdivecomputer,
        CataloguePublisher.thirdParty =>
          l10n.equipment_catalogue_publisher_thirdParty,
      };

  static String _field(AppLocalizations l10n, String field) => switch (field) {
    'manufacturer' => l10n.equipment_catalogueBrowser_makerLabel,
    'model' => l10n.equipment_edit_modelLabel,
    'equipmentType' => l10n.equipment_catalogueBrowser_typeLabel,
    'links.product' => l10n.equipment_manufacturer_product,
    'links.manual' => l10n.equipment_manufacturer_manual,
    'links.support' => l10n.equipment_manufacturer_support,
    _ when field.startsWith('attributes.') => attributeLabel(
      l10n,
      field.substring('attributes.'.length),
    ),
    _ => field,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    return CatalogueModelSection(
      title: l10n.equipment_catalogueModel_sources,
      children: [
        for (final source in record.sources)
          Padding(
            padding: const EdgeInsets.only(bottom: Spacing.s8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  source.checked == null
                      ? l10n.equipment_catalogueModel_sourceUndated(
                          _publisher(l10n, source.publisher),
                        )
                      : l10n.equipment_catalogue_sheetSource(
                          _publisher(l10n, source.publisher),
                          units.formatDate(source.checked!),
                        ),
                ),
                if (source.fields.isNotEmpty)
                  Text(
                    l10n.equipment_catalogueModel_sourceFields(
                      [
                        for (final f in source.fields) _field(l10n, f),
                      ].join(', '),
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                if (parseWebLink(source.url) case final uri?)
                  CatalogueLinkRow(
                    label: l10n.equipment_catalogueModel_sourcePage,
                    uri: uri,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The closest models of the type, each opening its own page.
class CatalogueSimilar extends StatelessWidget {
  const CatalogueSimilar({
    super.key,
    required this.records,
    required this.onOpen,
  });

  final List<EquipmentCatalogueRecord> records;
  final ValueChanged<EquipmentCatalogueRecord> onOpen;

  @override
  Widget build(BuildContext context) => CatalogueModelSection(
    title: context.l10n.equipment_catalogueModel_similar,
    children: [
      for (final record in records)
        CatalogueRecordRow(
          key: ValueKey('catalogue-similar-${record.id}'),
          record: record,
          onTap: () => onOpen(record),
        ),
    ],
  );
}
