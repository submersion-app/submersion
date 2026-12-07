import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/presentation/widgets/ocean_background.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/router/global_search_location.dart';
import 'package:submersion/core/theme/contrast_ratio.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_search_button.dart';
import 'package:submersion/features/global_search/presentation/providers/global_search_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

const _label = 'Search dives, sites, buddies, gear';

/// The button alone in a slot [slotWidth] wide on the ocean, under a router
/// that knows global search.
Future<ProviderContainer> _pump(
  WidgetTester tester, {
  required double slotWidth,
}) async {
  tester.view.physicalSize = const Size(1300, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: Center(
            child: OceanBackground(
              child: SizedBox(
                width: slotWidth,
                height: 80,
                child: const Center(child: HeroSearchButton()),
              ),
            ),
          ),
        ),
      ),
      GoRoute(
        path: kGlobalSearchLocation,
        builder: (_, _) => const Scaffold(body: Text('search page')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pump();
  return container;
}

/// Lets the push to search finish; the ocean animates forever, so
/// pumpAndSettle would not return.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The tooltip on the platform under test: the label, with global search's
/// key (Cmd/Ctrl+F, #5230) where there is a keyboard.
String _expectedTooltip() => switch (defaultTargetPlatform) {
  TargetPlatform.macOS => '$_label (Cmd+F)',
  TargetPlatform.windows || TargetPlatform.linux => '$_label (Ctrl+F)',
  _ => _label,
};

void main() {
  // Issue #5475: the banner shows the magnifying glass at every size; the
  // pill that named what search finds is gone.
  for (final width in [100.0, 280.0, 900.0]) {
    testWidgets('a $width point slot shows the search icon, 44 drawn', (
      tester,
    ) async {
      await _pump(tester, slotWidth: width);
      expect(find.text(_label), findsNothing);
      expect(find.byIcon(Icons.search), findsOneWidget);
      // Drawn 44 square; Material pads the tap target out to 48.
      final glass = find.descendant(
        of: find.byType(HeroSearchButton),
        matching: find.byType(Material),
      );
      expect(tester.getSize(glass.first), const Size.square(44));
      expect(
        tester.getSize(find.byType(HeroSearchButton)),
        const Size.square(48),
      );
    });
  }

  testWidgets('tapping the icon opens search with the caret in its field', (
    tester,
  ) async {
    final container = await _pump(tester, slotWidth: 420);
    await tester.tap(find.byType(HeroSearchButton));
    await _settle(tester);
    expect(find.text('search page'), findsOneWidget);
    expect(container.read(globalSearchFocusPendingProvider), isTrue);
  });

  // Faint white glass, the glass in the stats' 85% white (issue #5258).
  test('the icon is faint white glass', () {
    expect(HeroSearchButton.fill, const Color(0x24FFFFFF));
    expect(HeroSearchButton.iconColor, const Color(0xD9FFFFFF));
  });

  testWidgets('the tooltip names the shortcut where there is a keyboard', (
    tester,
  ) async {
    await _pump(tester, slotWidth: 420);
    expect(find.byTooltip(_expectedTooltip()), findsOneWidget);
  }, variant: TargetPlatformVariant.all());

  testWidgets('a screen reader hears one search button', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, slotWidth: 420);
    final tooltip = _expectedTooltip();
    expect(
      tester.getSemantics(find.byTooltip(tooltip)),
      // Focus actions differ by platform (iOS has none), so only what every
      // platform shares is asserted.
      isSemantics(
        tooltip: tooltip,
        isButton: true,
        hasTapAction: true,
        isEnabled: true,
      ),
    );
    semantics.dispose();
  }, variant: TargetPlatformVariant.all());

  // The icon is a graphic on the ocean, which asks for 3:1; on the dark
  // ocean's brightest stop it clears 4.5:1 all the same.
  test('the icon reads at 4.5:1 on the dark ocean', () {
    const brightest = Color(0xFF0B2540);
    final fill = Color.alphaBlend(HeroSearchButton.fill, brightest);
    final icon = Color.alphaBlend(HeroSearchButton.iconColor, fill);
    expect(contrastRatio(icon, fill), greaterThanOrEqualTo(4.5));
  });
}
