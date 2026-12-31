import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_similarity.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_browser_routes.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_model_page.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_model_sections.dart';
import 'package:submersion/features/equipment/presentation/helpers/catalogue_suggestion_actions.dart';
import 'package:submersion/features/equipment/presentation/providers/catalogue_gear_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The widest the model page lays its content out; on a wide window it is
/// centred at this width, as a built-in site's page is.
const double kCatalogueModelMaxWidth = 720;

/// The new-item address for [record], in the diver's gear or, with
/// [wanted], on their wishlist.
String catalogueNewItemLocation(
  EquipmentCatalogueRecord record, {
  bool wanted = false,
}) => Uri(
  path: '/equipment/new',
  queryParameters: {
    'type': record.type.name,
    'catalogue': record.id,
    if (wanted) 'status': 'wanted',
  },
).toString();

/// What the catalogue holds for one model (issue #5301): its specs in the
/// diver's units, other names, the maker's pages, its sources, the
/// diver's own items of the model, and the closest models of its type.
///
/// With [onPick], the gear editor's picker: "Use this model" in place of
/// adding the model. [onOpenRecord] opens a similar model; by default its
/// own page is pushed.
class CatalogueModelView extends ConsumerWidget {
  const CatalogueModelView({
    super.key,
    required this.recordId,
    this.onPick,
    this.onOpenRecord,
  });

  final String recordId;
  final ValueChanged<EquipmentCatalogueRecord>? onPick;
  final ValueChanged<EquipmentCatalogueRecord>? onOpenRecord;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final catalogue =
        ref.watch(equipmentCatalogueProvider).value ?? EquipmentCatalogue.empty;
    final record = catalogue.byId(recordId);
    if (record == null) {
      // In the picker, back to the list: going to the browser's address
      // would close the gear editor under it.
      return CatalogueModelNotFound(
        onBack: this.onPick == null ? null : () => Navigator.of(context).pop(),
      );
    }
    final items = ref.watch(catalogueGearByRecordProvider).value?[record.id];
    final similar = similarCatalogueRecords(catalogue, record);
    final aliases = [...record.aliases, ...record.manufacturerAliases];
    final onPick = this.onPick;

    final sections = <Widget>[
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(record.model, style: theme.textTheme.headlineSmall),
          Text(
            l10n.equipment_catalogueModel_makerAndType(
              record.manufacturer,
              record.type.localizedName(l10n),
            ),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      if (items != null && items.isNotEmpty)
        CatalogueInYourGear(
          items: items,
          // Not while picking: the gear editor waits under the picker.
          onOpen: onPick != null
              ? null
              : (item) => context.push('/equipment/${item.id}'),
        ),
      CatalogueSpecs(record: record),
      if (aliases.isNotEmpty)
        CatalogueModelSection(
          title: l10n.equipment_catalogueModel_aliases,
          children: [Text(aliases.join(', '))],
        ),
      if (CatalogueMakerLinks.hasContent(l10n, record))
        CatalogueMakerLinks(record: record),
      if (record.sources.isNotEmpty) CatalogueSources(record: record),
      if (similar.isNotEmpty)
        CatalogueSimilar(
          records: similar,
          onOpen: (other) =>
              (onOpenRecord ?? (r) => _openOther(context, r))(other),
        ),
      Wrap(
        spacing: Spacing.s8,
        runSpacing: Spacing.s8,
        children: [
          if (onPick != null)
            FilledButton.icon(
              key: const ValueKey('catalogue-use-model'),
              icon: const Icon(Icons.check),
              label: Text(l10n.equipment_catalogueModel_useThisModel),
              onPressed: () => onPick(record),
            )
          else if (offersLogbookChanges) ...[
            FilledButton.icon(
              key: const ValueKey('catalogue-add-gear'),
              icon: const Icon(Icons.add),
              label: Text(l10n.equipment_catalogueModel_addToGear),
              onPressed: () => context.push(catalogueNewItemLocation(record)),
            ),
            OutlinedButton.icon(
              key: const ValueKey('catalogue-add-wanted'),
              icon: const Icon(Icons.star_border),
              label: Text(l10n.equipment_catalogueModel_addToWanted),
              onPressed: () =>
                  context.push(catalogueNewItemLocation(record, wanted: true)),
            ),
          ],
          TextButton.icon(
            key: const ValueKey('catalogue-suggest-correction'),
            icon: const Icon(Icons.edit_note),
            label: Text(l10n.equipment_catalogueModel_suggestCorrection),
            onPressed: () => suggestCatalogueCorrection(context, ref, record),
          ),
        ],
      ),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(Spacing.s16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: kCatalogueModelMaxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (index, section) in sections.indexed) ...[
                if (index > 0) const SizedBox(height: Spacing.s24),
                section,
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Another model's page, over this one: pushed with the same pick, in
  /// pick mode, or by its address otherwise.
  void _openOther(BuildContext context, EquipmentCatalogueRecord other) {
    final onPick = this.onPick;
    if (onPick != null) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              CatalogueModelPage(recordId: other.id, onPick: onPick),
        ),
      );
      return;
    }
    context.push(catalogueRecordLocation(other.id));
  }
}

/// A model id this device's catalogue lacks: an old link, or a record a
/// newer copy removed.
class CatalogueModelNotFound extends StatelessWidget {
  const CatalogueModelNotFound({super.key, this.onBack});

  /// Leaves the page; by default the browser's address is opened.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.equipment_catalogueModel_notFound,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: Spacing.s12),
            OutlinedButton(
              onPressed: onBack ?? () => context.go(kCatalogueBrowserPath),
              child: Text(l10n.equipment_catalogueModel_browse),
            ),
          ],
        ),
      ),
    );
  }
}
