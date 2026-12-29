import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/locale_number_symbols.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_parts.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_search_results.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_address.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_catalogue_providers.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_browse_providers.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_catalogue_section.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/group_count_row.dart';

/// How long the diver must stop typing before the catalogue is searched.
const _typingPause = Duration(milliseconds: 250);

/// The browser's top level: the search field, the sections, and the
/// countries of the chosen section. Words in the field search every
/// section, and their results take the place of the sections.
class CatalogueBrowserTopLevel extends ConsumerStatefulWidget {
  const CatalogueBrowserTopLevel({
    super.key,
    required this.address,
    required this.onOpen,
    this.selectedId,
  });

  final SiteCatalogueAddress address;
  final CatalogueRecordOpener onOpen;

  /// The record a wide window shows beside the list.
  final String? selectedId;

  @override
  ConsumerState<CatalogueBrowserTopLevel> createState() =>
      _CatalogueBrowserTopLevelState();
}

class _CatalogueBrowserTopLevelState
    extends ConsumerState<CatalogueBrowserTopLevel> {
  late final _search = TextEditingController(text: widget.address.words);
  Timer? _pause;

  /// The words searched for: what was typed, once typing stops.
  late String _words = widget.address.words.trim();

  @override
  void dispose() {
    _pause?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _typed(String text) {
    _pause?.cancel();
    // The clear button appears and goes with the text.
    setState(() {});
    _pause = Timer(_typingPause, () {
      if (mounted) setState(() => _words = text.trim());
    });
  }

  void _clear() {
    _pause?.cancel();
    _search.clear();
    setState(() => _words = '');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final address = widget.address;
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
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: l10n.siteCatalogue_searchHint,
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      key: const ValueKey('catalogueSearchClear'),
                      icon: const Icon(Icons.clear),
                      tooltip: l10n.diveLog_listPage_tooltip_clearSearch,
                      onPressed: _clear,
                    ),
            ),
            onChanged: _typed,
          ),
        ),
        if (_words.isNotEmpty)
          Expanded(
            child: CatalogueSearchResults(
              words: _words,
              onOpen: widget.onOpen,
              selectedId: widget.selectedId,
            ),
          )
        else ...[
          CatalogueSectionChips(selected: section),
          Expanded(
            child: kind == null
                ? LakeCatalogueCountries(
                    onCountry: (code) => context.push(
                      SiteCatalogueAddress(
                        section: CatalogueSection.lakes,
                        country: code,
                      ).location,
                    ),
                  )
                : CatalogueCountryList(section: section, kind: kind),
          ),
        ],
      ],
    );
  }
}

/// One chip per section with how many records it holds. Choosing one puts
/// that section in this page's place: back leaves the browser, it does not
/// walk the sections backwards.
class CatalogueSectionChips extends ConsumerWidget {
  const CatalogueSectionChips({super.key, required this.selected});

  final CatalogueSection selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final sections = [
      CatalogueSection.sites,
      CatalogueSection.wrecks,
      if (ref.watch(lakeMapOfferedProvider)) CatalogueSection.lakes,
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
        ? ref.watch(lakeCatalogueCountProvider)
        : ref.watch(catalogueSectionCountProvider(kind)).value;
    // None while the bundled catalogue is being imported is not a count:
    // the records are on their way, as the spinner under the chips says.
    final awaited =
        kind != null && count == 0 && ref.watch(siteCatalogueImportingProvider);
    return count == null || awaited
        ? name
        : withCount(name, localeNumberFormat().format(count));
  }
}

/// The countries holding records of [kind], by name, each opening over
/// this page.
class CatalogueCountryList extends ConsumerWidget {
  const CatalogueCountryList({
    super.key,
    required this.section,
    required this.kind,
  });

  /// The section on screen, which a country opens in.
  final CatalogueSection section;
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
    // Nothing to list: the bundled catalogue could not be imported, or
    // the local cache could not be read.
    if (countries.isEmpty) {
      return CatalogueBrowserMessage(context.l10n.siteCatalogue_empty);
    }

    final byName = catalogueCountriesByName(context, countries);
    return ListView.builder(
      itemCount: byName.length,
      itemBuilder: (context, index) {
        final country = byName[index];
        return GroupCountRow(
          key: ValueKey('catalogueCountry_${country.code}'),
          flagCode: country.code == kCatalogueOther ? null : country.code,
          label: catalogueCountryLabel(context, country),
          count: country.count,
          onTap: () => context.push(
            SiteCatalogueAddress(
              section: section,
              country: country.code,
            ).location,
          ),
        );
      },
    );
  }
}
