import 'package:flutter/widgets.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/map_layer_option.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The sections of the Insights map's layers panel, in panel order.
enum InsightsMapLayerGroup { yourDives, routesAndTrips, lifeAndPhotos, places }

/// One layer of the Insights map (issue #5871).
///
/// A layer owns everything about itself: how it draws, what its legend
/// says, which options it offers, the card for a tapped mark and the
/// positions the map should frame. The page, the layers panel and the
/// legend read layers from the catalogue and never name one, so adding a
/// layer means adding one of these and nothing else.
///
/// The builders take no `WidgetRef`: each returns a widget that watches its
/// own providers, so a layer that is off fetches nothing.
abstract class InsightsMapLayer {
  const InsightsMapLayer();

  /// Stable id, used for the on/off state and for widget keys.
  String get id;

  InsightsMapLayerGroup get group;

  bool get onByDefault;

  /// Lower draws underneath.
  int get drawOrder;

  String title(AppLocalizations l10n);

  /// A flutter_map child.
  Widget buildMapLayer(BuildContext context);

  /// The choices a saved view keeps for this layer (issue #6431).
  List<MapLayerOption<dynamic>> get savedOptions => const [];

  /// Rows shown under the layer's switch while it is on.
  Widget? buildOptions(BuildContext context) => null;

  /// The layer's block in the legend.
  Widget? buildLegend(BuildContext context) => null;

  /// The card for this layer's mark [key] (issue #6086), or null when the
  /// layer has no cards. A card whose key has left the data returns
  /// `ClearMapSelection`, which closes it.
  Widget? buildSelectionCard(BuildContext context, String key) => null;

  /// One card for this layer's marks [keys] together, or null when the
  /// layer has none: what a merged mark opens when it holds more marks
  /// than can be spread in place. A layer that returns one also hands its
  /// marks' `ClusteredMarksLayer` an `onGroupTap`.
  Widget? buildGroupCard(BuildContext context, List<String> keys) => null;

  /// The card for [selection], which is one of this layer's.
  Widget? buildCardFor(BuildContext context, InsightsMapSelection selection) =>
      selection.isGroup
      ? buildGroupCard(context, selection.members)
      : buildSelectionCard(context, selection.key);

  /// The positions this layer draws now, for fit-all and the empty state;
  /// null while they load. The page calls it only for a layer that is on.
  List<LatLng>? watchFramePoints(WidgetRef ref) => const [];
}
