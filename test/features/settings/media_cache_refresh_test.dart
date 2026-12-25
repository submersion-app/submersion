import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/services/storage/storage_category.dart';
import 'package:submersion/features/media/data/media_cache_settings.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/features/settings/presentation/providers/media_cache_settings_provider.dart';
import 'package:submersion/features/settings/presentation/providers/media_cache_usage_providers.dart';
import 'package:submersion/features/settings/presentation/providers/storage_usage_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/media_cache_settings_card.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Leaving the page while the cache card is still working (issue #6008): the
/// outcome is told and the shared figure measured all the same.
void main() {
  late SharedPreferences prefs;
  late int thumbBytes;
  late Completer<PoolClearResult> clearing;
  late Completer<void> trimming;
  late ProviderContainer container;

  final thumbs = storageCategorySizeProvider(
    StorageCategoryId.mediaCacheThumbs,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    thumbBytes = 500;
    container = ProviderContainer(
      overrides: [
        mediaCacheSettingsProvider.overrideWith(
          (ref) => MediaCacheSettingsNotifier(
            prefs,
            applyMemoryCap: (_) {},
            onEmptyDiskCache: () => clearing.future,
            onDiskCapChanged: () => trimming.future,
          ),
        ),
        imageCacheUsageProvider.overrideWith((ref) => 0),
        storageCategoriesProvider.overrideWithValue([
          StorageCategory(
            id: StorageCategoryId.mediaCacheThumbs,
            group: StorageGroup.mediaCache,
            measure: () async => thumbBytes,
          ),
        ]),
      ],
    );
    addTearDown(container.dispose);
  });

  /// Opens the card on a page of its own, over a page that stays.
  Future<NavigatorState> openCard(WidgetTester tester) async {
    // Here and not in setUp: a completer made outside the test's fake-async
    // zone completes in the real one, which no pump here reaches.
    clearing = Completer<PoolClearResult>();
    trimming = Completer<void>();
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: Text('settings')),
        ),
      ),
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(
            body: SingleChildScrollView(child: MediaCacheSettingsCard()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(container.read(thumbs).value, 500);
    return navigator;
  }

  testWidgets('a clear that ends after the page closed still reports and '
      'measures again', (tester) async {
    final navigator = await openCard(tester);
    await tester.tap(
      find.byKey(const ValueKey('media_disk_cache_empty_button')),
    );
    await tester.pump();
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.byType(MediaCacheSettingsCard), findsNothing);

    thumbBytes = 0;
    clearing.complete(const PoolClearResult(freedBytes: 500, complete: true));
    await tester.pumpAndSettle();

    expect(find.text('Thumbnail cache emptied, 500 B freed'), findsOneWidget);
    expect(await container.read(thumbs.future), 0);
  });

  testWidgets('a new disk size applied after the page closed is measured '
      'again', (tester) async {
    final navigator = await openCard(tester);
    final slider = tester.widget<Slider>(
      find.byKey(const ValueKey('media_disk_cache_slider')),
    );
    final value = kDiskCacheStepsMb.indexOf(256).toDouble();
    slider.onChanged!(value);
    slider.onChangeEnd!(value);
    await tester.pump();
    navigator.pop();
    await tester.pumpAndSettle();

    thumbBytes = 200;
    trimming.complete();
    await tester.pumpAndSettle();

    expect(await container.read(thumbs.future), 200);
  });
}
