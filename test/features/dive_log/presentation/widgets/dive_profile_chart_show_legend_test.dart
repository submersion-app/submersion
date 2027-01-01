import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_legend.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

// The Home preview draws the chart with no legend row (issue #5401): the
// legend and its zoom buttons belong to the dive page.

const _profile = [
  DiveProfilePoint(timestamp: 0, depth: 0),
  DiveProfilePoint(timestamp: 60, depth: 12),
  DiveProfilePoint(timestamp: 120, depth: 10),
  DiveProfilePoint(timestamp: 180, depth: 0),
];

Future<void> _pump(WidgetTester tester, {bool? showLegend}) async {
  final base = await getBaseOverrides();
  await tester.pumpWidget(
    ProviderScope(
      overrides: base,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 600,
            height: 300,
            child: showLegend == null
                ? const DiveProfileChart(
                    profile: _profile,
                    diveDuration: Duration(minutes: 3),
                  )
                : DiveProfileChart(
                    profile: _profile,
                    diveDuration: const Duration(minutes: 3),
                    showLegend: showLegend,
                  ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('showLegend false builds no legend row', (tester) async {
    await _pump(tester, showLegend: false);
    expect(find.byType(DiveProfileLegend), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the legend row shows by default', (tester) async {
    await _pump(tester);
    expect(find.byType(DiveProfileLegend), findsOneWidget);
  });
}
