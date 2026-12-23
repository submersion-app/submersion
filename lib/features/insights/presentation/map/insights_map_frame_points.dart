import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';

/// Every position the layers that are on draw, for fit-all and the empty
/// state (issue #6086); null while any of them is still loading.
///
/// [layers] are the layers that are on. Watching here, and only for those,
/// keeps a layer that is off from fetching anything.
List<LatLng>? watchEnabledFramePoints(
  WidgetRef ref,
  List<InsightsMapLayer> layers,
) {
  final all = <LatLng>[];
  var loading = false;
  for (final layer in layers) {
    final points = layer.watchFramePoints(ref);
    if (points == null) {
      loading = true;
    } else {
      all.addAll(points);
    }
  }
  return loading ? null : all;
}

/// A layer's frame points from its data: null while it loads for the first
/// time, nothing once it has failed (a layer that cannot load must not
/// hold fit-all and the empty state back for ever).
List<LatLng>? framePointsOf<T>(
  AsyncValue<T> value,
  Iterable<LatLng> Function(T data) points,
) {
  if (value.hasValue) return points(value.requireValue).toList();
  return value.hasError ? const [] : null;
}
