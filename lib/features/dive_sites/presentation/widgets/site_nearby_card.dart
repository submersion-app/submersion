import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/services/catalogue_nearby.dart';
import 'package:submersion/features/dive_sites/presentation/providers/catalogue_site_page_providers.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/catalogue_page/catalogue_nearby_card.dart';

/// The Nearby card of the diver's own [site] (issue #5159), or null when
/// it has nothing to show: no coordinates, or nothing near.
///
/// The diver's other sites and the built-in sites close by, as a built-in
/// site's page lists them, so a site added from the catalogue keeps that
/// list. Measured from [site]'s position as its page shows it.
///
/// Decided here, from whether there is anything to list, so a site with
/// nothing near leaves no gap or folded header. Selected down to that one
/// answer, so a reload that changes nothing does not rebuild the page.
WidgetBuilder? siteNearbyCardBuilder(WidgetRef ref, DiveSite site) {
  final location = site.location;
  if (location == null) return null;
  final key = (siteId: site.id, location: location);
  final empty = ref.watch(
    siteNearbyProvider(key).select((nearby) => nearby.value?.isEmpty ?? true),
  );
  return empty ? null : (_) => SiteNearbyCard(nearbyKey: key);
}

/// The Nearby card for the site and position [nearbyKey].
class SiteNearbyCard extends ConsumerWidget {
  const SiteNearbyCard({super.key, required this.nearbyKey});

  final SiteNearbyKey nearbyKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) => CatalogueNearbyCard(
    nearby:
        ref.watch(siteNearbyProvider(nearbyKey)).value ?? CatalogueNearby.empty,
  );
}
