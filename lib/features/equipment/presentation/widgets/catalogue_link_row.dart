import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/util/web_link.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/presentation/helpers/equipment_web_link_launcher.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// [record]'s maker pages that open, each with its label: product, manual
/// and support, leaving out any the catalogue gives as text that is not a
/// web link.
List<(String, Uri)> catalogueWebLinks(
  AppLocalizations l10n,
  EquipmentCatalogueRecord record,
) => [
  for (final (label, url) in [
    (l10n.equipment_manufacturer_product, record.links.product),
    (l10n.equipment_manufacturer_manual, record.links.manual),
    (l10n.equipment_manufacturer_support, record.links.support),
  ])
    if (parseWebLink(url) case final uri?) (label, uri),
];

/// A maker's page from the equipment catalogue, opened in the browser: the
/// manufacturer card's rows and the catalogue model page's.
class CatalogueLinkRow extends ConsumerWidget {
  const CatalogueLinkRow({
    super.key,
    required this.label,
    required this.uri,
    this.maxLines,
  });

  final String label;
  final Uri uri;

  /// Null wraps the label; Compare, which lays its rows out at a fixed
  /// height, keeps it to one line.
  final int? maxLines;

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
                maxLines: maxLines,
                overflow: maxLines == null ? null : TextOverflow.ellipsis,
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
