import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_centers/data/services/osm_place_search_service.dart';
import 'package:submersion/features/dive_centers/presentation/providers/osm_place_search_providers.dart';

/// Refuses every request, and keeps what it was asked and whether it closed.
class _OfflineClient extends Fake implements HttpClient {
  final List<Uri> opened = [];
  bool closed = false;

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    opened.add(url);
    throw const SocketException('offline');
  }

  @override
  void close({bool force = false}) => closed = true;
}

/// The client behind a dive center's "Search for details" (issue #4663).
void main() {
  test('searches over a client that closes with the last listener', () async {
    final client = _OfflineClient();
    await HttpOverrides.runZoned(() async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final sheet = container.listen(osmPlaceSearchServiceProvider, (_, _) {});

      final result = await sheet.read().search('Pro Dive', languageCode: 'en');

      expect(client.opened.single.host, 'nominatim.openstreetmap.org');
      expect(result, isA<OsmPlaceSearchFailed>());
      expect(client.closed, isFalse);

      sheet.close();
      await container.pump();

      expect(client.closed, isTrue);
    }, createHttpClient: (_) => client);
  });
}
