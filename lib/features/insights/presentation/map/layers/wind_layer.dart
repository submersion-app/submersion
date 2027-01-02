import 'package:flutter/widgets.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/arrow_layer_parts.dart';
import 'package:submersion/features/insights/presentation/map/layers/arrow_marks.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_mark_card.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Up to two arrows per site, the way the wind blows there (issue #6412). A
/// dive stores where its wind comes from, so an arrow flies the other way
/// and the card names the wind as it is stored.
class WindLayer extends InsightsMapLayer {
  const WindLayer();

  static const ArrowLayerKind _kind = ArrowLayerKind.wind;

  @override
  String get id => kWindLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.yourDives;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 28;

  @override
  String title(AppLocalizations l10n) => _kind.title(l10n);

  @override
  Widget buildMapLayer(BuildContext context) =>
      const SiteAnchoredLayer(layerId: kWindLayerId);

  @override
  Widget buildOptions(BuildContext context) =>
      const ArrowLayerNotes(kind: _kind);

  @override
  Widget buildLegend(BuildContext context) =>
      const ArrowLayerLegend(kind: _kind);

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      ArrowLayerCard(kind: _kind, siteIds: [key]);

  @override
  Widget buildGroupCard(BuildContext context, List<String> keys) =>
      ArrowLayerCard(kind: _kind, siteIds: keys);

  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) => watchSiteMarkPoints(
    ref,
    ref.watch(_kind.shown),
    (data, siteId) => data.bySite[siteId]?.drawsMark ?? false,
  );
}
