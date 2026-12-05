import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/equipment/presentation/helpers/equipment_web_link_launcher.dart';

/// A maker's page from the equipment catalogue, opened in the browser: the
/// manufacturer card's rows and the catalogue model page's.
class CatalogueLinkRow extends ConsumerWidget {
  const CatalogueLinkRow({super.key, required this.label, required this.uri});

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
              // One line: Compare lays its rows out at a fixed height.
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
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
