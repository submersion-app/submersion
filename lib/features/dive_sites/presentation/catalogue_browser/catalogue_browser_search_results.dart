import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/locale_number_symbols.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_parts.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_record_row.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// One row of the results: a section's heading, one of its records, or
/// the line saying the section has more.
sealed class _Row {
  const _Row();
}

class _Heading extends _Row {
  const _Heading(this.section, this.count);
  final CatalogueSection section;
  final int count;
}

class _Record extends _Row {
  const _Record(this.site);
  final CatalogueSite site;
}

class _Cut extends _Row {
  const _Cut();
}

/// What a search of the whole catalogue found, under a heading per
/// section: dive sites, then wrecks and reefs.
class CatalogueSearchResults extends ConsumerStatefulWidget {
  const CatalogueSearchResults({
    super.key,
    required this.words,
    required this.onOpen,
    this.selectedId,
  });

  final String words;
  final CatalogueRecordOpener onOpen;

  /// The record a wide window shows beside the list.
  final String? selectedId;

  @override
  ConsumerState<CatalogueSearchResults> createState() =>
      _CatalogueSearchResultsState();
}

class _CatalogueSearchResultsState
    extends ConsumerState<CatalogueSearchResults> {
  /// The last results read, kept on screen while the next are read.
  CatalogueSearchResult? _shown;

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(catalogueSearchProvider(widget.words));
    if (read.hasValue) _shown = read.value;
    final found = _shown;
    if (found == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final rows = <_Row>[
      ..._group(CatalogueSection.sites, found.sites, found.sitesCut),
      ..._group(CatalogueSection.wrecks, found.wrecks, found.wrecksCut),
    ];
    if (rows.isEmpty) {
      return CatalogueBrowserMessage(
        context.l10n.siteCatalogue_noMatch(widget.words),
      );
    }
    final owned = ref.watch(catalogueOwnedRecordsProvider);
    return ListView.builder(
      itemCount: rows.length,
      itemBuilder: (context, index) => switch (rows[index]) {
        _Heading(:final section, :final count) => _HeadingRow(
          section: section,
          count: count,
        ),
        _Record(:final site) => CatalogueBrowserRecordRow(
          key: ValueKey('catalogueRecord_${site.id}'),
          record: CatalogueBrowseRecord.fromSite(site),
          isMine: owned.containsKey(site.id),
          selected: site.id == widget.selectedId,
          onTap: () => widget.onOpen(
            CatalogueBrowseRecord.fromSite(site),
            owned[site.id],
          ),
        ),
        _Cut() => const _CutRow(),
      },
    );
  }

  /// A section's rows, or none when nothing of it matched.
  List<_Row> _group(
    CatalogueSection section,
    List<CatalogueSite> sites,
    bool cut,
  ) => [
    if (sites.isNotEmpty) ...[
      _Heading(section, sites.length),
      for (final site in sites) _Record(site),
      if (cut) const _Cut(),
    ],
  ];
}

class _HeadingRow extends StatelessWidget {
  const _HeadingRow({required this.section, required this.count});

  final CatalogueSection section;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s16,
        Spacing.s16,
        Spacing.s4,
      ),
      child: Semantics(
        header: true,
        child: Text(
          l10n.siteCatalogue_resultsHeading(
            catalogueSectionLabel(l10n, section),
            localeNumberFormat().format(count),
          ),
          style: theme.textTheme.titleSmall,
        ),
      ),
    );
  }
}

class _CutRow extends StatelessWidget {
  const _CutRow();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s4,
        Spacing.s16,
        Spacing.s8,
      ),
      child: Text(
        context.l10n.siteCatalogue_resultsCut(kCatalogueSearchGroupCap),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
