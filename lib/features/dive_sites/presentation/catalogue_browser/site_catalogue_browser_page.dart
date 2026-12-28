import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_levels.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_parts.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_top_level.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_address.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_providers.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_site_display.dart';
import 'package:submersion/features/dive_sites/presentation/pages/catalogue_site_page.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_catalogue_section.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';

/// How wide a wide window lays the list out beside the chosen record: the
/// width of the app's other list panes, as in the gear catalogue browser.
const double kSiteCatalogueBrowserListWidth = 420;

/// The site catalogue browser (issue #6219): the built-in dive sites,
/// wrecks and reefs, and lakes, by country and region.
///
/// One page per level. A deeper level is pushed over this one, so back
/// climbs a level; another section takes this page's place. On a wide
/// window the list keeps to one side and the chosen record shows beside
/// it; which record is this page's own state, not part of its address.
class SiteCatalogueBrowserPage extends ConsumerStatefulWidget {
  const SiteCatalogueBrowserPage({super.key, required this.address});

  /// What the page shows, as the address that opened it says.
  final SiteCatalogueAddress address;

  @override
  ConsumerState<SiteCatalogueBrowserPage> createState() =>
      _SiteCatalogueBrowserPageState();
}

class _SiteCatalogueBrowserPageState
    extends ConsumerState<SiteCatalogueBrowserPage> {
  /// The record a wide window shows beside the list.
  String? _selectedId;

  /// Keeps the list levels' state (what was typed, where it was scrolled)
  /// when the window crosses the wide breakpoint, which moves them in the
  /// tree.
  final _levelsKey = GlobalKey();

  SiteCatalogueAddress get _address => widget.address;

  /// The name of the level the address opens: the region, else the
  /// country, else the browser's own.
  String _title(CatalogueSection section) {
    final l10n = context.l10n;
    final country = _address.country;
    if (country == null) return l10n.siteCatalogue_title;
    final region = _address.region;
    final kind = section.kind;
    // Lakes have no regions: one in the address is ignored.
    if (region != null && kind != null) {
      return region == kCatalogueOther ? l10n.siteCatalogue_other : region;
    }
    final named = kind == null
        ? null
        : ref
              .watch(catalogueCountriesProvider(kind))
              .value
              ?.firstWhereOrNull((c) => c.code == country);
    return catalogueCountryName(context, country, fallback: named?.name);
  }

  void _open(CatalogueBrowseRecord record, String? own, {required bool wide}) {
    // The record's own page would replace itself with the diver's site,
    // and with it this browser: their site is opened directly instead.
    if (own != null) {
      context.push('/sites/$own');
    } else if (wide) {
      setState(() => _selectedId = record.id);
    } else {
      context.push(catalogueSitePath(record.id));
    }
  }

  /// The record beside the list became the diver's: their site opens over
  /// the browser, and the pane, which shows built-in records only, empties.
  void _ownSiteOpened(String siteId) {
    setState(() => _selectedId = null);
    context.push('/sites/$siteId');
  }

  @override
  Widget build(BuildContext context) {
    final section = catalogueShownSection(ref, _address);
    final kind = section.kind;
    final title = _title(section);
    final country = _address.country;
    final wide = ResponsiveBreakpoints.isMasterDetail(context);
    final selectedId = wide ? _selectedId : null;
    void open(CatalogueBrowseRecord record, String? own) =>
        _open(record, own, wide: wide);

    final Widget content = country == null
        ? CatalogueBrowserTopLevel(
            address: _address,
            onOpen: open,
            selectedId: selectedId,
          )
        : kind == null
        // Lakes have no regions: a country lists its lakes.
        ? LakeCatalogueLakes(
            country: country,
            place: title,
            initialWords: _address.words,
            onMissing: () => context.replace(_address.parent.location),
          )
        : CatalogueCountryLevel(
            // The section on screen, which is not the address's own in a
            // build without the lake map: the level names it and opens its
            // regions in it.
            address: _address.copyWith(section: section),
            kind: kind,
            place: title,
            onOpen: open,
            selectedId: selectedId,
          );
    final levels = KeyedSubtree(
      key: _levelsKey,
      child: CatalogueShortWindow(child: content),
    );
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: !wide
          ? levels
          : Row(
              children: [
                SizedBox(width: kSiteCatalogueBrowserListWidth, child: levels),
                const VerticalDivider(width: 1),
                Expanded(
                  child: selectedId == null
                      // A lake opens its map as a page of its own: nothing
                      // to choose for this pane there.
                      ? kind == null
                            ? const SizedBox.shrink()
                            : CatalogueBrowserMessage(
                                context.l10n.siteCatalogue_choosePrompt,
                              )
                      : CatalogueSitePage(
                          key: ValueKey('catalogue-pane-$selectedId'),
                          catalogueId: selectedId,
                          onOwnSite: _ownSiteOpened,
                        ),
                ),
              ],
            ),
    );
  }
}
