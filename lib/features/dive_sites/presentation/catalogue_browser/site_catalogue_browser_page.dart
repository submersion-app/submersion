import 'package:flutter/material.dart';

import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_top_level.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_address.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The site catalogue browser (issue #6219): the built-in dive sites,
/// wrecks and reefs, and lakes, by country and region.
class SiteCatalogueBrowserPage extends StatelessWidget {
  const SiteCatalogueBrowserPage({super.key, required this.address});

  /// What the page shows, as the address that opened it says.
  final SiteCatalogueAddress address;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.siteCatalogue_title)),
      body: CatalogueBrowserTopLevel(address: address),
    );
  }
}
