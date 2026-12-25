import 'package:submersion/core/network/platform_http_client.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_centers/data/services/osm_place_search_service.dart';

/// The search behind a dive center's "Search for details". Tests override
/// it, so none of them reaches the network.
final osmPlaceSearchServiceProvider =
    Provider.autoDispose<OsmPlaceSearchService>((ref) {
      final client = createPlatformHttpClient();
      ref.onDispose(client.close);
      return OsmPlaceSearchService(client: client);
    });
