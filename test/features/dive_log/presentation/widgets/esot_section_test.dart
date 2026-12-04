import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/entities/esot_dose.dart';
import 'package:submersion/core/deco/entities/esot_run.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/services/esot_history.dart';
import 'package:submersion/features/dive_log/presentation/widgets/esot_section.dart';
import 'package:submersion/features/dive_log/presentation/widgets/o2_toxicity_card.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/l10n_test_helpers.dart';

List<DateTime> _days(int n) => [
  for (var d = 1; d <= n; d++) DateTime.utc(2026, 3, d),
];

EsotStatus _status({
  double esot = 267,
  double start = 0,
  int days = 3,
  double highest = 267,
  bool isMinimum = false,
  bool rebreather = false,
}) => EsotStatus(
  esot: esot,
  start: EsotDose(dose: start, exposureHours: 1, isMinimum: isMinimum),
  end: EsotDose(
    dose: start + esot,
    exposureHours: 2,
    isMinimum: isMinimum,
    includesRebreather: rebreather,
  ),
  run: EsotRun(
    countedDays: _days(days),
    highestDose: highest,
    includesRebreather: rebreather,
  ),
);

Color? _barColor(WidgetTester tester, String label) {
  final row = find.ancestor(
    of: find.text(label),
    matching: find.byType(Column),
  );
  final bar = tester.widget<LinearProgressIndicator>(
    find
        .descendant(
          of: row.first,
          matching: find.byType(LinearProgressIndicator),
        )
        .first,
  );
  return (bar.valueColor! as AlwaysStoppedAnimation<Color>).value;
}

