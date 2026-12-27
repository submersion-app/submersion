import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/lake_map/application/lake_offline_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_offline_store.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_list_folds_provider.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_offline_section.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_offline_tile.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/test_app.dart';
import 'lake_map_fixtures.dart';

void main() {
  const english = Locale('en');
  late SharedPreferences prefs;

  /// Stores [codes] as the countries open on the page.
  Future<void> openCountries(List<String> codes) async {
    SharedPreferences.setMockInitialValues({
      LakeListOpenCountriesNotifier.offlineStorageKey: codes,
    });
    prefs = await SharedPreferences.getInstance();
  }

  // The rows' tests look at Switzerland's lakes; the folding has its own.
  setUp(() => openCountries(['CH']));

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

  testWidgets('lists the lakes by name with the cache size', (tester) async {
    await tester.pumpWidget(page(overrides()));
    await tester.pumpAndSettle();
    expect(find.text('3D lake map'), findsOneWidget);
    expect(find.text('2.0 KB on this device'), findsOneWidget);
    final alpha = tester.getTopLeft(find.text('Alphasee'));
    final test = tester.getTopLeft(find.text('Testsee'));
    expect(alpha.dy, lessThan(test.dy), reason: 'sorted by name');
    expect(find.byKey(const ValueKey('lakeOfflineDownload_ch-test')), findsOne);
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

    testWidgets('starts where it is told to, a step in from a header by '
        'default', (tester) async {
      await pumpTile(tester, LakeOfflineTile(water: lakeWater()));
      final stepped = tester.getTopLeft(
        find.byIcon(Icons.offline_pin_outlined),
      );

      await pumpTile(
        tester,
        LakeOfflineTile(water: lakeWater(), indent: Spacing.s16),
      );
      final flush = tester.getTopLeft(find.byIcon(Icons.offline_pin_outlined));

      expect(stepped.dx, Spacing.s32);
      expect(flush.dx, Spacing.s16);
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

  testWidgets('a pack of thousands of lakes builds only the rows on '
      'screen', (tester) async {
    await tester.pumpWidget(
      page([
        lakePackManifestProvider.overrideWith(
          (ref) async => lakeManifest(
            waters: [
              for (var i = 0; i < 2000; i++)
                lakeWater(
                  id: 'ch-lake-$i',
                  name: 'Lake ${'$i'.padLeft(4, '0')}',
                ),
            ],
          ),
        ),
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
    expect(find.text('Lake 0000'), findsOneWidget);
    expect(
      find.byType(ListTile, skipOffstage: false).evaluate().length,
      lessThan(40),
    );
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    // The end is an estimate until its rows are laid out.
    for (var i = 0; i < 5; i++) {
      scroll.position.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
    }
    expect(find.text('Lake 1999'), findsOneWidget);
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
    await tester.pumpWidget(page(overrides(downloads: downloads)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lakeOfflineDownload_ch-test')));
    await tester.pumpAndSettle();
    expect(downloads.calls, ['download ch-test']);
    expect(find.textContaining('Testsee could not be downloaded'), findsOne);
  });

  testWidgets('a download stopped on purpose is no failure', (tester) async {
    final downloads = _Downloads(failure: LakeDownloadFailure.cancelled);
    await tester.pumpWidget(page(overrides(downloads: downloads)));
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

  group('countries and search', () {
    final waters = [
      lakeWater(id: 'ch-zurich', name: 'Zürichsee'),
      lakeWater(id: 'ch-thun', name: 'Thunersee'),
      lakeWater(id: 'at-zell', name: 'Zeller See', country: 'AT'),
      lakeWater(id: 'ch-boden', name: 'Bodensee', otherCountries: const ['AT']),
    ];

    Future<void> pump(
      WidgetTester tester, {
      Map<String, LakeOfflineState> offline = const {},
      Map<String, int> partial = const {},
      _Downloads? downloads,
    }) async {
      await tester.pumpWidget(
        page([
          ...overrides(
            offline: offline,
            partial: partial,
            downloads: downloads,
          ),
          lakeOfflineListProvider.overrideWith(
            (ref) async => lakeManifest(waters: waters),
          ),
        ]),
      );
      await tester.pumpAndSettle();
    }

    Future<void> search(WidgetTester tester, String text) async {
      await tester.enterText(
        find.byKey(const ValueKey('lakeOfflineSearch')),
        text,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('every country starts folded, with its lake count', (
      tester,
    ) async {
      await openCountries([]);
      await pump(tester);
      expect(
        tester.getTopLeft(find.text('Austria')).dy,
        lessThan(tester.getTopLeft(find.text('Switzerland')).dy),
      );
      expect(find.text('2 lakes'), findsOneWidget);
      expect(find.text('3 lakes'), findsOneWidget);
      expect(find.text('Thunersee'), findsNothing);
    });

    testWidgets('an opened country shows its lakes and is remembered, apart '
        'from the 3D list', (tester) async {
      await openCountries([]);
      await pump(tester);
      await tester.tap(find.text('Switzerland'));
      await tester.pumpAndSettle();
      expect(find.text('Thunersee'), findsOneWidget);
      expect(find.text('Zeller See'), findsNothing);
      expect(
        prefs.getStringList(LakeListOpenCountriesNotifier.offlineStorageKey),
        ['CH'],
      );
      expect(
        prefs.getStringList(LakeListOpenCountriesNotifier.storageKey),
        isNull,
      );
    });

    testWidgets('a folded country says how many of its lakes are offline', (
      tester,
    ) async {
      await openCountries([]);
      await pump(
        tester,
        offline: {
          'ch-thun': LakeOfflineState.current,
          'ch-zurich': LakeOfflineState.outdated,
        },
      );
      expect(find.text('2 offline'), findsOneWidget);
    });

    testWidgets('a folded country tells of a stopped and a running download', (
      tester,
    ) async {
      await openCountries([]);
      await pump(
        tester,
        offline: {'ch-boden': LakeOfflineState.current},
        // The running one has a partial file too, and counts once.
        partial: {'ch-thun': 512, 'ch-zurich': 256},
        downloads: _Downloads(
          initial: {'ch-zurich': const LakeDownloadProgress(256, 1024)},
        ),
      );
      expect(find.text('1 offline · 2 unfinished'), findsOneWidget);
      expect(find.text('1 offline'), findsOneWidget, reason: 'Austria');
    });

    testWidgets('an unfinished download alone is told of too', (tester) async {
      await openCountries([]);
      await pump(tester, partial: {'ch-thun': 512});
      expect(find.text('1 unfinished'), findsOneWidget);
    });

    testWidgets('a search ignores accents, opens what it finds and leaves '
        'the stored countries alone', (tester) async {
      await openCountries([]);
      await pump(tester);
      await search(tester, 'zurich');
      expect(find.text('Zürichsee'), findsOneWidget);
      expect(find.text('Thunersee'), findsNothing);
      expect(find.text('Austria'), findsNothing);
      expect(
        prefs.getStringList(LakeListOpenCountriesNotifier.offlineStorageKey),
        isEmpty,
      );

      await tester.tap(find.byKey(const ValueKey('lakeOfflineClearSearch')));
      await tester.pumpAndSettle();
      expect(find.text('Zürichsee'), findsNothing);
      expect(find.text('Austria'), findsOneWidget);
    });

    testWidgets('a search for a country shows all its lakes', (tester) async {
      await openCountries([]);
      await pump(tester);
      await search(tester, 'austria');
      expect(find.text('Zeller See'), findsOneWidget);
      expect(find.text('Bodensee'), findsOneWidget);
      expect(find.text('Switzerland'), findsNothing);
    });

    testWidgets('a country folds among the results without being stored', (
      tester,
    ) async {
      await pump(tester);
      await search(tester, 'thun');
      await tester.tap(find.text('Switzerland'));
      await tester.pumpAndSettle();
      expect(find.text('Thunersee'), findsNothing);
      expect(
        prefs.getStringList(LakeListOpenCountriesNotifier.offlineStorageKey),
        ['CH'],
      );
    });

    testWidgets('a search that finds nothing says so', (tester) async {
      await pump(tester);
      await search(tester, 'xyz');
      expect(find.text('No lakes match your search'), findsOneWidget);
    });
  });
}

/// Downloads that record each action and answer as told, so the section's
/// buttons and messages can be checked without a store or a network.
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
