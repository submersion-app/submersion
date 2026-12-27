import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/locale_number_symbols.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/country_flag.dart';

/// Opens a record from a browse list. [ownSiteId] is the diver's site
/// that stands for it, when they have one.
typedef CatalogueRecordOpener =
    void Function(CatalogueBrowseRecord record, String? ownSiteId);

/// A row that opens a group of records: a country or a region, with how
/// many records it holds.
class CatalogueGroupRow extends ConsumerWidget {
  const CatalogueGroupRow({
    super.key,
    required this.label,
    required this.count,
    required this.onTap,
    this.flagCode,
    this.showsFlags = true,
    this.summary,
  });

  final String label;
  final int count;
  final VoidCallback onTap;

  /// The country whose flag leads the row, where the diver shows flags.
  final String? flagCode;

  /// False for rows that are not countries: no room is kept for a flag.
  final bool showsFlags;

  /// A line under the label.
  final String? summary;

  /// As wide as an icon, so a row with no flag lines up with the others.
  static const double _leadingWidth = Spacing.s24;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final flags = showsFlags && ref.watch(FlagSection.sites.switchProvider);
    final flag = flagCode == null
        ? null
        : shownFlagCode(
            ref,
            section: FlagSection.sites,
            country: null,
            code: flagCode,
          );
    return ListTile(
      leading: !flags
          ? null
          : SizedBox(
              width: _leadingWidth,
              child: Center(
                child: flag == null
                    ? Icon(
                        Icons.public,
                        color: theme.colorScheme.onSurfaceVariant,
                      )
                    : CountryFlag(code: flag),
              ),
            ),
      title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: summary == null ? null : Text(summary!),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            localeNumberFormat().format(count),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: Spacing.s8),
          const Icon(Icons.chevron_right),
        ],
      ),
      onTap: onTap,
    );
  }
}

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
