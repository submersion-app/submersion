import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/application/lake_offline_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_offline_store.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_offline_section.dart';

import '../../../helpers/test_app.dart';
import 'lake_map_fixtures.dart';

/// Records what the section asks for, and answers without a store.
class _Downloads extends LakeDownloadsNotifier {
  _Downloads({
    this.running = const {},
    this.failure,
    this.clearSucceeds = true,
  });

  final Map<String, LakeDownloadProgress> running;
  final LakeDownloadFailure? failure;
  final bool clearSucceeds;
  final calls = <String>[];

  @override
  Map<String, LakeDownloadProgress> build() => running;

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
    return true;
  }

  @override
  Future<bool> clearCache() async {
    calls.add('clear');
    return clearSucceeds;
  }
}

void main() {
  const english = Locale('en');

  List<Object> overrides({Map<String, LakeOfflineState> offline = const {}}) =>
      [
        lakePackManifestProvider.overrideWith((ref) async => lakeManifest()),
        lakeOfflineLakesProvider.overrideWith((ref) async => offline),
        lakeStorageUsageProvider.overrideWith(
          (ref) async => (cacheBytes: 2048, offlineBytes: 0),
        ),
      ];

  Widget page(List<Object> overrides) => testApp(
    locale: english,
    overrides: overrides,
    child: const SingleChildScrollView(child: LakeOfflineSection()),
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

  testWidgets('without a pack the section says so', (tester) async {
    await tester.pumpWidget(
      page([
        lakePackManifestProvider.overrideWith((ref) async => null),
        lakeOfflineLakesProvider.overrideWith(
          (ref) async => const <String, LakeOfflineState>{},
        ),
        lakeStorageUsageProvider.overrideWith(
          (ref) async => (cacheBytes: 0, offlineBytes: 0),
        ),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('No lake data is available.'), findsOneWidget);
  });

  testWidgets('confirming the removal removes that lake', (tester) async {
    final downloads = _Downloads();
    await tester.pumpWidget(
      page([
        ...overrides(offline: {'ch-test': LakeOfflineState.current}),
        lakeDownloadsProvider.overrideWith(() => downloads),
      ]),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lakeOfflineRemove_ch-test')));
    await tester.pumpAndSettle();
    expect(downloads.calls, isEmpty, reason: 'nothing before the answer');
    await tester.tap(find.widgetWithText(FilledButton, 'Remove offline copy'));
    await tester.pumpAndSettle();
    expect(downloads.calls, ['remove ch-test']);
  });

  for (final (failure, told) in [
    (null, false),
    (LakeDownloadFailure.cancelled, false),
    (LakeDownloadFailure.network, true),
  ]) {
    testWidgets('a download that ends with ${failure?.name ?? 'the lake'} '
        '${told ? 'says it failed' : 'shows no error'}', (tester) async {
      final downloads = _Downloads(failure: failure);
      await tester.pumpWidget(
        page([
          ...overrides(),
          lakeDownloadsProvider.overrideWith(() => downloads),
        ]),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('lakeOfflineDownload_ch-test')),
      );
      await tester.pumpAndSettle();
      expect(downloads.calls, ['download ch-test']);
      expect(
        find.textContaining('Testsee could not be downloaded'),
        told ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('a running download shows its progress and can be cancelled', (
    tester,
  ) async {
    final downloads = _Downloads(
      running: const {'ch-test': LakeDownloadProgress(1024, 4096)},
    );
    await tester.pumpWidget(
      page([
        ...overrides(),
        lakeDownloadsProvider.overrideWith(() => downloads),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('1.0 KB of 4.0 KB'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, 0.25);
    expect(
      find.byKey(const ValueKey('lakeOfflineDownload_ch-test')),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey('lakeOfflineCancel_ch-test')));
    expect(downloads.calls, ['cancel ch-test']);
  });

  for (final cleared in [true, false]) {
    testWidgets('clearing the cache says whether every tile went '
        '(${cleared ? 'all' : 'some in use'})', (tester) async {
      final downloads = _Downloads(clearSucceeds: cleared);
      await tester.pumpWidget(
        page([
          ...overrides(),
          lakeDownloadsProvider.overrideWith(() => downloads),
        ]),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('lakeOfflineClearCache')));
      await tester.pumpAndSettle();
      expect(downloads.calls, ['clear']);
      expect(
        find.text('Viewed lake tiles deleted'),
        cleared ? findsOneWidget : findsNothing,
      );
      expect(
        find.textContaining('Some lake tiles are in use'),
        cleared ? findsNothing : findsOneWidget,
      );
    });
  }

  testWidgets('a lake list that is still loading shows a spinner', (
    tester,
  ) async {
    final manifest = Completer<LakePackManifest?>();
    await tester.pumpWidget(
      page([
        ...overrides().skip(1),
        lakePackManifestProvider.overrideWith((ref) => manifest.future),
      ]),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    manifest.complete(lakeManifest());
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Testsee'), findsOneWidget);
  });
}
