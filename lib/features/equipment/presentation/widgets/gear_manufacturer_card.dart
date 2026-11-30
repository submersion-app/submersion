import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/data/services/gear_item_edit_save_service.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_card_ids.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/features/equipment/presentation/helpers/equipment_web_link_launcher.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/gear_catalogue_review_sheet.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

const _log = LoggerService('GearManufacturerCard');

/// On a linked item's page: the manufacturer's product, manual and support
/// pages, read live from the equipment catalogue record (issue #5118).
/// Nothing is copied into the item, so a corrected link arrives with the
/// next catalogue copy. Hidden when the item is unlinked, its record is not
/// in the catalogue this device holds, the record has no links, or the
/// item's brand and model no longer name it. Brings
/// its own gap, [padding], so it takes no room when hidden.
class GearManufacturerCard extends ConsumerWidget {
  const GearManufacturerCard({
    super.key,
    required this.item,
    this.padding = const EdgeInsets.only(top: Spacing.s24),
    this.frame,
  });

  final EquipmentItem item;

  /// The gap the card brings once it has links to show: on top, as every
  /// card of the gear item page has it since the diver arranges them
  /// (issue #4975).
  final EdgeInsets padding;

  /// Wraps the card itself, inside [padding], and only when it shows: the
  /// page's "Calculated" fade, whose word sits on the card's top edge and
  /// would otherwise float in the gap, or over nothing when the card hides.
  final Widget Function(Widget card)? frame;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = item.catalogueId;
    final catalogue = ref.watch(equipmentCatalogueProvider).value;
    final record = id == null ? null : catalogue?.byId(id);
    if (record == null || record.links.isEmpty) return const SizedBox.shrink();
    // A rename outside the editor (an agent write, an import merge) keeps
    // the link; the pages are shown only while the name still names it.
    if (catalogueIdAfterRename(item, catalogue!) != id) {
      return const SizedBox.shrink();
    }

    final l10n = context.l10n;
    final theme = Theme.of(context);
    // The title says whose pages these are; the line dates them by the
    // sources that gave the links.
    final checked = catalogueSourceSummary(
      record,
      fieldPrefix: 'links.',
    )?.checked;
    final source = checked == null
        ? null
        : l10n.equipment_manufacturer_checked(
            ref.watch(unitFormatterProvider).formatDate(checked),
          );
    final links = <(String, String?)>[
      (l10n.equipment_manufacturer_product, record.links.product),
      (l10n.equipment_manufacturer_manual, record.links.manual),
      (l10n.equipment_manufacturer_support, record.links.support),
    ];
    final card = Card(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.factory_outlined,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: Spacing.s8),
                Expanded(
                  child: Text(
                    l10n.equipment_manufacturer_title,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                PopupMenuButton<void>(
                  key: const ValueKey('gear-manufacturer-menu'),
                  itemBuilder: (_) => [
                    PopupMenuItem<void>(
                      onTap: () => _unlink(
                        ProviderScope.containerOf(context, listen: false),
                        ScaffoldMessenger.maybeOf(context),
                        l10n,
                      ),
                      child: Text(l10n.equipment_manufacturer_unlink),
                    ),
                  ],
                ),
              ],
            ),
            if (source != null)
              Text(
                source,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            const SizedBox(height: Spacing.s8),
            for (final (label, url) in links)
              if (parseWebLink(url) case final uri?)
                _LinkRow(label: label, uri: uri),
          ],
        ),
      ),
    );
    return Padding(padding: padding, child: frame?.call(card) ?? card);
  }

  /// Clears the link through the item's save service, so it is one History
  /// entry like any edit; the values taken from the record stay.
  ///
  /// Through [container] and [messenger], taken before the write: the card
  /// may be gone by the time it finishes (it hides once the link is
  /// cleared). A write that fails says so, and the link stays.
  Future<void> _unlink(
    ProviderContainer container,
    ScaffoldMessengerState? messenger,
    AppLocalizations l10n,
  ) async {
    final service = container.read(gearItemEditSaveServiceProvider);
    try {
      await service.save(
        equipmentId: item.id,
        apply: (stored) => gearCatalogueIdField.write(stored, null),
        changedCardIds: [GearItemCardId.details.name],
      );
    } on Object catch (e) {
      _log.warning('Could not unlink ${item.id} from the catalogue: $e');
      messenger?.showSnackBar(
        SnackBar(content: Text(l10n.equipment_detail_errorMessage(e))),
      );
      return;
    }
    container.invalidate(equipmentItemProvider(item.id));
  }
}

class _LinkRow extends ConsumerWidget {
  const _LinkRow({required this.label, required this.uri});

  final String label;
  final Uri uri;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: () => launchEquipmentWebLink(
        context,
        uri,
        launch: ref.read(equipmentWebLinkLaunchProvider),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Spacing.s8),
        child: Row(
          children: [
            Icon(Icons.open_in_new, size: 18, color: theme.colorScheme.primary),
            const SizedBox(width: Spacing.s12),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
