import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/parsers/manifest_format.dart';
import 'package:submersion/features/media/data/parsers/manifest_parse_result.dart';
import 'package:submersion/features/media/data/services/manifest_fetch_service.dart';
import 'package:submersion/features/media/presentation/providers/manifest_tab_providers.dart';

/// Answers each link when the test completes its read.
class _HeldFetcher implements ManifestFetchService {
  final Map<String, Completer<ManifestFetchOutcome>> _reads = {};

  void answer(String url) => _reads[url]!.complete(
    ManifestFetchSuccess(
      parsed: ManifestParseResult(
        format: ManifestFormat.json,
        entries: const [],
        title: url,
      ),
    ),
  );

  @override
  Future<ManifestFetchOutcome> fetch(
    Uri url, {
    ManifestFormat? formatOverride,
    String? ifNoneMatch,
    String? ifModifiedSince,
  }) => (_reads['$url'] = Completer()).future;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// The panel shows and imports the album read last, however long an earlier
/// read takes (issue #5984).
void main() {
  const albumA = 'https://nas.example.com/mo/sharing/codeA';
  const albumB = 'https://nas.example.com/mo/sharing/codeB';

  late _HeldFetcher fetcher;
  late ManifestTabNotifier notifier;

  setUp(() {
    fetcher = _HeldFetcher();
    notifier = ManifestTabNotifier(fetchService: fetcher);
  });

  String shownUrl() => (notifier.state as ManifestTabShowingPreview).url;

  test('an earlier read that arrives later is dropped', () async {
    addTearDown(notifier.dispose);
    final first = notifier.fetch(albumA);
    final second = notifier.fetch(albumB);
    fetcher.answer(albumB);
    await second;
    expect(shownUrl(), albumB);

    fetcher.answer(albumA);
    await first;
    expect(shownUrl(), albumB);
  });

  test('a read the page was reset during shows nothing', () async {
    addTearDown(notifier.dispose);
    final read = notifier.fetch(albumA);
    notifier.reset();
    fetcher.answer(albumA);
    await read;
    expect(notifier.state, isA<ManifestTabIdle>());
  });

  test('a refused link is not replaced by the read before it', () async {
    addTearDown(notifier.dispose);
    final read = notifier.fetch(albumA);
    notifier.refuse('https://example.com', 'no share link');
    fetcher.answer(albumA);
    await read;
    expect(notifier.state, isA<ManifestTabError>());
  });

  test('an import that ends later leaves the next album alone', () async {
    addTearDown(notifier.dispose);
    final read = notifier.fetch(albumA);
    fetcher.answer(albumA);
    await read;
    final importing = Completer<void>();
    final commit = notifier.commit(onCommit: (_) => importing.future);

    notifier.reset();
    final next = notifier.fetch(albumB);
    fetcher.answer(albumB);
    await next;
    importing.complete();
    await commit;

    expect(shownUrl(), albumB);
  });

  test('a read that ends after the panel is gone is dropped', () async {
    final read = notifier.fetch(albumA);
    notifier.dispose();
    fetcher.answer(albumA);
    await expectLater(read, completes);
  });
}
