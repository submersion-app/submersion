import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/geocoding/sea_area_index.dart';
import 'package:submersion/core/services/geocoding/sea_area_service.dart';
import 'package:submersion/core/services/location_service.dart';

/// Injectable handle to [LocationService].
///
/// Production resolves to the process-wide singleton. Tests override this with
/// a fake to supply deterministic geocoding results without real network or
/// platform-channel calls.
final locationServiceProvider = Provider<LocationService>(
  (ref) => LocationService.instance,
);

/// Loads the bundled ocean and sea table, which answers without a network.
/// Tests override it with a table of their own.
final seaAreaLoaderProvider = Provider<Future<SeaAreaIndex?> Function()>(
  (ref) => SeaAreaService.load,
);
