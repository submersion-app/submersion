import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/providers/video_quality_settings_providers.dart';
import 'package:submersion/features/media/presentation/widgets/play_originals_tile.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// When a server video opens at its original (issue #6158).
void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  Future<void> pump(
    WidgetTester tester, {
    bool videosHere = true,
    Locale locale = const Locale('en'),
  }) async {
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        locale: locale,
        overrides: [
          ...overrides,
          serverVideosHereProvider.overrideWith((ref) async => videosHere),
          playOriginalsProvider.overrideWith(
            (ref) => PlayOriginalsNotifier(prefs),
          ),
        ],
        child: const SingleChildScrollView(child: PlayOriginalsTile()),
      ),
    );
    await tester.pumpAndSettle();
  }

  final dropdown = find.byKey(const ValueKey('play_originals'));

  testWidgets('hidden where no video can have an original on a server', (
    tester,
  ) async {
    await pump(tester, videosHere: false);
    expect(dropdown, findsNothing);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('starts at Never, and stores each choice', (tester) async {
    await pump(tester);
    expect(find.text('Play originals'), findsOneWidget);
    expect(find.text('Never'), findsOneWidget);
    for (final (label, choice) in [
      ('On Wi-Fi', PlayOriginals.onWifi),
      ('Always', PlayOriginals.always),
      ('Never', PlayOriginals.never),
    ]) {
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
      expect(prefs.getString(SettingsKeys.playOriginals), choice.name);
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('fits a narrow phone in German at a large text size', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 800)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester, locale: const Locale('de'));
    expect(tester.takeException(), isNull);
    expect(dropdown, findsOneWidget);
  });
}
