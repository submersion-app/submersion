import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/locale_number_symbols.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_parts.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_record_row.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_catalogue_providers.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_browse_providers.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_catalogue_section.dart';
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

class _Lake extends _Row {
  const _Lake(this.water);
  final LakeWater water;
}

class _Cut extends _Row {
  const _Cut();
}

/// What a search of the whole catalogue found, under a heading per
/// section: dive sites, then wrecks and reefs, then lakes.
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
    // The lakes are in memory, so they are there as soon as the pack is.
    final lakes = !ref.watch(lakeMapOfferedProvider)
        ? const <LakeWater>[]
        : ref.watch(
            lakeCatalogueMatchesProvider((
              words: widget.words,
              language: Localizations.localeOf(context).languageCode,
            )),
          );
    final rows = <_Row>[
      ..._group(CatalogueSection.sites, found.sites, found.sitesCut),
      ..._group(CatalogueSection.wrecks, found.wrecks, found.wrecksCut),
      if (lakes.isNotEmpty) ...[
        _Heading(
          CatalogueSection.lakes,
          lakes.length.clamp(0, kCatalogueSearchGroupCap),
        ),
        for (final water in lakes.take(kCatalogueSearchGroupCap)) _Lake(water),
        if (lakes.length > kCatalogueSearchGroupCap) const _Cut(),
      ],
    ];
    if (rows.isEmpty) {
      // While the bundled catalogue is being imported, nothing found may
      // only mean it is not there yet: the search runs again when it lands.
      // And the results kept on screen are the last ones read, which may
      // be for other words: empty ones say nothing about a search still
      // under way.
      if (read.isLoading || ref.watch(siteCatalogueImportingProvider)) {
        return const Center(child: CircularProgressIndicator());
      }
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
        _Record(:final site) => _recordRow(context, site, owned),
        _Lake(:final water) => LakeCatalogueLakeRow(
          key: ValueKey('lakeCatalogueLake_${water.id}'),
          water: water,
          // Found among the lakes the device knows, and shown as the
          // device knows it: a search asks nothing of the lake pack.
          knownOnly: true,
        ),
        _Cut() => const _CutRow(),
      },
    );
  }

  /// One result's row. Its country is named as the list of countries
  /// names it, in the app's language, not in the catalogue's English.
  Widget _recordRow(
    BuildContext context,
    CatalogueSite site,
    Map<String, String> owned,
  ) {
    final code = site.countryCode?.trim().toUpperCase() ?? '';
    final record = CatalogueBrowseRecord.fromSite(
      site,
      // A code the app has no name for falls back to the catalogue's text,
      // and with none of that to nothing: never to the bare code.
      country: code.isEmpty
          ? null
          : catalogueCountryName(context, code, fallback: site.country ?? ''),
    );
    return CatalogueBrowserRecordRow(
      key: ValueKey('catalogueRecord_${site.id}'),
      record: record,
      isMine: owned.containsKey(site.id),
      selected: site.id == widget.selectedId,
      onTap: () => widget.onOpen(record, owned[site.id]),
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
