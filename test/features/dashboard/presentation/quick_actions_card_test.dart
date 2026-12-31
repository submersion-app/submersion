import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/features/dashboard/presentation/home_panels.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel.dart';
import 'package:submersion/features/dashboard/presentation/widgets/quick_actions_card.dart';

import '../../../helpers/test_app.dart';

Widget app({List<dynamic>? overrides, WidgetBuilder? body}) {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => Scaffold(
          body:
              body?.call(context) ??
              const SizedBox(height: 460, child: QuickActionsCard()),
        ),
      ),
      GoRoute(
        path: '/planning/dive-planner',
        builder: (context, state) => const Scaffold(body: Text('PLANNER-PAGE')),
      ),
      GoRoute(
        path: '/insights',
        builder: (context, state) =>
            const Scaffold(body: Text('INSIGHTS-PAGE')),
      ),
      GoRoute(
        path: '/settings/diver-profile/emergency-card',
        builder: (context, state) =>
            const Scaffold(body: Text('EMERGENCY-PAGE')),
      ),
      GoRoute(
        path: '/settings/diver-profile/passport',
        builder: (context, state) =>
            const Scaffold(body: Text('PASSPORT-PAGE')),
      ),
      GoRoute(
        path: '/tracks',
        builder: (context, state) => const Scaffold(body: Text('TRACKS-PAGE')),
      ),
      GoRoute(
        path: '/buddies/swap',
        builder: (context, state) => const Scaffold(body: Text('SWAP-PAGE')),
      ),
    ],
  );
  return testAppRouter(
    router: router,
    locale: const Locale('en'),
    overrides: overrides,
  );
}

void main() {
  testWidgets('Tracks quick action navigates to /tracks', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tracks'));
    await tester.pumpAndSettle();
    expect(find.text('TRACKS-PAGE'), findsOneWidget);
  });

  testWidgets('Diver passport opens the passport page', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Diver passport'));
    await tester.pumpAndSettle();
    expect(find.text('PASSPORT-PAGE'), findsOneWidget);
  });

  testWidgets('there is no Underwater Routes quick action', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.route), findsNothing);
    expect(find.textContaining('nderwater'), findsNothing);
  });

  group('Swap with a buddy (issue #4591)', () {
    testWidgets('sits between Dive Planner and Insights', (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      final plan = tester.getTopLeft(find.text('Dive Planner')).dy;
      final swap = tester.getTopLeft(find.text('Swap with a buddy')).dy;
      final insights = tester.getTopLeft(find.text('Insights')).dy;
      expect(plan, lessThan(swap));
      expect(swap, lessThan(insights));
    });

    testWidgets('opens the swap screen', (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Swap with a buddy'));
      await tester.pumpAndSettle();
      expect(find.text('SWAP-PAGE'), findsOneWidget);
    });

    testWidgets('a browser shows no swap action', (tester) async {
      await tester.pumpWidget(
        app(
          overrides: [
            deviceCapabilitiesProvider.overrideWithValue(
              DeviceCapabilities.web,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Swap with a buddy'), findsNothing);
      // The swap's gap goes with it: Dive Planner and Insights sit one 8 px
      // gap apart, as they did before the swap was added.
      Finder button(String label) => find.ancestor(
        of: find.text(label),
        matching: find.bySubtype<ButtonStyleButton>(),
      );
      expect(
        tester.getTopLeft(button('Insights')).dy -
            tester.getBottomLeft(button('Dive Planner')).dy,
        8,
      );
    });
  });

  // Issue #5003: the card returns, as it was, as an optional Home panel.
  testWidgets('shows its actions in order, the passport last', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Quick Actions'), findsOneWidget);
    final labels = [
      'Log Dive',
      'Dive Planner',
      'Swap with a buddy',
      'Insights',
      'Tracks',
      'Emergency card',
      'Diver passport',
    ];
    final tops = [for (final l in labels) tester.getTopLeft(find.text(l)).dy];
    for (var i = 1; i < tops.length; i++) {
      expect(tops[i - 1], lessThan(tops[i]), reason: labels[i]);
    }
  });

  for (final (width, scale) in [(320.0, 2.0), (320.0, 1.0), (420.0, 1.0)]) {
    testWidgets(
      'quick actions card fits its row at $width wide, text scale $scale',
      (tester) async {
        // Taller than the row at any scale: Home scrolls, so the row's own
        // height is the limit, not the default 600 px test screen.
        tester.view.physicalSize = const Size(800, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          app(
            body: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: Builder(
                builder: (context) => Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: width,
                    height: homeRowHeight(HomePanelHeight.extraTall, context),
                    child: const QuickActionsCard(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Diver passport'), findsOneWidget);
      },
    );
  }

  testWidgets('given room to spare, the card ends under its last button '
      '(issue #5818)', (tester) async {
    await tester.pumpWidget(
      app(
        body: (context) => Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360, maxHeight: 900),
            child: const QuickActionsCard(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final card = tester.getRect(find.byType(Card));
    final last = tester.getRect(
      find.ancestor(
        of: find.text('Diver passport'),
        matching: find.byType(OutlinedButton),
      ),
    );
    expect(card.height, lessThan(900));
    expect(card.bottom - last.bottom, lessThanOrEqualTo(16));
  });

  for (final (label, page) in [
    ('Dive Planner', 'PLANNER-PAGE'),
    ('Insights', 'INSIGHTS-PAGE'),
    ('Emergency card', 'EMERGENCY-PAGE'),
  ]) {
    testWidgets('$label opens its page', (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.text(page), findsOneWidget);
    });
  }

  testWidgets('Log Dive offers the ways to add a dive', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log Dive'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
  });
}
