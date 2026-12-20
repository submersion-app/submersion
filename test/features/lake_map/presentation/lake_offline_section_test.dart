import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/application/lake_offline_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_offline_section.dart';

import '../../../helpers/test_app.dart';
import 'lake_map_fixtures.dart';

void main() {
  const english = Locale('en');

  List<Object> overrides({
    Map<String, LakeOfflineState> offline = const {},
    Map<String, int> partial = const {},
  }) => [
    lakePackManifestProvider.overrideWith((ref) async => lakeManifest()),
    lakeOfflineLakesProvider.overrideWith((ref) async => offline),
    lakePartialDownloadsProvider.overrideWith((ref) async => partial),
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

  testWidgets('a stopped download can be resumed or removed', (tester) async {
    await tester.pumpWidget(page(overrides(partial: {'ch-test': 512})));
    await tester.pumpAndSettle();
    expect(find.text('512 B of 1 B'), findsOneWidget);
    expect(find.byKey(const ValueKey('lakeOfflineDownload_ch-test')), findsOne);
    await tester.tap(find.byKey(const ValueKey('lakeOfflineRemove_ch-test')));
    await tester.pumpAndSettle();
    expect(find.text('Remove Testsee?'), findsOneWidget);
  });

  testWidgets('without a pack the section says so', (tester) async {
    await tester.pumpWidget(
      page([
        lakePackManifestProvider.overrideWith((ref) async => null),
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
}
