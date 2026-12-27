import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_levels.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_top_level.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_address.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_providers.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_site_display.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_catalogue_section.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The site catalogue browser (issue #6219): the built-in dive sites,
/// wrecks and reefs, and lakes, by country and region.
///
/// One page per level. A deeper level is pushed over this one, so back
/// climbs a level; another section takes this page's place.
class SiteCatalogueBrowserPage extends ConsumerWidget {
  const SiteCatalogueBrowserPage({super.key, required this.address});

  /// What the page shows, as the address that opened it says.
  final SiteCatalogueAddress address;

  /// The name of the level [address] opens: the region, else the country,
  /// else the browser's own.
  String _title(BuildContext context, WidgetRef ref, CatalogueSection section) {
    final l10n = context.l10n;
    final country = address.country;
    if (country == null) return l10n.siteCatalogue_title;
    final region = address.region;
    if (region != null) {
      return region == kCatalogueOther ? l10n.siteCatalogue_other : region;
    }
    final kind = section.kind;
    final named = kind == null
        ? null
        : ref
              .watch(catalogueCountriesProvider(kind))
              .value
              ?.firstWhereOrNull((c) => c.code == country);
    return catalogueCountryName(context, country, fallback: named?.name);
  }

  void _open(BuildContext context, CatalogueBrowseRecord record, String? own) {
    // The record's own page would replace itself with the diver's site,
    // and with it this browser: their site is opened directly instead.
    context.push(own != null ? '/sites/$own' : catalogueSitePath(record.id));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = catalogueShownSection(ref, address);
    final kind = section.kind;
    final title = _title(context, ref, section);
    final country = address.country;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: country == null
          ? CatalogueBrowserTopLevel(
              address: address,
              onOpen: (record, own) => _open(context, record, own),
            )
          : kind == null
          // Lakes have no regions: a country lists its lakes.
          ? LakeCatalogueLakes(
              country: country,
              place: title,
              onMissing: () => context.replace(address.parent.location),
            )
          : CatalogueCountryLevel(
              address: address,
              kind: kind,
              place: title,
              onOpen: (record, own) => _open(context, record, own),
            ),
    );
  }
}
