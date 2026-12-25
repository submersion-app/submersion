import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/media/presentation/providers/video_quality_settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/scan_quality_section.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';

/// Which version of a server video Analyse reads (issue #6158).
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
          scanAtOriginalProvider.overrideWith(
            (ref) => ScanAtOriginalNotifier(prefs),
          ),
        ],
        child: const SingleChildScrollView(child: ScanQualitySection()),
      ),
    );
    await tester.pumpAndSettle();
  }

  final dropdown = find.byKey(const ValueKey('species_id_scan_quality'));

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  testWidgets('hidden where no video can have an original on a server', (
    tester,
  ) async {
    await pump(tester, videosHere: false);
    expect(dropdown, findsNothing);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('starts at the smaller copy, and stores each choice', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Scan videos at'), findsOneWidget);
    expect(find.text('Smaller copy'), findsOneWidget);
    await choose(tester, 'Original');
    expect(prefs.getBool(SettingsKeys.scanVideosAtOriginal), isTrue);
    expect(find.text('Original'), findsOneWidget);
    await choose(tester, 'Smaller copy');
    expect(prefs.getBool(SettingsKeys.scanVideosAtOriginal), isFalse);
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
