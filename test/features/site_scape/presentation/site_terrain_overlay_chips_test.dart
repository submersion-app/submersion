import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/site_scape/presentation/overlay_bar_handle.dart';
import 'package:submersion/features/site_scape/presentation/overlay_bar_provider.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_overlay_chips.dart';

import '../../../helpers/test_app.dart';
import 'site_terrain_pane_test_support.dart';

void main() {
  const phone = Size(390, 844);
  const desktop = Size(1280, 800);
  final chips = find.byType(FilterChip);
  final handle = find.byType(OverlayBarHandle);

  Future<void> pump(
    WidgetTester tester,
    Size size, {
    bool insideScrollingPage = false,
    SharedPreferences? prefs,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          settingsProvider.overrideWith((ref) => TestSettingsNotifier()),
          if (prefs != null)
            overlayBarOpenProvider.overrideWith(
              (ref) => OverlayBarOpenNotifier(prefs),
            ),
        ],
        child: Align(
          alignment: Alignment.bottomCenter,
          child: SiteTerrainOverlayChips(
            insideScrollingPage: insideScrollingPage,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the buttons start folded on a phone, either way up', (
    tester,
  ) async {
    await pump(tester, phone);
    expect(chips, findsNothing);
    await pump(tester, phone.flipped);
    expect(chips, findsNothing);
    expect(find.byTooltip('Show the overlay buttons'), findsOneWidget);
  });

  testWidgets('the buttons start open on a large screen', (tester) async {
    await pump(tester, desktop);
    expect(chips, findsNWidgets(5));
    expect(find.byTooltip('Hide the overlay buttons'), findsOneWidget);
  });

  testWidgets('a tap on the grip unfolds them and folds them again', (
    tester,
  ) async {
    await pump(tester, phone);
    await tester.tap(handle);
    await tester.pumpAndSettle();
    expect(chips, findsNWidgets(5));
    await tester.tap(handle);
    await tester.pumpAndSettle();
    expect(chips, findsNothing);
  });

  testWidgets('a swipe up unfolds them, a swipe down folds them', (
    tester,
  ) async {
    await pump(tester, phone);
    await tester.drag(handle, const Offset(0, 40));
    await tester.pumpAndSettle();
    expect(chips, findsNothing, reason: 'already folded');
    await tester.drag(handle, const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(chips, findsNWidgets(5));
    await tester.drag(handle, const Offset(0, 60));
    await tester.pumpAndSettle();
    expect(chips, findsNothing);
  });

  testWidgets('one swipe acts once, even if the finger drifts back', (
    tester,
  ) async {
    await pump(tester, phone);
    final finger = await tester.startGesture(tester.getCenter(handle));
    for (final dy in [-30.0, -30.0, 30.0, 30.0]) {
      await finger.moveBy(Offset(0, dy));
      await tester.pump();
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(chips, findsNWidgets(5));
  });

  testWidgets('inside a scrolling page a swipe is left to the page', (
    tester,
  ) async {
    await pump(tester, phone, insideScrollingPage: true);
    await tester.drag(handle, const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(chips, findsNothing);
    await tester.tap(handle);
    await tester.pumpAndSettle();
    expect(chips, findsNWidgets(5));
  });

  testWidgets('the choice is kept on the device', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await pump(tester, phone, prefs: prefs);
    await tester.tap(handle);
    await tester.pumpAndSettle();
    expect(prefs.getBool(OverlayBarOpenNotifier.storageKey), isTrue);
    expect(OverlayBarOpenNotifier(prefs).state, isTrue);
  });
}
