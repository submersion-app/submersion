import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/o2_toxicity_card.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';

import '../../../../helpers/l10n_test_helpers.dart';
import '../../../../helpers/info_sheets.dart';

void main() {
  // Shared exposure: 43 OTU this dive, 42 OTU from prior same-day dives
  // Daily total = 42 + 43 = 85 / 850 (10%)
  const exposure = O2Exposure(
    cnsStart: 5.0,
    cnsEnd: 12.0,
    otu: 43.0,
    otuStart: 42.0,
    maxPpO2: 1.3,
    maxPpO2Depth: 28.0,
  );

  Widget buildPanel({
    O2Exposure exp = exposure,
    double? selectedOtu,
    OtuRun? otuRun,
  }) {
    return localizedMaterialApp(
      home: Scaffold(
        body: CompactO2ToxicityPanel(
          exposure: exp,
          selectedOtu: selectedOtu,
          otuRun: otuRun,
        ),
      ),
    );
  }

  group('CompactO2ToxicityPanel OTU bars', () {
    testWidgets('renders daily OTU header with value and limit', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildPanel(otuRun: const OtuRun(otu: 320, days: 3, dayOtu: 85)),
      );
      await tester.pumpAndSettle();

      // Should show "Daily" label
      expect(find.text('Daily'), findsOneWidget);
      // Should show "85 / 850 OTU" (otuDaily / what the run leaves the day)
      expect(find.text('85 / 850 OTU'), findsOneWidget);
    });

    testWidgets('renders the run of diving days with value and limit (#5215)', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildPanel(otuRun: const OtuRun(otu: 320, days: 3, dayOtu: 85)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Days in a row: 3'), findsOneWidget);
      // run = 320, REPEX limit for three days = 1860
      expect(find.text('320 / 1860 OTU'), findsOneWidget);
    });

    testWidgets('renders daily footer with start and delta', (tester) async {
      await tester.pumpWidget(buildPanel());
      await tester.pumpAndSettle();

      // Footer: "Start: 42 OTU" (daily only) and "+43 this dive" (both bars)
      expect(find.text('Start: 42 OTU'), findsOneWidget);
      expect(find.text('+43 this dive'), findsAtLeast(1));
    });

    testWidgets('renders run footer with prior and delta', (tester) async {
      await tester.pumpWidget(
        buildPanel(otuRun: const OtuRun(otu: 320, days: 3, dayOtu: 85)),
      );
      await tester.pumpAndSettle();

      // Prior = run - otu = 320 - 43 = 277
      expect(find.text('Prior: 277 OTU'), findsOneWidget);
      // "+43 this dive" appears twice (daily + run)
      expect(find.text('+43 this dive'), findsAtLeast(2));
    });

    testWidgets(
      'shows cursor value in daily header when selectedOtu provided',
      (tester) async {
        await tester.pumpWidget(
          buildPanel(
            selectedOtu: 21,
            otuRun: const OtuRun(otu: 320, days: 3, dayOtu: 85),
          ),
        );
        await tester.pumpAndSettle();

        // Cursor mode: "21 / 85 / 850 OTU"
        expect(find.text('21 / 85 / 850 OTU'), findsOneWidget);
      },
    );

    testWidgets('falls back to the dive\'s own day when the run is null', (
      tester,
    ) async {
      await tester.pumpWidget(buildPanel(otuRun: null));
      await tester.pumpAndSettle();

      // A one-day run of the dive's own day: 85, prior = 85 - 43 = 42
      expect(find.text('Days in a row: 1'), findsOneWidget);
      expect(find.text('85 / 850 OTU'), findsNWidgets(2));
      expect(find.text('Prior: 42 OTU'), findsOneWidget);
    });

    testWidgets('does not render old 3-column text metrics', (tester) async {
      await tester.pumpWidget(
        buildPanel(otuRun: const OtuRun(otu: 320, days: 3, dayOtu: 85)),
      );
      await tester.pumpAndSettle();

      // The old "This Dive" text metric column should be gone
      expect(find.text('This Dive'), findsNothing);
    });

    testWidgets('a hard run leaves the day less than 850 (#5215)', (
      tester,
    ) async {
      // 1515 over the first two days leaves 1860 - 1515 = 345 for day 3.
      await tester.pumpWidget(
        buildPanel(otuRun: const OtuRun(otu: 1600, days: 3, dayOtu: 85)),
      );
      await tester.pumpAndSettle();

      expect(find.text('85 / 345 OTU'), findsOneWidget);
    });

    testWidgets('a run that began before the 15 days REPEX tabulates reads '
        'as 15+', (tester) async {
      await tester.pumpWidget(
        buildPanel(
          otuRun: const OtuRun(
            otu: 3000,
            days: 15,
            dayOtu: 85,
            startedEarlier: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Days in a row: 15+'), findsOneWidget);
      expect(find.text('3000 / 4500 OTU'), findsOneWidget);
    });

    testWidgets('a dive across midnight reads its exit day once', (
      tester,
    ) async {
      // 700 earlier on the entry day, then 23:30-00:40 adding 200: 100 of it
      // after midnight. The exit day allows 1400 - 800 = 600.
      const nightDive = O2Exposure(otu: 200, otuStart: 700);
      await tester.pumpWidget(
        buildPanel(
          exp: nightDive,
          otuRun: const OtuRun(otu: 900, days: 2, dayOtu: 100),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('100 / 600 OTU'), findsOneWidget);
      expect(find.textContaining('900 / 600'), findsNothing);
    });

    testWidgets('exactly 15 days in a row reads as 15', (tester) async {
      await tester.pumpWidget(
        buildPanel(otuRun: const OtuRun(otu: 3000, days: 15, dayOtu: 85)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Days in a row: 15'), findsOneWidget);
    });

    testWidgets('renders no prior segment when otuStart is zero', (
      tester,
    ) async {
      const noPrior = O2Exposure(
        cnsStart: 0,
        cnsEnd: 10,
        otu: 43,
        otuStart: 0,
        maxPpO2: 1.2,
        maxPpO2Depth: 25,
      );

      await tester.pumpWidget(buildPanel(exp: noPrior));
      await tester.pumpAndSettle();

      // Start = 0, so footer shows "Start: 0 OTU"
      expect(find.text('Start: 0 OTU'), findsOneWidget);
    });

    testWidgets('renders the "time above ppO2 limit" lines when set', (
      tester,
    ) async {
      const overLimit = O2Exposure(
        cnsStart: 0,
        cnsEnd: 10,
        otu: 43,
        otuStart: 0,
        maxPpO2: 1.7,
        maxPpO2Depth: 42,
        timeAboveWarning: 150,
        timeAboveCritical: 40,
        warningThreshold: 1.4,
        criticalThreshold: 1.6,
      );

      await tester.pumpWidget(buildPanel(exp: overLimit));
      await tester.pumpAndSettle();

      expect(find.textContaining('Time above 1.4 bar'), findsOneWidget);
      expect(find.textContaining('Time above 1.6 bar'), findsOneWidget);
    });

    testWidgets('omits the "time above" lines when the dive stayed in range', (
      tester,
    ) async {
      await tester.pumpWidget(buildPanel()); // shared exposure, maxPpO2 1.3
      await tester.pumpAndSettle();

      expect(find.textContaining('Time above'), findsNothing);
    });
  });

  group('CompactO2ToxicityPanel CNS minimum note', () {
    const note = 'An earlier dive has no oxygen data, so this may be higher.';

    testWidgets('shows the note when the starting CNS is a minimum', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildPanel(
          exp: exposure.copyWith(
            cnsUnknownDiveAge: const Duration(minutes: 20),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(note), findsOneWidget);
    });

    testWidgets('omits the note when the CNS history is complete', (
      tester,
    ) async {
      await tester.pumpWidget(buildPanel());
      await tester.pumpAndSettle();

      expect(find.text(note), findsNothing);
    });
  });

  testWidgets('header carries an info icon', (tester) async {
    // The sheet reads the diver's units, which the app's ProviderScope holds.
    await tester.pumpWidget(ProviderScope(child: buildPanel()));
    expect(find.byType(InfoButton), findsOneWidget);
    expect(await openEveryInfoSheet(tester), greaterThan(0));
  });
}
