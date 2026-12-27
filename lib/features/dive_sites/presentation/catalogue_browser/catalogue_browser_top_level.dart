import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/locale_number_symbols.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_address.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_catalogue_providers.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/country_flag.dart';

/// The browser's top level: the search field, the sections, and the
/// countries of the chosen section.
class CatalogueBrowserTopLevel extends ConsumerWidget {
  const CatalogueBrowserTopLevel({super.key, required this.address});

  final SiteCatalogueAddress address;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = catalogueShownSection(ref, address);
    final kind = section.kind;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s16,
            Spacing.s8,
            Spacing.s16,
            Spacing.s8,
          ),
          child: TextField(
            key: const ValueKey('catalogueSearch'),
            decoration: InputDecoration(
              hintText: context.l10n.siteCatalogue_searchHint,
              prefixIcon: const Icon(Icons.search),
            ),
          ),
        ),
        CatalogueSectionChips(address: address, selected: section),
        Expanded(
          child: kind == null
              ? const SizedBox.shrink()
              : CatalogueCountryList(address: address, kind: kind),
        ),
      ],
    );
  }
}

/// One chip per section with how many records it holds. Choosing one puts
/// that section in this page's place: back leaves the browser, it does not
/// walk the sections backwards.
class CatalogueSectionChips extends ConsumerWidget {
  const CatalogueSectionChips({
    super.key,
    required this.address,
    required this.selected,
  });

  final SiteCatalogueAddress address;
  final CatalogueSection selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final sections = [
      CatalogueSection.sites,
      CatalogueSection.wrecks,
      if (ref.watch(lakeMapUsableProvider)) CatalogueSection.lakes,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
      child: Wrap(
        spacing: Spacing.s8,
        children: [
          for (final section in sections)
            ChoiceChip(
              key: ValueKey('catalogueSection_${section.name}'),
              label: Text(
                _label(
                  ref,
                  l10n.siteCatalogue_sectionCount,
                  section,
                  catalogueSectionLabel(l10n, section),
                ),
              ),
              selected: section == selected,
              onSelected: (_) {
                if (section == selected) return;
                context.replace(
                  SiteCatalogueAddress(section: section).location,
                );
              },
            ),
        ],
      ),
    );
  }

  /// The section's name, with its count once that is known.
  String _label(
    WidgetRef ref,
    String Function(String label, String count) withCount,
    CatalogueSection section,
    String name,
  ) {
    final kind = section.kind;
    final count = kind == null
        ? null
        : ref.watch(catalogueSectionCountProvider(kind)).value;
    return count == null
        ? name
        : withCount(name, localeNumberFormat().format(count));
  }
}

/// The countries holding records of [kind], by name, each opening over
/// this page.
class CatalogueCountryList extends ConsumerWidget {
  const CatalogueCountryList({
    super.key,
    required this.address,
    required this.kind,
  });

  final SiteCatalogueAddress address;
  final CatalogueKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(catalogueCountriesProvider(kind));
    final countries = read.value ?? const <CatalogueCountryCount>[];
    // An empty list while the bundled catalogue is being imported may only
    // not be there yet.
    final waiting =
        countries.isEmpty &&
        (read.isLoading || ref.watch(siteCatalogueImportingProvider));
    if (waiting) return const Center(child: CircularProgressIndicator());

    final byName = catalogueCountriesByName(context, countries);
    return ListView.builder(
      itemCount: byName.length,
      itemBuilder: (context, index) {
        final country = byName[index];
        return CatalogueGroupRow(
          key: ValueKey('catalogueCountry_${country.code}'),
          flagCode: country.code == kCatalogueOther ? null : country.code,
          label: catalogueCountryLabel(context, country),
          count: country.count,
          onTap: () => context.push(
            SiteCatalogueAddress(
              section: address.section,
              country: country.code,
            ).location,
          ),
        );
      },
    );
  }
}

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