void main() {
  const minimumNote =
      'Earlier dives are missing oxygen data or reach back past 30 days, '
      'so this may be higher.';
  const rebreatherNote =
      "DMAC 35's limits were not written for recreational rebreather diving.";
  const advisor = '7+ days: see a diving medical advisor';

  Widget section(EsotStatus status, {bool showThisDive = true, double? at}) =>
      localizedMaterialApp(
        locale: const Locale('en'),
        home: Scaffold(
          body: SingleChildScrollView(
            child: EsotSection(
              status: status,
              showThisDive: showThisDive,
              selectedEsot: at,
            ),
          ),
        ),
      );

  testWidgets('day 3 reads the dose against the 500 cap and the days', (
    tester,
  ) async {
    await tester.pumpWidget(section(_status()));

    expect(find.text('Equivalent Surface Oxygen Time'), findsOneWidget);
    expect(find.text('This Dive'), findsOneWidget);
    expect(find.text('267 ESOT'), findsOneWidget);
    expect(find.text('Since 12 h rest'), findsOneWidget);
    expect(find.text('267 / 500 ESOT (53%)'), findsOneWidget);
    expect(find.text('Diving days: 3 of 7'), findsOneWidget);
    expect(find.text('43%'), findsOneWidget);
    expect(find.text(minimumNote), findsNothing);
    expect(find.text(rebreatherNote), findsNothing);
    expect(find.text(advisor), findsNothing);
  });

  testWidgets('hides the dive row when asked', (tester) async {
    await tester.pumpWidget(section(_status(), showThisDive: false));
    expect(find.text('This Dive'), findsNothing);
    expect(find.text('Since 12 h rest'), findsOneWidget);
  });

  testWidgets('past 7 days it sends the diver to an advisor, in amber', (
    tester,
  ) async {
    await tester.pumpWidget(section(_status(days: 8, highest: 400)));
    await tester.pump();

    expect(find.text(advisor), findsOneWidget);
    expect(find.textContaining('Diving days'), findsNothing);
    final context = tester.element(find.text(advisor));
    final color = _barColor(tester, advisor);
    expect(color, StatusColors.of(context).warn.accent);
    expect(color, isNot(Theme.of(context).colorScheme.error));
  });

  for (final (days, highest) in const [(7, 400.0), (5, 480.0), (1, 600.0)]) {
    testWidgets('$days of $days days is at the allowance, not over it', (
      tester,
    ) async {
      await tester.pumpWidget(section(_status(days: days, highest: highest)));
      await tester.pump();

      final label = 'Diving days: $days of $days';
      expect(find.text(label), findsOneWidget);
      final context = tester.element(find.text(label));
      expect(
        _barColor(tester, label),
        isNot(Theme.of(context).colorScheme.error),
      );
    });
  }

  testWidgets('a dose a fraction over the cap reads over it', (tester) async {
    await tester.pumpWidget(
      section(_status(days: 6, highest: 450.3, esot: 450.3)),
    );
    expect(find.text('451 / 450 ESOT (100%)'), findsOneWidget);
  });

  testWidgets('over the days its dose allows, it is red', (tester) async {
    await tester.pumpWidget(section(_status(days: 6, highest: 480)));
    await tester.pump();

    expect(find.text('Diving days: 6 of 5'), findsOneWidget);
    final theme = Theme.of(tester.element(find.text('Diving days: 6 of 5')));
    expect(_barColor(tester, 'Diving days: 6 of 5'), theme.colorScheme.error);
  });

  testWidgets('past 7 days on a dose-limited run stays red', (tester) async {
    await tester.pumpWidget(section(_status(days: 8, highest: 480)));
    await tester.pump();

    final theme = Theme.of(tester.element(find.text(advisor)));
    expect(_barColor(tester, advisor), theme.colorScheme.error);
  });

  testWidgets('notes a rebreather dive and a minimum only when they apply', (
    tester,
  ) async {
    await tester.pumpWidget(
      section(_status(rebreather: true, isMinimum: true)),
    );
    expect(find.text(rebreatherNote), findsOneWidget);
    expect(find.text(minimumNote), findsOneWidget);
  });

  testWidgets('reads the dose at the cursor while scrubbing', (tester) async {
    await tester.pumpWidget(section(_status(start: 100, esot: 150), at: 50));
    expect(find.text('150 / 500 ESOT (30%)'), findsOneWidget);
  });

  group('the card', () {
    const units = UnitFormatter(AppSettings());
    const exposure = O2Exposure(cnsStart: 10, cnsEnd: 20, otu: 120);

    testWidgets('shows no ESOT before the status is known', (tester) async {
      await tester.pumpWidget(
        localizedMaterialApp(
          locale: const Locale('en'),
          home: const Scaffold(
            body: SingleChildScrollView(
              child: O2ToxicityCard(exposure: exposure, units: units),
            ),
          ),
        ),
      );
      expect(find.text('Equivalent Surface Oxygen Time'), findsNothing);
      expect(find.text('120 OTU'), findsOneWidget);
    });

    testWidgets('shows the ESOT section under the OTU rows', (tester) async {
      await tester.pumpWidget(
        localizedMaterialApp(
          locale: const Locale('en'),
          home: Scaffold(
            body: SingleChildScrollView(
              child: O2ToxicityCard(
                exposure: exposure,
                units: units,
                esotStatus: _status(),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Equivalent Surface Oxygen Time'), findsOneWidget);
      expect(find.text('120 OTU'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Equivalent Surface Oxygen Time')).dy,
        greaterThan(tester.getTopLeft(find.text('120 OTU')).dy),
      );
    });

    testWidgets('the compact panel reads the shown computer\'s ESOT', (
      tester,
    ) async {
      // The source on screen gives 190 for the dive; the default analysis
      // behind the status gave 210.
      await tester.pumpWidget(
        localizedMaterialApp(
          locale: const Locale('en'),
          home: Scaffold(
            body: SingleChildScrollView(
              child: CompactO2ToxicityPanel(
                exposure: const O2Exposure(cnsEnd: 20, otu: 120, esot: 190),
                esotStatus: _status(start: 100, esot: 210),
              ),
            ),
          ),
        ),
      );
      expect(find.text('190 ESOT'), findsOneWidget);
      expect(find.text('290 / 500 ESOT (58%)'), findsOneWidget);
    });

    testWidgets('the compact panel scrubs the dose too', (tester) async {
      await tester.pumpWidget(
        localizedMaterialApp(
          locale: const Locale('en'),
          home: Scaffold(
            body: SingleChildScrollView(
              child: CompactO2ToxicityPanel(
                exposure: exposure,
                esotStatus: _status(start: 100, esot: 150),
                selectedEsot: 50,
              ),
            ),
          ),
        ),
      );
      expect(find.text('150 / 500 ESOT (30%)'), findsOneWidget);
      // The dive's own ESOT, at the cursor.
      expect(find.text('This Dive'), findsOneWidget);
      expect(find.text('50 ESOT'), findsOneWidget);
    });
  });
}
