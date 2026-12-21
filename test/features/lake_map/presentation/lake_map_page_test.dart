import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_scene/scene.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/presentation/pages/lake_map_page.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/test_app.dart';
import 'lake_map_fixtures.dart';

void main() {
  const english = Locale('en');

  Future<List<Object>> overrides({bool pack = true}) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    return [
      sharedPreferencesProvider.overrideWithValue(prefs),
      lakePackManifestProvider.overrideWith(
        (ref) async => pack ? lakeManifest() : null,
      ),
      lakeLocatorProvider.overrideWith((ref) async => null),
      lakeKeptLocatorProvider.overrideWith((ref) async => null),
      lakeTileRepositoryProvider.overrideWith(
        (ref) async =>
            LakeTileRepository(cache: LakeTileCache(Directory.systemTemp)),
      ),
      lakeMeshPoolProvider.overrideWith((ref) async => null),
      // The real offline store would reach the device's cache folder.
      offlineLakesProvider.overrideWith((ref) async => null),
    ];
  }

  testWidgets('a lake missing from the pack says so', (tester) async {
    await tester.pumpWidget(
      testApp(
        locale: english,
        overrides: await overrides(pack: false),
        child: const LakeMapPage(waterId: 'ch-test'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No lake data is available.'), findsOneWidget);
  });

  testWidgets('without Flutter GPU the page explains instead of going blank', (
    tester,
  ) async {
    // The renderer's start is cached app-wide: one left pending by a test
    // that ended first (tests share an isolate in CI) would keep this page
    // starting for good. This drops it, and fails the next start as a
    // device without Flutter GPU does; a failed start is not cached.
    Scene.debugFailNextStaticResourcesLoad(
      UnsupportedError('Flutter GPU is not available'),
    );
    await tester.pumpWidget(
      testApp(
        locale: english,
        overrides: await overrides(),
        child: const LakeMapPage(waterId: 'ch-test'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Testsee'), findsOneWidget);
    expect(
      find.text('This device cannot draw the 3D lake map.'),
      findsOneWidget,
    );
  });
}
