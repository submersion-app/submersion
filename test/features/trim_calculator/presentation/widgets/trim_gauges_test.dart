import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/trim/trim_moment.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_gauges.dart';
import 'package:submersion/features/trim_calculator/presentation/widgets/trim_strings.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/test_app.dart';

/// A gauge under each view (issue #5028): pitch under the side view, roll
/// under the rear view, each with its reading; and the verdict line.
void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget gauge, {
    String locale = 'en',
  }) => tester.pumpWidget(testApp(locale: Locale(locale), child: gauge));

  test('the verdict line names pitch and roll, or pitch alone', () {
    final l10n = AppLocalizationsEn();
    expect(
      trimVerdictLine(
        const TrimResult(pitchKgM: 1.0, rollKgM: 0.2, balancingLiftKg: 0),
        l10n,
      ),
      'Slightly feet-heavy, rolls slightly right',
    );
    expect(
      trimVerdictLine(
        const TrimResult(pitchKgM: -3, rollKgM: 0.1, balancingLiftKg: 0),
        l10n,
      ),
      'Head-heavy',
    );
  });

  testWidgets('the pitch gauge reads the pitch and names its ends', (
    tester,
  ) async {
    await pump(
      tester,
      const TrimGauge.pitch(
        result: TrimResult(pitchKgM: 1.0, rollKgM: 0.4, balancingLiftKg: 0),
      ),
    );
    expect(find.text('Slightly feet-heavy'), findsOneWidget);
    expect(find.text('Head-heavy'), findsOneWidget);
    expect(find.text('Feet-heavy'), findsOneWidget);
    expect(find.textContaining('olls'), findsNothing);
  });

  testWidgets('the roll gauge reads the roll and names its ends', (
    tester,
  ) async {
    await pump(
      tester,
      const TrimGauge.roll(
        result: TrimResult(pitchKgM: 1.0, rollKgM: -0.4, balancingLiftKg: 0),
      ),
    );
    expect(find.text('Rolls left'), findsOneWidget);
    expect(find.text('Left'), findsOneWidget);
    expect(find.text('Right'), findsOneWidget);
    expect(find.textContaining('feet'), findsNothing);
  });

  testWidgets('a level roll says so', (tester) async {
    await pump(
      tester,
      const TrimGauge.roll(
        result: TrimResult(pitchKgM: 0, rollKgM: 0, balancingLiftKg: 0),
      ),
    );
    expect(find.text('No roll'), findsOneWidget);
  });

  testWidgets('a gauge reads left to right in a right-to-left language', (
    tester,
  ) async {
    await pump(
      tester,
      const TrimGauge.roll(
        result: TrimResult(pitchKgM: 1, rollKgM: 1, balancingLiftKg: 0),
      ),
      locale: 'he',
    );
    final directions = tester
        .widgetList<Directionality>(
          find.descendant(
            of: find.byType(TrimGauge),
            matching: find.byType(Directionality),
          ),
        )
        .map((d) => d.textDirection);
    expect(directions, contains(TextDirection.ltr));
  });
}
