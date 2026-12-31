import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/maps/presentation/widgets/map_track_style.dart';

/// The `PolylineLayer<T>` layers that draw coloured track lines, without the
/// edge layers under them (`MapTrackStyle.underlay`).
///
/// `T` defaults to `Object`, the type of a layer built without a type
/// argument; a typed layer such as `PolylineLayer<int>` is not matched then.
Finder trackLineLayers<T extends Object>() => find.byWidgetPredicate(
  (widget) =>
      widget.runtimeType == _typeOf<PolylineLayer<T>>() &&
      widget.key != MapTrackStyle.underlayKey,
);

/// The edge layers drawn under track lines.
Finder trackUnderlayLayers() => find.byKey(MapTrackStyle.underlayKey);

Type _typeOf<X>() => X;
