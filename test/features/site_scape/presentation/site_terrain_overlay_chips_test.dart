import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/site_scape/presentation/overlay_bar_handle.dart';
import 'package:submersion/features/site_scape/presentation/site_terrain_overlay_chips.dart';

import '../../../helpers/test_app.dart';
import 'site_terrain_pane_test_support.dart';

void main() {
  const phone = Size(390, 844);
  const desktop = Size(1280, 800);
  final chips = find.byType(FilterChip);
  final handle = find.byType(OverlayBarHandle);

  Future<void> pump(WidgetTester tester, Size size) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          settingsProvider.overrideWith((ref) => TestSettingsNotifier()),
        ],
        child: const Align(
          alignment: Alignment.bottomCenter,
          child: SiteTerrainOverlayChips(),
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
}
