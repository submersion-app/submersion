import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/settings/domain/data_health/feature_health.dart';
import 'package:submersion/features/settings/presentation/providers/data_health_providers.dart';
import 'package:submersion/core/providers/account_providers.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_provider_adapter.dart';
import 'package:submersion/core/services/accounts/account_provider_registry.dart';
import 'package:submersion/core/services/accounts/connected_account.dart'
    as domain;
import 'package:submersion/core/services/storage/storage_category.dart';
import 'package:submersion/features/media/data/media_cache_settings.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/features/settings/presentation/pages/connected_accounts_page.dart';
import 'package:submersion/features/media_store/presentation/widgets/photos_advanced_section.dart';
import 'package:submersion/features/settings/presentation/widgets/media_cache_settings_card.dart';
import 'package:submersion/features/settings/presentation/providers/media_badge_settings_provider.dart';
import 'package:submersion/features/settings/presentation/providers/media_cache_settings_provider.dart';
import 'package:submersion/features/settings/presentation/providers/media_cache_usage_providers.dart';
import 'package:submersion/features/settings/presentation/providers/storage_usage_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../helpers/test_database.dart';

class _FixedStatusAdapter extends AccountProviderAdapter {
  _FixedStatusAdapter(this.kind, this.result);

  @override
  final AccountKind kind;
  final AccountStatus result;

  @override
  Future<AccountStatus> status(domain.ConnectedAccount account) async => result;

  @override
  Future<void> disconnect(domain.ConnectedAccount account) async {}
}

