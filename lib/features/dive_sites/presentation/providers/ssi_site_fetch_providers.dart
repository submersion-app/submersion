import 'package:submersion/core/network/platform_http_client.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/data/services/ssi_site_fetch_service.dart';

/// The read behind a dive site's "From SSI" (issue #5659). Tests override
/// it, so none of them reaches the network.
final ssiSiteFetchServiceProvider = Provider.autoDispose<SsiSiteFetchService>((
  ref,
) {
  final service = SsiSiteFetchService(client: createPlatformHttpClient());
  ref.onDispose(service.close);
  return service;
});
