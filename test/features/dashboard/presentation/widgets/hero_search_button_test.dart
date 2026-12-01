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

void main() {
  testWidgets('a wide slot shows the search pill, 44 points tall', (
    tester,
  ) async {
    await _pump(tester, slotWidth: 280);
    expect(find.text(_label), findsOneWidget);
    final pill = find.byType(HeroSearchButton);
    expect(tester.getSize(pill).height, greaterThanOrEqualTo(44));
    // It fills a slot narrower than the pill's widest.
    expect(tester.getSize(pill).width, 280);
  });

  // Issue #5258: the pill was the loudest thing in the banner. It keeps a
  // light tint and draws no outline, nor does its shortcut hint.
  testWidgets('the pill and its shortcut hint draw no outline', (tester) async {
    await _pump(tester, slotWidth: 420);
    final material = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(HeroSearchButton),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(material.color, HeroSearchButton.pillFill);
    expect((material.shape! as StadiumBorder).side, BorderSide.none);
    final outlined = find.descendant(
      of: find.byType(HeroSearchButton),
      matching: find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).border != null,
      ),
    );
    expect(outlined, findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  test('the pill is a lighter tint than the old 30% black', () {
    expect(HeroSearchButton.pillFill.a, lessThan(0.3));
  });

  testWidgets('the pill stops growing past its widest', (tester) async {
    await _pump(tester, slotWidth: 900);
    expect(
      tester.getSize(find.byType(HeroSearchButton)).width,
      HeroSearchButton.pillMaxWidth,
    );
  });

  testWidgets('tapping the pill opens search with the caret in its field', (
    tester,
  ) async {
    final container = await _pump(tester, slotWidth: 420);
    await tester.tap(find.text(_label));
    await _settle(tester);
    expect(find.text('search page'), findsOneWidget);
    expect(container.read(globalSearchFocusPendingProvider), isTrue);
  });

  testWidgets('a narrow slot shows a search icon that opens search too', (
    tester,
  ) async {
    final container = await _pump(
      tester,
      slotWidth: HeroSearchButton.pillMinWidth - 1,
    );
    expect(find.text(_label), findsNothing);
    final icon = find.byTooltip(_label);
    expect(icon, findsOneWidget);
    expect(tester.getSize(icon).height, greaterThanOrEqualTo(44));
    expect(tester.getSize(icon).width, greaterThanOrEqualTo(44));
    await tester.tap(icon);
    await _settle(tester);
    expect(find.text('search page'), findsOneWidget);
    expect(container.read(globalSearchFocusPendingProvider), isTrue);
  });

  testWidgets('the pill names the shortcut where there is a keyboard', (
    tester,
  ) async {
    await _pump(tester, slotWidth: 420);
    final expected = switch (debugDefaultTargetPlatformOverride) {
      // Global search's key, Cmd/Ctrl+F (#5230).
      TargetPlatform.macOS => 'Cmd+F',
      TargetPlatform.windows || TargetPlatform.linux => 'Ctrl+F',
      _ => null,
    };
    if (expected == null) {
      expect(find.textContaining('+F'), findsNothing);
    } else {
      expect(find.text(expected), findsOneWidget);
    }
  }, variant: TargetPlatformVariant.all());

  testWidgets('a screen reader hears one search button', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, slotWidth: 420);
    expect(
      tester.getSemantics(find.bySemanticsLabel(_label)),
      matchesSemantics(
        label: _label,
        isButton: true,
        hasTapAction: true,
        isFocusable: true,
        hasFocusAction: true,
      ),
    );
    semantics.dispose();
  });

  // The label is small text on the ocean, so it needs 4.5:1. The light
  // ocean's brightest stop is the worst case; the dark ocean is darker.
  test('the pill label reads at 4.5:1 on the light ocean', () {
    const brightest = Color(0xFF00ACC1);
    final fill = Color.alphaBlend(HeroSearchButton.pillFill, brightest);
    expect(contrastRatio(Colors.white, fill), greaterThanOrEqualTo(4.5));
  });
}