/// Records the automatic color correction switch (issue #3520); every other
/// SettingsNotifier member is unused here.
class _ColorSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _ColorSettingsNotifier() : super(const AppSettings());

  @override
  Future<void> get initialLoad async {}

  @override
  Future<void> setAutoColorCorrection(bool value) async =>
      state = state.copyWith(autoColorCorrection: value);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;

  /// Memory sizes the hub asked the image cache to take, recorded instead
  /// of applied: the real cache is process-wide.
  late List<int> appliedMemoryBytes;

  /// How often the hub asked for the thumbnail cache to be emptied.
  late int emptied;

  /// What the stand-in clear does; a test swaps in one that fails.
  late Future<PoolClearResult> Function() emptyDiskCache;

  /// Decoded image bytes the card reports in memory (issue #6008).
  late int memoryInUse;

  /// Thumbnail pool bytes the card reports, null for unmeasured.
  late int? diskInUse;

  /// How often the card measured the thumbnail pool.
  late int diskMeasured;

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    appliedMemoryBytes = [];
    emptied = 0;
    emptyDiskCache = () async {
      emptied++;
      return const PoolClearResult(freedBytes: 0, complete: true);
    };
    memoryInUse = 0;
    diskInUse = null;
    diskMeasured = 0;
  });

  tearDown(() => tearDownTestDatabase());

  Widget app(Widget home) => ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      mediaCacheSettingsProvider.overrideWith(
        (ref) => MediaCacheSettingsNotifier(
          prefs,
          applyMemoryCap: appliedMemoryBytes.add,
          onEmptyDiskCache: () => emptyDiskCache(),
        ),
      ),
      imageCacheUsageProvider.overrideWith((ref) => memoryInUse),
      thumbnailCacheUsageProvider.overrideWith((ref) async {
        diskMeasured++;
        return diskInUse;
      }),
      accountProviderRegistryProvider.overrideWithValue(
        AccountProviderRegistry([
          _FixedStatusAdapter(AccountKind.s3, AccountStatus.needsSignIn),
        ]),
      ),
    ],
    child: MaterialApp(
      // Pinned: the assertions match English strings.
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );

  testWidgets('the automatic color correction switch is off and turns on', (
    tester,
  ) async {
    final notifier = _ColorSettingsNotifier();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsProvider.overrideWith((ref) => notifier),
          mediaCacheSettingsProvider.overrideWith(
            (ref) => MediaCacheSettingsNotifier(
              prefs,
              applyMemoryCap: appliedMemoryBytes.add,
              onEmptyDiskCache: () => emptyDiskCache(),
            ),
          ),
          accountProviderRegistryProvider.overrideWithValue(
            AccountProviderRegistry(const []),
          ),
          // The Network sources row marks itself from the media health.
          mediaHealthProvider.overrideWithValue(
            pickHealth(DataFeature.media, const []),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: PhotosAdvancedSection(attached: false),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final tile = find.widgetWithText(
      SwitchListTile,
      'Automatic color correction',
    );
    await tester.scrollUntilVisible(tile, 200);
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    await tester.tap(tile);
    await tester.pump();
    expect(notifier.state.autoColorCorrection, isTrue);
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
  });

  testWidgets('the tag badges switch is on and turns off (issue #4218)', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsProvider.overrideWith((ref) => _ColorSettingsNotifier()),
          mediaCacheSettingsProvider.overrideWith(
            (ref) => MediaCacheSettingsNotifier(
              prefs,
              applyMemoryCap: appliedMemoryBytes.add,
              onEmptyDiskCache: () => emptyDiskCache(),
            ),
          ),
          accountProviderRegistryProvider.overrideWithValue(
            AccountProviderRegistry(const []),
          ),
          // The Network sources row marks itself from the media health.
          mediaHealthProvider.overrideWithValue(
            pickHealth(DataFeature.media, const []),
          ),
          mediaTagBadgesProvider.overrideWith(
            (ref) => MediaTagBadgesNotifier(prefs),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: PhotosAdvancedSection(attached: false),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final tile = find.widgetWithText(
      SwitchListTile,
      'Show tag badges on thumbnails',
    );
    await tester.scrollUntilVisible(tile, 200);
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    await tester.tap(tile);
    await tester.pump();
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    expect(prefs.getBool(SettingsKeys.mediaTagBadges), isFalse);
  });

  testWidgets('the cache settings lead to the full storage usage, measured '
      'afresh on the way (issue #6008)', (tester) async {
    var measured = 0;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const Scaffold(
            body: SingleChildScrollView(
              child: PhotosAdvancedSection(attached: false),
            ),
          ),
        ),
        GoRoute(
          path: '/settings/storage-usage',
          builder: (context, state) =>
              const Scaffold(body: Text('storage usage page')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsProvider.overrideWith((ref) => _ColorSettingsNotifier()),
          mediaCacheSettingsProvider.overrideWith(
            (ref) => MediaCacheSettingsNotifier(
              prefs,
              applyMemoryCap: appliedMemoryBytes.add,
              onEmptyDiskCache: () => emptyDiskCache(),
            ),
          ),
          imageCacheUsageProvider.overrideWith((ref) => 0),
          // The shared figure Storage usage shows as Thumbnails.
          storageCategoriesProvider.overrideWithValue([
            StorageCategory(
              id: StorageCategoryId.mediaCacheThumbs,
              group: StorageGroup.mediaCache,
              measure: () async => ++measured,
            ),
          ]),
          accountProviderRegistryProvider.overrideWithValue(
            AccountProviderRegistry(const []),
          ),
          mediaHealthProvider.overrideWithValue(
            pickHealth(DataFeature.media, const []),
          ),
        ],
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();

    final tile = find.byKey(const Key('media-storage-usage'));
    await tester.scrollUntilVisible(tile, 200);
    expect(
      find.descendant(of: tile, matching: find.text('Show full storage usage')),
      findsOneWidget,
    );
    final before = measured;
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('storage usage page'), findsOneWidget);
    expect(measured, before + 1);
  });

  testWidgets('connected accounts page lists an account with status', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      final repo = container.read(connectedAccountsRepositoryProvider);
      await repo.create(kind: AccountKind.s3, label: 'My MinIO');
    });

    await tester.pumpWidget(app(const ConnectedAccountsPage()));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();

    expect(find.text('My MinIO'), findsOneWidget);
    expect(find.textContaining('Not signed in on this device'), findsOneWidget);
  });

  testWidgets('connected accounts page shows the empty state', (tester) async {
    await tester.pumpWidget(app(const ConnectedAccountsPage()));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();

    expect(find.text('No accounts connected yet'), findsOneWidget);
  });

  // Issue #3337.
  group('cache sizes', () {
    Slider slider(WidgetTester tester, String key) =>
        tester.widget<Slider>(find.byKey(ValueKey(key)));

    /// Drags [key]'s slider to the stop for [mb] and lets go.
    void release(WidgetTester tester, String key, List<int> steps, int mb) {
      final value = steps.indexOf(mb).toDouble();
      slider(tester, key).onChanged!(value);
      slider(tester, key).onChangeEnd!(value);
    }

    Future<void> pumpHub(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(const _CacheHost()));
      await tester.pump();
    }

    testWidgets('both sliders show the defaults on their seven stops', (
      tester,
    ) async {
      await pumpHub(tester);

      final memory = slider(tester, 'media_memory_cache_slider');
      final disk = slider(tester, 'media_disk_cache_slider');
      expect(memory.divisions, kMemoryCacheStepsMb.length - 1);
      expect(disk.divisions, kDiskCacheStepsMb.length - 1);
      expect(memory.value, kMemoryCacheStepsMb.indexOf(128));
      expect(disk.value, kDiskCacheStepsMb.indexOf(512));
      expect(find.text('128 MB'), findsOneWidget);
      expect(find.text('512 MB'), findsOneWidget);
    });

    testWidgets('moving the memory slider stores the size and applies it', (
      tester,
    ) async {
      await pumpHub(tester);

      release(tester, 'media_memory_cache_slider', kMemoryCacheStepsMb, 1024);
      await tester.pump();

      expect(prefs.getInt(kMediaMemoryCacheMbKey), 1024);
      expect(appliedMemoryBytes, [1024 * 1024 * 1024]);
      expect(find.text('1 GB'), findsOneWidget);
    });

    testWidgets('moving the disk slider stores the size', (tester) async {
      await pumpHub(tester);

      release(tester, 'media_disk_cache_slider', kDiskCacheStepsMb, 16384);
      await tester.pump();

      expect(prefs.getInt(kMediaDiskCacheMbKey), 16384);
      expect(find.text('16 GB'), findsOneWidget);
    });

    testWidgets('a stop passed mid-drag is shown but not stored', (
      tester,
    ) async {
      await pumpHub(tester);

      slider(tester, 'media_disk_cache_slider').onChanged!(
        kDiskCacheStepsMb.indexOf(256).toDouble(),
      );
      await tester.pump();

      expect(find.text('256 MB'), findsOneWidget);
      expect(prefs.getInt(kMediaDiskCacheMbKey), isNull);

      release(tester, 'media_disk_cache_slider', kDiskCacheStepsMb, 2048);
      await tester.pump();

      expect(prefs.getInt(kMediaDiskCacheMbKey), 2048);
      expect(find.text('2 GB'), findsOneWidget);
    });
  });

  // Issue #3337 follow-up.
  group('empty cache button', () {
    final button = find.byKey(const ValueKey('media_disk_cache_empty_button'));

    Future<void> pumpHub(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(const _CacheHost()));
      await tester.pump();
    }

    testWidgets('sits to the right of the disk cache slider', (tester) async {
      await pumpHub(tester);

      final slider = find.byKey(const ValueKey('media_disk_cache_slider'));
      expect(button, findsOneWidget);
      expect(
        tester.getTopLeft(button).dx,
        greaterThanOrEqualTo(tester.getTopRight(slider).dx),
      );
      expect(
        tester.getCenter(button).dy,
        moreOrLessEquals(tester.getCenter(slider).dy, epsilon: 1),
      );
    });

    testWidgets('is an outlined button with an icon and a label, like Test '
        'Connection on the network page', (tester) async {
      await pumpHub(tester);

      expect(tester.widget(button), isA<OutlinedButton>());
      expect(
        find.descendant(of: button, matching: find.text('Empty cache')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: button, matching: find.byType(Icon)),
        findsOneWidget,
      );
    });

    testWidgets('the memory slider is as wide as the disk slider, though it '
        'has no button', (tester) async {
      await pumpHub(tester);

      final memory = tester.getRect(
        find.byKey(const ValueKey('media_memory_cache_slider')),
      );
      final disk = tester.getRect(
        find.byKey(const ValueKey('media_disk_cache_slider')),
      );
      expect(memory.width, disk.width);
      expect(memory.left, disk.left);
      // Only one button can be pressed or read out.
      expect(find.bySubtype<OutlinedButton>().hitTestable(), findsOneWidget);
    });

    testWidgets('empties the cache and says so', (tester) async {
      await pumpHub(tester);

      await tester.tap(button);
      await tester.pump();

      expect(emptied, 1);
      expect(find.text('Thumbnail cache emptied'), findsOneWidget);
    });

    testWidgets('says when the cache could not be emptied', (tester) async {
      emptyDiskCache = () async => throw StateError('no cache database');
      await pumpHub(tester);

      await tester.tap(button);
      await tester.pump();

      expect(find.text('Could not empty the thumbnail cache'), findsOneWidget);
    });
  });

  // Issue #6008.
  group('cache usage', () {
    const mb = 1024 * 1024;
    final button = find.byKey(const ValueKey('media_disk_cache_empty_button'));
    final memoryUsage = find.byKey(const ValueKey('media_memory_cache_usage'));
    final diskUsage = find.byKey(const ValueKey('media_disk_cache_usage'));

    Future<void> pumpHub(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(const _CacheHost()));
      await tester.pump();
    }

    testWidgets('each slider says what its cache holds now', (tester) async {
      memoryInUse = 45 * mb;
      diskInUse = 180 * mb;
      await pumpHub(tester);

      expect(tester.widget<Text>(memoryUsage).data, 'In use: 45 MB');
      expect(tester.widget<Text>(diskUsage).data, 'In use: 180 MB');
      // The size each may grow to stays where it was.
      expect(find.text('128 MB'), findsOneWidget);
      expect(find.text('512 MB'), findsOneWidget);
    });

    testWidgets('leaves the disk line out while it cannot be measured', (
      tester,
    ) async {
      await pumpHub(tester);

      expect(memoryUsage, findsOneWidget);
      expect(diskUsage, findsNothing);
    });

    testWidgets('the subtitles say what each cache leaves out', (tester) async {
      await pumpHub(tester);

      expect(
        find.textContaining('Emptied when the app closes.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('images from network sources such as Synology'),
        findsOneWidget,
      );
    });

    testWidgets('emptying says how much was freed and measures again', (
      tester,
    ) async {
      // The card last showed more than the clear finds: the clear's own
      // figure is the one named (issue #6008).
      diskInUse = 500 * mb;
      emptyDiskCache = () async {
        emptied++;
        diskInUse = 0;
        return const PoolClearResult(freedBytes: 180 * mb, complete: true);
      };
      await pumpHub(tester);
      expect(diskMeasured, 1);

      await tester.tap(button);
      await tester.pump();
      await tester.pump();

      expect(
        find.text('Thumbnail cache emptied, 180 MB freed'),
        findsOneWidget,
      );
      expect(diskMeasured, 2);
      expect(tester.widget<Text>(diskUsage).data, 'In use: 0 B');
    });

    testWidgets('a locked file that survived is reported, and the usage '
        'says it is not counted', (tester) async {
      diskInUse = 180 * mb;
      emptyDiskCache = () async {
        emptied++;
        diskInUse = 0;
        return const PoolClearResult(freedBytes: 170 * mb, complete: false);
      };
      await pumpHub(tester);

      await tester.tap(button);
      await tester.pump();
      await tester.pump();

      expect(
        find.text(
          'Some thumbnails are still in use and could not be removed. Try '
          'again later.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('freed'), findsNothing);
      // The index is empty, so the pool is measured again all the same.
      expect(diskMeasured, 2);
      expect(
        tester.widget<Text>(diskUsage).data,
        'In use: 0 B, plus thumbnails that could not be removed',
      );
    });

    testWidgets('a complete empty after a partial one drops the note', (
      tester,
    ) async {
      diskInUse = 180 * mb;
      var complete = false;
      emptyDiskCache = () async {
        diskInUse = 0;
        return PoolClearResult(freedBytes: 0, complete: complete);
      };
      await pumpHub(tester);

      await tester.tap(button);
      await tester.pump();
      await tester.pump();
      complete = true;
      await tester.tap(button);
      await tester.pump();
      await tester.pump();

      expect(tester.widget<Text>(diskUsage).data, 'In use: 0 B');
    });

    testWidgets('the button waits for a running empty, so two cannot race', (
      tester,
    ) async {
      final running = Completer<PoolClearResult>();
      emptyDiskCache = () {
        emptied++;
        return running.future;
      };
      await pumpHub(tester);

      await tester.tap(button);
      await tester.pump();
      expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
      await tester.tap(button, warnIfMissed: false);
      await tester.pump();
      expect(emptied, 1);

      running.complete(const PoolClearResult(freedBytes: 0, complete: true));
      await tester.pump();
      await tester.pump();
      expect(tester.widget<OutlinedButton>(button).onPressed, isNotNull);
    });

    testWidgets('a second tap names no amount', (tester) async {
      diskInUse = 180 * mb;
      var freed = 180 * mb;
      emptyDiskCache = () async {
        final result = PoolClearResult(freedBytes: freed, complete: true);
        freed = 0;
        return result;
      };
      await pumpHub(tester);

      await tester.tap(button);
      await tester.pump();
      expect(
        find.text('Thumbnail cache emptied, 180 MB freed'),
        findsOneWidget,
      );
      await tester.tap(button);
      await tester.pump();

      expect(find.text('Thumbnail cache emptied'), findsOneWidget);
      expect(find.textContaining('freed'), findsNothing);
    });

    testWidgets('opening the card measures the shared figure afresh', (
      tester,
    ) async {
      var measured = 0;
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          mediaCacheSettingsProvider.overrideWith(
            (ref) => MediaCacheSettingsNotifier(
              prefs,
              applyMemoryCap: appliedMemoryBytes.add,
            ),
          ),
          imageCacheUsageProvider.overrideWith((ref) => 0),
          storageCategoriesProvider.overrideWithValue([
            StorageCategory(
              id: StorageCategoryId.mediaCacheThumbs,
              group: StorageGroup.mediaCache,
              measure: () async => ++measured * mb,
            ),
          ]),
        ],
      );
      addTearDown(container.dispose);
      // Storage usage measured earlier and keeps that figure.
      await container.read(
        storageCategorySizeProvider(StorageCategoryId.mediaCacheThumbs).future,
      );

      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: _CacheHost(),
          ),
        ),
      );
      // First frame, then the refresh it schedules, then the new figure.
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(tester.widget<Text>(diskUsage).data, 'In use: 2.0 MB');
      // The page that keeps it sees the same, fresh figure.
      expect(
        container
            .read(
              storageCategorySizeProvider(StorageCategoryId.mediaCacheThumbs),
            )
            .value,
        2 * mb,
      );
    });

    testWidgets('an empty pool is emptied without a freed size', (
      tester,
    ) async {
      diskInUse = 0;
      await pumpHub(tester);

      await tester.tap(button);
      await tester.pump();

      expect(find.text('Thumbnail cache emptied'), findsOneWidget);
    });

    testWidgets('a failed empty measures nothing again', (tester) async {
      diskInUse = 180 * mb;
      emptyDiskCache = () async => throw StateError('no cache database');
      await pumpHub(tester);

      await tester.tap(button);
      await tester.pump();
      await tester.pump();

      expect(find.text('Could not empty the thumbnail cache'), findsOneWidget);
      expect(diskMeasured, 1);
    });

    testWidgets('a new memory size reads the image cache again', (
      tester,
    ) async {
      memoryInUse = 120 * mb;
      await pumpHub(tester);
      expect(tester.widget<Text>(memoryUsage).data, 'In use: 120 MB');

      // Lowering the size evicts down to it at once.
      memoryInUse = 60 * mb;
      final slider = tester.widget<Slider>(
        find.byKey(const ValueKey('media_memory_cache_slider')),
      );
      final value = kMemoryCacheStepsMb.indexOf(64).toDouble();
      slider.onChanged!(value);
      slider.onChangeEnd!(value);
      await tester.pump();
      await tester.pump();

      expect(tester.widget<Text>(memoryUsage).data, 'In use: 60 MB');
    });

    testWidgets('a new disk size measures the pool again', (tester) async {
      diskInUse = 600 * mb;
      await pumpHub(tester);

      diskInUse = 256 * mb;
      final slider = tester.widget<Slider>(
        find.byKey(const ValueKey('media_disk_cache_slider')),
      );
      final value = kDiskCacheStepsMb.indexOf(256).toDouble();
      slider.onChanged!(value);
      slider.onChangeEnd!(value);
      await tester.pump();
      await tester.pump();

      expect(diskMeasured, 2);
      expect(tester.widget<Text>(diskUsage).data, 'In use: 256 MB');
    });
  });
}

/// The cache card as the Photos page's Advanced section hosts it.
class _CacheHost extends StatelessWidget {
  const _CacheHost();

  @override
  Widget build(BuildContext context) => const Scaffold(
    body: SingleChildScrollView(
      child: Padding(
        padding: EdgeInsets.all(16),
        child: MediaCacheSettingsCard(),
      ),
    ),
  );
}
