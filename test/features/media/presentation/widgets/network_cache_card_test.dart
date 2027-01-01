// Widget tests for the Cache management card (Phase 3c, Task 8).
//
// Adapted from plan
// `docs/design/plans/2026-04-28-media-source-extension-phase3c.md`
// Task 8. The hand-rolled `_StubDiag` mirrors the pattern in
// `network_sources_providers_test.dart` (Phase 3c Task 5): implementing
// `CachedNetworkImageDiagnostics` directly is supported because the only
// public surface used by the card is `cacheSize()` / `clearCache()`.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/services/storage/storage_category.dart';
import 'package:submersion/features/media/data/services/cached_network_image_diagnostics.dart';
import 'package:submersion/features/media/presentation/providers/network_sources_providers.dart';
import 'package:submersion/features/media/presentation/widgets/network_cache_card.dart';
import 'package:submersion/features/settings/presentation/providers/storage_usage_providers.dart';

import '../../../../helpers/l10n_test_helpers.dart';

class _StubDiag implements CachedNetworkImageDiagnostics {
  _StubDiag({required this.initialSize});
  int initialSize;
  bool cleared = false;

  /// Holds the clear open until completed, where a test sets it.
  Completer<void>? clearing;
  @override
  Future<int> cacheSize() async => cleared ? 0 : initialSize;
  @override
  Future<void> clearCache() async {
    await clearing?.future;
    cleared = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} not stubbed');
}

Widget _wrap(_StubDiag diag) => ProviderScope(
  overrides: [cachedNetworkImageDiagnosticsProvider.overrideWithValue(diag)],
  child: localizedMaterialApp(
    locale: const Locale('en'),
    home: const Scaffold(body: NetworkCacheCard()),
  ),
);

void main() {
  testWidgets('says what the cache holds and why it has no size to set '
      '(issue #6008)', (tester) async {
    await tester.pumpWidget(_wrap(_StubDiag(initialSize: 0)));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Images loaded from URLs, manifest feeds and Synology shares. Old '
        'entries are removed on their own after a while, so there is no size '
        'to set here.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('shows the human-formatted cache size', (tester) async {
    await tester.pumpWidget(_wrap(_StubDiag(initialSize: 1024 * 1024 * 5)));
    await tester.pumpAndSettle();
    expect(find.textContaining('5.0 MB'), findsOneWidget);
  });

  testWidgets('clear cache empties cache and refreshes', (tester) async {
    final diag = _StubDiag(initialSize: 4096);
    await tester.pumpWidget(_wrap(diag));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Clear cache'));
    await tester.pumpAndSettle();
    // Confirm
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();

    expect(diag.cleared, true);
    expect(find.textContaining('0 B'), findsOneWidget);
  });

  // Issue #6008: Storage usage keeps its figures for the session.
  testWidgets('a clear that ends after the page closed still measures the '
      'network images on Storage usage again', (tester) async {
    final diag = _StubDiag(initialSize: 4096)..clearing = Completer<void>();
    final container = ProviderContainer(
      overrides: [
        cachedNetworkImageDiagnosticsProvider.overrideWithValue(diag),
        storageCategoriesProvider.overrideWithValue([
          StorageCategory(
            id: StorageCategoryId.networkImages,
            group: StorageGroup.caches,
            measure: diag.cacheSize,
          ),
        ]),
      ],
    );
    addTearDown(container.dispose);
    final size = storageCategorySizeProvider(StorageCategoryId.networkImages);
    expect(await container.read(size.future), 4096);

    Widget page(Widget body) => UncontrolledProviderScope(
      container: container,
      child: localizedMaterialApp(
        locale: const Locale('en'),
        home: Scaffold(body: body),
      ),
    );
    await tester.pumpWidget(page(const NetworkCacheCard()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear cache'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(page(const Text('elsewhere')));

    diag.clearing!.complete();
    await tester.pumpAndSettle();

    expect(find.text('Cache cleared'), findsOneWidget);
    expect(await container.read(size.future), 0);
  });

  testWidgets('renders shimmer/loading row while size lookup is running', (
    tester,
  ) async {
    final diag = _StubDiag(initialSize: 0);
    await tester.pumpWidget(_wrap(diag));
    expect(find.text('Calculating cache size…'), findsOneWidget);
  });
}
