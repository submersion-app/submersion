import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/species_id/domain/entities/dive_species_run_state.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch.dart';
import 'package:submersion/features/species_id/presentation/providers/species_batch_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_batch_indicator.dart';

import '../../media/presentation/support/media_widget_harness.dart';

const _running = SpeciesBatchProgress(
  diveNumber: 3,
  diveCount: 40,
  itemsDone: 120,
  itemsTotal: 900,
);

/// A run over many dives seen from every page (issue #5127): the pill in
/// the navigation rail and the strip above a phone's bottom navigation.
void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    SpeciesBatchProgress? progress = _running,
  }) async {
    await tester.pumpWidget(
      await mediaTestApp(
        overrides: [speciesBatchProgressProvider.overrideWithValue(progress)],
        home: Scaffold(body: child),
      ),
    );
    await tester.pump();
  }

  // As the main scaffold builds it: a rail too long for the window,
  // scrolling, with the pill pinned below it.
  Widget rail({required bool extended}) => Row(
    children: [
      Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: SizedBox(
                height: 2000,
                child: NavigationRail(
                  extended: extended,
                  minExtendedWidth: kRailExtendedWidth,
                  selectedIndex: 0,
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.home),
                      label: Text('Home'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.list),
                      label: Text('Dives'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SpeciesBatchRailPill(extended: extended),
        ],
      ),
      const Expanded(child: SizedBox()),
    ],
  );

  group('rail pill', () {
    testWidgets('draws nothing with no run going', (tester) async {
      await pump(tester, rail(extended: true), progress: null);
      expect(
        find.byKey(const ValueKey('species_batch_rail_pill')),
        findsNothing,
      );
    });

    testWidgets('an open rail names it with its percentage', (tester) async {
      await pump(tester, rail(extended: true));
      await tester.pumpAndSettle();

      expect(find.text('Species 13%'), findsOne);
    });

    testWidgets('shows on screen however long the rail is', (tester) async {
      await pump(tester, rail(extended: true));
      await tester.pumpAndSettle();

      final pill = tester.getRect(
        find.byKey(const ValueKey('species_batch_rail_pill')),
      );
      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
      expect(pill.bottom, lessThanOrEqualTo(screen.height));
      expect(pill.width, lessThanOrEqualTo(kRailExtendedWidth));
    });

    testWidgets('a closed rail shows only the ring, the rest in its tooltip', (
      tester,
    ) async {
      await pump(tester, rail(extended: false));

      expect(find.text('Species 13%'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOne);
      expect(
        find.byTooltip('Dive 3 of 40 · 120 of 900 photos and videos'),
        findsOne,
      );
    });

    testWidgets('a tap opens the progress card', (tester) async {
      await pump(tester, rail(extended: false));

      await tester.tap(find.byKey(const ValueKey('species_batch_rail_pill')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('species_batch_progress')), findsOne);
    });
  });

  group('phone strip', () {
    testWidgets('draws nothing with no run going', (tester) async {
      await pump(tester, const SpeciesBatchStrip(), progress: null);
      expect(find.byKey(const ValueKey('species_batch_strip')), findsNothing);
    });

    testWidgets('shows the dive, the items and the percentage', (tester) async {
      await pump(tester, const SpeciesBatchStrip());

      expect(
        find.text('Dive 3 of 40 · 120 of 900 photos and videos'),
        findsOne,
      );
      expect(find.text('13%'), findsOne);
    });

    testWidgets('a paused run still shows, and a tap opens the card', (
      tester,
    ) async {
      await pump(
        tester,
        const SpeciesBatchStrip(),
        progress: _running.copyWith(
          paused: true,
          pauseReason: () => DiveRunPause.tooHot,
        ),
      );

      await tester.tap(find.byKey(const ValueKey('species_batch_strip')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('species_batch_progress')), findsOne);
    });

    testWidgets('fits a narrow phone with a long logbook', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await pump(
        tester,
        const SpeciesBatchStrip(),
        progress: const SpeciesBatchProgress(
          diveNumber: 12345,
          diveCount: 15000,
          itemsDone: 48000,
          itemsTotal: 52000,
        ),
      );

      expect(tester.takeException(), isNull);
    });
  });
}
