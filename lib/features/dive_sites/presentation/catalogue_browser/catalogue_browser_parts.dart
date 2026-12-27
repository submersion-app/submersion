import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/locale_number_symbols.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Opens a record from a browse list. [ownSiteId] is the diver's site
/// that stands for it, when they have one.
typedef CatalogueRecordOpener =
    void Function(CatalogueBrowseRecord record, String? ownSiteId);

/// A line naming the section and how many records are listed.
class CatalogueCountLine extends StatelessWidget {
  const CatalogueCountLine({
    super.key,
    required this.section,
    required this.count,
  });

  final CatalogueSection section;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s8,
        Spacing.s16,
        Spacing.s4,
      ),
      child: Text(
        l10n.siteCatalogue_sectionCount(
          catalogueSectionLabel(l10n, section),
          localeNumberFormat().format(count),
        ),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// A short message in place of a list.
class CatalogueBrowserMessage extends StatelessWidget {
  const CatalogueBrowserMessage(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(Spacing.s24),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}
