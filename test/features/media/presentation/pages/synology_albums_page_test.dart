import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/data/parsers/manifest_format.dart';
import 'package:submersion/features/media/data/parsers/manifest_parse_result.dart';
import 'package:submersion/features/media/data/repositories/manifest_subscription_repository.dart';
import 'package:submersion/features/media/data/services/manifest_fetch_service.dart';
import 'package:submersion/features/media/presentation/pages/synology_albums_page.dart';
import 'package:submersion/features/media/presentation/providers/manifest_tab_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/network_sources_providers.dart';
import 'package:submersion/features/media/presentation/widgets/manifest_mode_panel.dart';

import '../../../../helpers/l10n_test_helpers.dart';

class _StubFetcher implements ManifestFetchService {
  const _StubFetcher();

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

ManifestSubscription _sub(String id, String url, String name) {
  final epoch = DateTime.utc(2026, 4, 28);
  return ManifestSubscription(
    id: id,
    manifestUrl: url,
    format: ManifestFormat.json,
    displayName: name,
    pollIntervalSeconds: 86400,
    isActive: true,
    createdAt: epoch,
    updatedAt: epoch,
  );
}

/// The Synology Photos page (issue #5984).
void main() {
  Future<void> pump(
    WidgetTester tester,
    List<ManifestSubscription> subs, {
    Size size = const Size(400, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          manifestSubscriptionsProvider.overrideWith((ref) async => subs),
          manifestFetchServiceProvider.overrideWithValue(const _StubFetcher()),
        ],
        child: localizedMaterialApp(home: const SynologyAlbumsPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('explains the source, how to share, and lists only albums', (
    tester,
  ) async {
    await pump(tester, [
      _sub('1', 'https://nas.example.com/mo/sharing/codeA', 'Diving'),
      _sub('2', 'https://example.com/feed.json', 'A feed'),
    ]);

    expect(find.text('Synology Photos'), findsOneWidget);
    expect(find.text('How to share an album'), findsOneWidget);
    expect(find.text('Diving'), findsOneWidget);
    expect(find.text('A feed'), findsNothing);
    expect(find.byKey(const Key('synologyAddAlbum')), findsOneWidget);
  });

  testWidgets('many albums with long names fit a phone', (tester) async {
    await pump(tester, [
      for (var i = 0; i < 12; i++)
        _sub(
          '$i',
          'https://nas.example.com/mo/sharing/code$i',
          'A rather long album name for a trip number $i with many dives',
        ),
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Add album opens the share link form', (tester) async {
    await pump(tester, const []);
    await tester.ensureVisible(find.byKey(const Key('synologyAddAlbum')));
    await tester.tap(find.byKey(const Key('synologyAddAlbum')));
    await tester.pumpAndSettle();

    expect(find.text('Add shared album'), findsOneWidget);
    expect(find.byType(ManifestModePanel), findsOneWidget);
    expect(find.text('Share link'), findsOneWidget);
    expect(
      find.text("Paste the album's share link and read it."),
      findsOneWidget,
    );
  });

  testWidgets('the form reads a link in the diver\'s words and always keeps '
      'the album up to date', (tester) async {
    await pump(tester, const []);
    await tester.ensureVisible(find.byKey(const Key('synologyAddAlbum')));
    await tester.tap(find.byKey(const Key('synologyAddAlbum')));
    await tester.pumpAndSettle();

    expect(find.text('Fetch'), findsNothing);
    await tester.enterText(
      find.byType(TextField),
      'https://nas.example.com/mo/sharing/codeA',
    );
    await tester.tap(find.text('Read'));
    await tester.pumpAndSettle();

    // Always subscribed: no switch to turn it off, only the interval.
    expect(find.byType(Checkbox), findsNothing);
    expect(find.text('Poll every:'), findsOneWidget);

    // The photo picker's URL tab knows nothing of what was read here.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ManifestModePanel)),
    );
    expect(container.read(manifestTabProvider), isA<ManifestTabIdle>());
  });

  testWidgets('a link that is no Synology share is refused before reading', (
    tester,
  ) async {
    await pump(tester, const []);
    await tester.ensureVisible(find.byKey(const Key('synologyAddAlbum')));
    await tester.tap(find.byKey(const Key('synologyAddAlbum')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField),
      'https://example.com/manifest.json',
    );
    await tester.tap(find.text('Read'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('This is not a Synology Photos share link'),
      findsOneWidget,
    );
    expect(find.textContaining('Fetch failed'), findsNothing);
  });
}
