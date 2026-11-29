import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/species_id/data/pack/species_pack_store.dart';
import 'package:submersion/features/species_id/domain/entities/box_limit.dart';
import 'package:submersion/features/species_id/domain/entities/species_pack_manifest.dart';
import 'package:submersion/features/species_id/presentation/providers/box_limit_provider.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/box_limit_section.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';
import '../domain/manifest_fixture.dart';

/// The diver's limit on the animals one photo or video frame yields.
void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  InstalledPack pack({int maxBoxes = 8}) => InstalledPack(
    manifest: SpeciesPackManifest.parse(
      // A format 1 pack's limit is its one detector's.
      manifestJson((m) {
        (m['detector']! as Map)['maxBoxes'] = maxBoxes;
      }),
    ),
    directory: '/pack',
    detectorPaths: const ['/pack/detector.mlpackage'],
    classifierPath: '/pack/classifier.mlpackage',
  );

  Future<void> pump(WidgetTester tester, InstalledPack? installed) async {
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          installedSpeciesPackProvider.overrideWith((ref) async => installed),
          boxLimitNotifierProvider.overrideWith(
            (ref) => BoxLimitNotifier(prefs),
          ),
        ],
        child: const SingleChildScrollView(child: BoxLimitSection()),
      ),
    );
    await tester.pumpAndSettle();
  }

  final dropdown = find.byKey(const ValueKey('species_id_box_limit'));

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  group('BoxLimitNotifier', () {
    test('unset reads as the pack\'s own', () {
      expect(BoxLimitNotifier(prefs).state, isNull);
    });

    test('a limit persists, and clearing it removes it', () async {
      final notifier = BoxLimitNotifier(prefs);

      await notifier.setLimit(16);
      expect(prefs.getInt(SettingsKeys.speciesIdBoxLimit), 16);
      expect(BoxLimitNotifier(prefs).state, 16);

      await notifier.setLimit(null);
      expect(prefs.containsKey(SettingsKeys.speciesIdBoxLimit), isFalse);
      expect(BoxLimitNotifier(prefs).state, isNull);
    });

    test('a stored limit out of range reads as the pack\'s own', () async {
      await prefs.setInt(SettingsKeys.speciesIdBoxLimit, 500);
      expect(BoxLimitNotifier(prefs).state, isNull);
    });

    test('a limit out of range is refused, and nothing changes', () async {
      final notifier = BoxLimitNotifier(prefs);

      expect(() => notifier.setLimit(0), throwsArgumentError);
      expect(() => notifier.setLimit(-1), throwsArgumentError);
      expect(() => notifier.setLimit(maxBoxLimit + 1), throwsArgumentError);
      expect(notifier.state, isNull);
      expect(prefs.containsKey(SettingsKeys.speciesIdBoxLimit), isFalse);
    });

    test('unstored, it holds what it was given and writes nothing', () async {
      final notifier = BoxLimitNotifier.unstored(null);
      await notifier.setLimit(12);
      expect(notifier.state, 12);
      expect(prefs.containsKey(SettingsKeys.speciesIdBoxLimit), isFalse);
    });
  });

  testWidgets('hidden with no model installed', (tester) async {
    await pump(tester, null);
    expect(dropdown, findsNothing);
  });

  testWidgets('shows the pack\'s own limit as the default', (tester) async {
    await pump(tester, pack());

    expect(find.text('Animals per photo or frame'), findsOneWidget);
    expect(find.text('Model default (8)'), findsOneWidget);
  });

  testWidgets('a limit chosen is stored, and the default clears it', (
    tester,
  ) async {
    await pump(tester, pack());

    await choose(tester, '16');
    expect(prefs.getInt(SettingsKeys.speciesIdBoxLimit), 16);
    expect(find.text('16'), findsOneWidget);

    await choose(tester, 'Model default (8)');
    expect(prefs.containsKey(SettingsKeys.speciesIdBoxLimit), isFalse);
  });

  testWidgets('a stored limit shows as chosen', (tester) async {
    await prefs.setInt(SettingsKeys.speciesIdBoxLimit, 24);
    await pump(tester, pack());

    expect(find.text('24'), findsOneWidget);
    expect(find.text('Model default (8)'), findsNothing);
  });

  testWidgets('a pack with another limit shows its own as the default', (
    tester,
  ) async {
    await pump(tester, pack(maxBoxes: 12));

    expect(find.text('Model default (12)'), findsOneWidget);
  });

  testWidgets('fits a phone width at the largest text size', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await pump(tester, pack());

    expect(tester.takeException(), isNull);
    expect(dropdown, findsOneWidget);
  });
}
