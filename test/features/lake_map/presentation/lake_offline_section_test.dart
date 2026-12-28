import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/lake_map/application/lake_offline_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_offline_store.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_offline_section.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_offline_tile.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/collapsible_group_header.dart';

import '../../../helpers/test_app.dart';
import 'lake_map_fixtures.dart';

void main() {
  const english = Locale('en');
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  List<Object> overrides({
    Map<String, LakeOfflineState> offline = const {},
    Map<String, int> partial = const {},
    _Downloads? downloads,
  }) => [
    if (downloads != null) lakeDownloadsProvider.overrideWith(() => downloads),
    lakePackManifestProvider.overrideWith((ref) async => lakeManifest()),
    lakeOfflineLakesProvider.overrideWith((ref) async => offline),
    lakePartialDownloadsProvider.overrideWith((ref) async => partial),
    lakeStorageUsageProvider.overrideWith(
      (ref) async => (cacheBytes: 2048, offlineBytes: 0),
    ),
  ];

  Widget page(List<Object> overrides) => testApp(
    locale: english,
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      ...overrides,
    ],
    child: const CustomScrollView(slivers: [LakeOfflineSection()]),
  );

  testWidgets('lists only the lakes on the device, by name, under the cache '
      'size', (tester) async {
    await tester.pumpWidget(
      page(
        overrides(
          offline: {
            'ch-test': LakeOfflineState.current,
            'ch-alpha': LakeOfflineState.current,
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Lake maps'), findsOneWidget);
    expect(find.text('2.0 KB on this device'), findsOneWidget);
    final alpha = tester.getTopLeft(find.text('Alphasee'));
    final test = tester.getTopLeft(find.text('Testsee'));
    expect(alpha.dy, lessThan(test.dy), reason: 'sorted by name');
    expect(find.byKey(const ValueKey('lakeOfflineRemove_ch-test')), findsOne);
  });

  testWidgets('a lake that is not on the device is not listed: lakes are '
      'found in the site catalogue', (tester) async {
    await tester.pumpWidget(
      page(overrides(offline: {'ch-test': LakeOfflineState.current})),
    );
    await tester.pumpAndSettle();

    expect(find.text('Testsee'), findsOneWidget);
    expect(find.text('Alphasee'), findsNothing);
    expect(find.byType(LakeOfflineTile), findsOneWidget);
  });

  testWidgets('with nothing on the device there is the cache, the hint and '
      'the way to the lakes', (tester) async {
    await tester.pumpWidget(page(overrides()));
    await tester.pumpAndSettle();

    expect(find.byType(LakeOfflineTile), findsNothing);
    expect(find.text('Viewed lake tiles'), findsOneWidget);
    expect(
      find.text('Download a lake to view it without a connection.'),
      findsOneWidget,
    );
    expect(find.text('Find lakes to download'), findsOneWidget);
    expect(find.text('No lake data is available.'), findsNothing);
  });

  testWidgets('a finished, an older, a stopped and a running lake are all '
      'listed, each with its controls', (tester) async {
    await tester.pumpWidget(
      page([
        ...overrides(
          offline: {
            'ch-a': LakeOfflineState.current,
            'ch-b': LakeOfflineState.outdated,
          },
          partial: {'ch-c': 512},
          downloads: _Downloads(
            initial: {'ch-d': const LakeDownloadProgress(1, 2)},
          ),
        ),
        lakeOfflineListProvider.overrideWith(
          (ref) async => lakeManifest(
            waters: [
              lakeWater(id: 'ch-d', name: 'Delta'),
              lakeWater(id: 'ch-c', name: 'Charlie'),
              lakeWater(id: 'ch-b', name: 'Bravo'),
              lakeWater(id: 'ch-a', name: 'Alpha'),
              lakeWater(id: 'ch-e', name: 'Echo'),
            ],
          ),
        ),
      ]),
    );
    await tester.pumpAndSettle();

    final tops = [
      for (final name in ['Alpha', 'Bravo', 'Charlie', 'Delta'])
        tester.getTopLeft(find.text(name)).dy,
    ];
    expect(tops, [...tops]..sort(), reason: 'by name');
    expect(find.text('Echo'), findsNothing);
    expect(find.byKey(const ValueKey('lakeOfflineRemove_ch-a')), findsOne);
    expect(find.byKey(const ValueKey('lakeOfflineUpdate_ch-b')), findsOne);
    expect(find.byKey(const ValueKey('lakeOfflineDownload_ch-c')), findsOne);
    expect(find.byKey(const ValueKey('lakeOfflineCancel_ch-d')), findsOne);
  });

  testWidgets('the way to the lakes opens the site catalogue\'s lakes', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(
            body: CustomScrollView(slivers: [LakeOfflineSection()]),
          ),
        ),
        GoRoute(
          path: '/sites/catalogue',
          builder: (_, state) => Scaffold(
            body: Text('catalogue ${state.uri.queryParameters['section']}'),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      testAppRouter(
        router: router,
        locale: english,
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          ...overrides(offline: {'ch-test': LakeOfflineState.current}),
        ],
      ),
    );
    await tester.pumpAndSettle();

    // Under the lakes on the device.
    expect(
      tester.getTopLeft(find.text('Find lakes to download')).dy,
      greaterThan(tester.getTopLeft(find.text('Testsee')).dy),
    );
    await tester.tap(find.text('Find lakes to download'));
    await tester.pumpAndSettle();
    expect(find.text('catalogue lakes'), findsOneWidget);
  });

  testWidgets('there is no search field and no country to open: the list '
      'is the lakes on the device', (tester) async {
    await tester.pumpWidget(
      page(overrides(offline: {'ch-test': LakeOfflineState.current})),
    );
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsNothing);
    expect(find.byType(CollapsibleGroupHeader), findsNothing);
    expect(find.text('Switzerland'), findsNothing);
  });

  group('a lake row used outside this page', () {
    Future<void> pumpTile(WidgetTester tester, Widget tile) async {
      await tester.pumpWidget(
        testApp(
          locale: english,
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            ...overrides(offline: {'ch-test': LakeOfflineState.current}),
          ],
          child: ListView(children: [tile]),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows a note above its state', (tester) async {
      await pumpTile(
        tester,
        LakeOfflineTile(water: lakeWater(), note: '3 of your sites'),
      );

      final note = tester.getRect(find.text('3 of your sites'));
      final state = tester.getRect(find.text('Offline · 1 B'));
      expect(note.bottom, lessThanOrEqualTo(state.top));
    });

    testWidgets('has no note, and takes no tap, unless given them', (
      tester,
    ) async {
      await pumpTile(tester, LakeOfflineTile(water: lakeWater()));

      expect(tester.widget<ListTile>(find.byType(ListTile)).onTap, isNull);
      expect(find.text('Offline · 1 B'), findsOneWidget);
    });

    testWidgets('a tap on the row is its own, apart from its buttons', (
      tester,
    ) async {
      var taps = 0;
      await pumpTile(
        tester,
        LakeOfflineTile(water: lakeWater(), onTap: () => taps++),
      );

      await tester.tap(find.text('Testsee'));
      expect(taps, 1);
      await tester.tap(find.byKey(const ValueKey('lakeOfflineRemove_ch-test')));
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(find.text('Remove Testsee?'), findsOneWidget);
    });
  });

  testWidgets('an offline lake offers removal behind a confirmation', (
    tester,
  ) async {
    await tester.pumpWidget(
      page(overrides(offline: {'ch-test': LakeOfflineState.current})),
    );
    await tester.pumpAndSettle();
    expect(find.text('Offline · 1 B'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('lakeOfflineRemove_ch-test')));
    await tester.pumpAndSettle();
    expect(find.text('Remove Testsee?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Remove Testsee?'), findsNothing);
  });

  testWidgets('an outdated offline lake offers the update', (tester) async {
    await tester.pumpWidget(
      page(overrides(offline: {'ch-test': LakeOfflineState.outdated})),
    );
    await tester.pumpAndSettle();
    expect(find.text('Older offline copy · update: 1 B'), findsOneWidget);
    expect(find.byKey(const ValueKey('lakeOfflineUpdate_ch-test')), findsOne);
    expect(find.byKey(const ValueKey('lakeOfflineRemove_ch-test')), findsOne);
  });

  testWidgets('a stopped download can be resumed or removed', (tester) async {
    await tester.pumpWidget(page(overrides(partial: {'ch-test': 512})));
    await tester.pumpAndSettle();
    expect(find.text('512 B of 1 B'), findsOneWidget);
    expect(find.byKey(const ValueKey('lakeOfflineDownload_ch-test')), findsOne);
    await tester.tap(find.byKey(const ValueKey('lakeOfflineRemove_ch-test')));
    await tester.pumpAndSettle();
    expect(find.text('Remove Testsee?'), findsOneWidget);
  });

  testWidgets('a lake whose resumed download just ended stays listed '
      'while what is on the device is read again', (tester) async {
    // The end of a download: it is no longer running, and the two reads
    // of what is on the device are made again, apart. The unfinished one
    // answers first here, without the lake; the offline one has not yet
    // said that it now holds it.
    final ended = StateProvider<int>((ref) => 0);
    final offlineRead = Completer<Map<String, LakeOfflineState>>();
    await tester.pumpWidget(
      page([
        lakePackManifestProvider.overrideWith((ref) async => lakeManifest()),
        lakePartialDownloadsProvider.overrideWith(
          (ref) async =>
              ref.watch(ended) == 0 ? {'ch-test': 512} : <String, int>{},
        ),
        lakeOfflineLakesProvider.overrideWith(
          (ref) => ref.watch(ended) == 0
              ? Future.value(<String, LakeOfflineState>{})
              : offlineRead.future,
        ),
        lakeStorageUsageProvider.overrideWith(
          (ref) async => (cacheBytes: 0, offlineBytes: 0),
        ),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LakeOfflineTile), findsOneWidget);

    ProviderScope.containerOf(
      tester.element(find.byType(LakeOfflineSection)),
    ).read(ended.notifier).state++;
    await tester.pump();
    await tester.pump();

    expect(
      find.byType(LakeOfflineTile),
      findsOneWidget,
      reason: 'not dropped between the two reads',
    );

    offlineRead.complete({'ch-test': LakeOfflineState.current});
    await tester.pumpAndSettle();
    expect(find.byType(LakeOfflineTile), findsOneWidget);
    expect(find.byKey(const ValueKey('lakeOfflineRemove_ch-test')), findsOne);
  });

  testWidgets('hundreds of downloaded lakes build only the rows on '
      'screen', (tester) async {
    await tester.pumpWidget(
      page([
        lakePackManifestProvider.overrideWith(
          (ref) async => lakeManifest(
            waters: [
              for (var i = 0; i < 300; i++)
                lakeWater(
                  id: 'ch-lake-$i',
                  name: 'Lake ${'$i'.padLeft(4, '0')}',
                ),
            ],
          ),
        ),
        lakeOfflineLakesProvider.overrideWith(
          (ref) async => {
            for (var i = 0; i < 300; i++)
              'ch-lake-$i': LakeOfflineState.current,
          },
        ),
        lakePartialDownloadsProvider.overrideWith(
          (ref) async => const <String, int>{},
        ),
        lakeStorageUsageProvider.overrideWith(
          (ref) async => (cacheBytes: 0, offlineBytes: 0),
        ),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('Lake 0000'), findsOneWidget);
    expect(
      find.byType(LakeOfflineTile, skipOffstage: false).evaluate().length,
      lessThan(40),
    );
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    // The end is an estimate until its rows are laid out.
    for (var i = 0; i < 5; i++) {
      scroll.position.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
    }
    expect(find.text('Lake 0299'), findsOneWidget);
    expect(find.text('Find lakes to download'), findsOneWidget);
    expect(find.text('Lake 0000', skipOffstage: false), findsNothing);
  });

  testWidgets('a pack that could not be reached can be asked for again', (
    tester,
  ) async {
    final coverage = _Retried();
    await tester.pumpWidget(
      page([
        lakeLocatorProvider.overrideWith(() => coverage),
        lakePackManifestProvider.overrideWith(
          (ref) async => throw StateError('offline'),
        ),
        lakeOfflineStoreProvider.overrideWith((ref) async => null),
        lakeStorageUsageProvider.overrideWith(
          (ref) async => (cacheBytes: 0, offlineBytes: 0),
        ),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('No lake data is available.'), findsNothing);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(coverage.retries, 1);
  });

  testWidgets('without a pack the section says so', (tester) async {
    await tester.pumpWidget(
      page([
        lakePackManifestProvider.overrideWith((ref) async => null),
        offlineLakesProvider.overrideWith((ref) async => null),
        lakeOfflineLakesProvider.overrideWith(
          (ref) async => const <String, LakeOfflineState>{},
        ),
        lakePartialDownloadsProvider.overrideWith(
          (ref) async => const <String, int>{},
        ),
        lakeStorageUsageProvider.overrideWith(
          (ref) async => (cacheBytes: 0, offlineBytes: 0),
        ),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('No lake data is available.'), findsOneWidget);
  });

  testWidgets('without a pack the lakes on the device can still be '
      'removed', (tester) async {
    // A release this build cannot read: no coverage, but a lake downloaded
    // earlier is still on disk.
    await tester.pumpWidget(
      page([
        lakePackManifestProvider.overrideWith((ref) async => null),
        offlineLakesProvider.overrideWith((ref) async => lakeManifest()),
        lakeOfflineLakesProvider.overrideWith(
          (ref) async => {'ch-test': LakeOfflineState.current},
        ),
        lakePartialDownloadsProvider.overrideWith(
          (ref) async => const <String, int>{},
        ),
        lakeStorageUsageProvider.overrideWith(
          (ref) async => (cacheBytes: 0, offlineBytes: 1),
        ),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('No lake data is available.'), findsNothing);
    expect(find.text('Testsee'), findsOneWidget);
    expect(find.byKey(const ValueKey('lakeOfflineRemove_ch-test')), findsOne);
  });

  testWidgets('clearing the cache reports whether every tile went', (
    tester,
  ) async {
    final downloads = _Downloads();
    await tester.pumpWidget(page(overrides(downloads: downloads)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lakeOfflineClearCache')));
    await tester.pumpAndSettle();
    expect(downloads.calls, ['clear']);
    expect(find.text('Viewed lake tiles deleted'), findsOneWidget);
  });

  testWidgets('a cache in use says some tiles stayed', (tester) async {
    await tester.pumpWidget(
      page(overrides(downloads: _Downloads(clearOk: false))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lakeOfflineClearCache')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Some lake tiles are in use'), findsOneWidget);
  });

  testWidgets('a running download shows its progress and can be stopped', (
    tester,
  ) async {
    final downloads = _Downloads(
      initial: {'ch-test': const LakeDownloadProgress(256, 1024)},
    );
    await tester.pumpWidget(page(overrides(downloads: downloads)));
    await tester.pumpAndSettle();
    expect(find.text('256 B of 1.0 KB'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, 0.25);
    await tester.tap(find.byKey(const ValueKey('lakeOfflineCancel_ch-test')));
    await tester.pumpAndSettle();
    expect(downloads.calls, ['cancel ch-test']);
  });

  testWidgets('a failed download says so', (tester) async {
    final downloads = _Downloads(failure: LakeDownloadFailure.network);
    await tester.pumpWidget(
      page(overrides(partial: {'ch-test': 512}, downloads: downloads)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lakeOfflineDownload_ch-test')));
    await tester.pumpAndSettle();
    expect(downloads.calls, ['download ch-test']);
    expect(find.textContaining('Testsee could not be downloaded'), findsOne);
  });

  testWidgets('a download stopped on purpose is no failure', (tester) async {
    final downloads = _Downloads(failure: LakeDownloadFailure.cancelled);
    await tester.pumpWidget(
      page(overrides(partial: {'ch-test': 512}, downloads: downloads)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lakeOfflineDownload_ch-test')));
    await tester.pumpAndSettle();
    expect(downloads.calls, ['download ch-test']);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a stopped download resumes from its button', (tester) async {
    final downloads = _Downloads();
    await tester.pumpWidget(
      page(overrides(partial: {'ch-test': 512}, downloads: downloads)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lakeOfflineDownload_ch-test')));
    await tester.pumpAndSettle();
    expect(downloads.calls, ['download ch-test']);
    expect(find.byType(SnackBar), findsNothing, reason: 'it finished');
  });

  testWidgets('an outdated lake updates from its button', (tester) async {
    final downloads = _Downloads();
    await tester.pumpWidget(
      page(
        overrides(
          offline: {'ch-test': LakeOfflineState.outdated},
          downloads: downloads,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lakeOfflineUpdate_ch-test')));
    await tester.pumpAndSettle();
    expect(downloads.calls, ['download ch-test']);
  });

  testWidgets('a copy in use says it was not removed', (tester) async {
    final downloads = _Downloads(removeOk: false);
    await tester.pumpWidget(
      page(
        overrides(
          offline: {'ch-test': LakeOfflineState.current},
          downloads: downloads,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lakeOfflineRemove_ch-test')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove offline copy'));
    await tester.pumpAndSettle();
    expect(downloads.calls, ['remove ch-test']);
    expect(
      find.text(
        'Testsee is in use and could not be fully removed. Close the lake '
        'map and try again.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a confirmed removal removes the offline copy', (tester) async {
    final downloads = _Downloads();
    await tester.pumpWidget(
      page(
        overrides(
          offline: {'ch-test': LakeOfflineState.current},
          downloads: downloads,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lakeOfflineRemove_ch-test')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove offline copy'));
    await tester.pumpAndSettle();
    expect(downloads.calls, ['remove ch-test']);
    expect(find.text('Remove Testsee?'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });
}

class _Downloads extends LakeDownloadsNotifier {
  _Downloads({
    this.initial = const {},
    this.failure,
    this.clearOk = true,
    this.removeOk = true,
  });

  final Map<String, LakeDownloadProgress> initial;
  final LakeDownloadFailure? failure;
  final bool clearOk;
  final bool removeOk;
  final List<String> calls = [];

  @override
  Map<String, LakeDownloadProgress> build() => initial;

  @override
  Future<LakeDownloadFailure?> download(LakeWater water) async {
    calls.add('download ${water.id}');
    return failure;
  }

  @override
  void cancel(String waterId) => calls.add('cancel $waterId');

  @override
  Future<bool> remove(LakeWater water) async {
    calls.add('remove ${water.id}');
    return removeOk;
  }

  @override
  Future<bool> clearCache() async {
    calls.add('clear');
    return clearOk;
  }
}

/// Counts the checks of the published release a diver asked for.
class _Retried extends FixedLakeCoverage {
  _Retried() : super(null);

  int retries = 0;

  @override
  Future<void> refresh({bool retryNow = false}) async {
    if (retryNow) retries++;
  }
}
