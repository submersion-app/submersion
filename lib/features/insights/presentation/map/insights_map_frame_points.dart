import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';

/// What the layers that are on draw: the positions of those that have
/// loaded, and whether any is still loading.
///
/// Kept apart because the two readers want different things. Fit-all
/// frames whatever is [ready] at once: a layer that is slow to load (a
/// track's line) must not keep it from the photos already on the map. The
/// empty state waits until nothing is [pending], so the map is not called
/// empty while a layer may yet draw.
typedef EnabledFramePoints = ({List<LatLng> ready, bool pending});

/// Every position the layers that are on draw, for fit-all and the empty
/// state (issue #6086).
///
/// [layers] are the layers that are on. Watching here, and only for those,
/// keeps a layer that is off from fetching anything.
EnabledFramePoints watchEnabledFramePoints(
  WidgetRef ref,
  List<InsightsMapLayer> layers,
) {
  final ready = <LatLng>[];
  var pending = false;
  for (final layer in layers) {
    final points = layer.watchFramePoints(ref);
    if (points == null) {
      pending = true;
    } else {
      ready.addAll(points);
    }
  }
  return (ready: ready, pending: pending);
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
