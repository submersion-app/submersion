import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/parsers/manifest_format.dart';
import 'package:submersion/features/media/data/parsers/manifest_parse_result.dart';
import 'package:submersion/features/media/data/services/manifest_fetch_service.dart';
import 'package:submersion/features/media/presentation/providers/manifest_tab_providers.dart';

class _StubFetcher implements ManifestFetchService {
  @override
  Future<ManifestFetchOutcome> fetch(
    Uri url, {
    ManifestFormat? formatOverride,
    String? ifNoneMatch,
    String? ifModifiedSince,
  }) async => const ManifestFetchSuccess(
    parsed: ManifestParseResult(format: ManifestFormat.json, entries: []),
  );

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// The Synology page's "always subscribe" is passed per fetch, so the
/// photo picker's URL tab, which shares the notifier, keeps its one-off
/// default (issue #5984).
void main() {
  const url = 'https://nas.example.com/mo/sharing/codeA';

  test(
    'a fetch that asks for it previews subscribed, the next one does not',
    () async {
      final notifier = ManifestTabNotifier(fetchService: _StubFetcher());
      addTearDown(notifier.dispose);

      await notifier.fetch(url, subscribe: true);
      expect((notifier.state as ManifestTabShowingPreview).subscribe, isTrue);

      await notifier.fetch(url);
      expect((notifier.state as ManifestTabShowingPreview).subscribe, isFalse);
    },
  );
}
