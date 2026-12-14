import 'package:flutter/material.dart';

import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The diver's dive sites in the lake, by name; resolves to the one picked,
/// or null when the sheet is dismissed. Sites without a position are left
/// out: the camera has nowhere to fly for them.
Future<DiveSite?> showLakeSiteListSheet(
  BuildContext context,
  List<DiveSite> sites,
) => showModalBottomSheet<DiveSite>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => LakeSiteListSheet(sites: sites),
);

class LakeSiteListSheet extends StatelessWidget {
  const LakeSiteListSheet({super.key, required this.sites});

  final List<DiveSite> sites;

  @override
  Widget build(BuildContext context) {
    final placed = [
      for (final site in sites)
        if (site.location != null) site,
    ]..sort((a, b) => compareTextForSort(a.name, b.name));
    final theme = Theme.of(context);
    return SafeArea(
      child: ConstrainedBox(
        // A lake with many sites scrolls inside the sheet instead of
        // covering the whole map.
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.6,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Spacing.s16,
                0,
                Spacing.s16,
                Spacing.s8,
              ),
              child: Text(
                context.l10n.lakeMap_action_sites,
                style: theme.textTheme.titleMedium,
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: placed.length,
                itemBuilder: (context, i) {
                  final site = placed[i];
                  return ListTile(
                    leading: const Icon(Icons.place_outlined),
                    title: Text(
                      site.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => Navigator.of(context).pop(site),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
