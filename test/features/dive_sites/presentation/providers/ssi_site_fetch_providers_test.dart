import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/data/services/ssi_site_fetch_service.dart';
import 'package:submersion/features/dive_sites/presentation/providers/ssi_site_fetch_providers.dart';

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

/// The client behind a dive site's "From SSI" (issue #5659).
void main() {
  test('reads over a client that closes with the last listener', () async {
    final client = _OfflineClient();
    await HttpOverrides.runZoned(() async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final sheet = container.listen(ssiSiteFetchServiceProvider, (_, _) {});

      final result = await sheet.read().fetch('107845');

      expect(
        client.opened.single,
        Uri.parse('https://www.scubago.com/en/explore/divesite/107845'),
      );
      expect(result, isA<SsiSiteFetchFailed>());
      expect(client.closed, isFalse);

      sheet.close();
      await container.pump();

      expect(client.closed, isTrue);
    }, createHttpClient: (_) => client);
  });
}
